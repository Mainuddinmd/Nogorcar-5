-- NogorCar — Supabase (Postgres) schema
-- Full migration from Firestore. Run once in Supabase Studio → SQL Editor.
-- Idempotent: safe to re-run. Auth users live in auth.users (GoTrue);
-- public.profiles mirrors the old `users` collection 1:1.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null default '',
  email text not null default '',
  mobile text not null unique,
  profession text not null default 'Other',
  referral_code text not null unique,
  referred_by uuid references public.profiles (id) on delete set null,
  referred_tag text,
  blocked boolean not null default false,
  is_admin boolean not null default false,
  fcm_tokens text[] not null default '{}',
  join_date timestamptz not null default now()
);

create table if not exists public.mobiles (
  mobile text primary key,
  uid uuid not null references public.profiles (id) on delete cascade
);

create table if not exists public.txn_ids (
  txn_id text primary key,
  app_id uuid not null
);

-- Login lockout bookkeeping (replaces secrets/{uid} attempts/lock).
-- id = auth uid (uuid as text) or 'admin'.
create table if not exists public.login_guards (
  id text primary key,
  wrong_attempts integer not null default 0,
  lock_until timestamptz
);

-- GPS login attempts (replaces gpsAttempts/gpsLockUntil in secrets/{uid}).
create table if not exists public.gps_guards (
  uid uuid primary key references public.profiles (id) on delete cascade,
  attempts integer not null default 0,
  lock_until timestamptz
);

create table if not exists public.gps_credentials (
  uid uuid primary key references public.profiles (id) on delete cascade,
  username text not null,
  password text not null
);

-- Encrypted GPS provider session (AES-256-GCM sealed by the Edge Function).
create table if not exists public.gps_sessions (
  uid uuid primary key references public.profiles (id) on delete cascade,
  kind text not null,
  api_hash_sealed text,
  cookie_sealed text,
  updated_at timestamptz not null default now()
);

create table if not exists public.applications (
  id uuid primary key default gen_random_uuid(),
  uid uuid references public.profiles (id) on delete set null,
  type text not null check (type in ('gps', 'auction')),
  car_name text,
  chassis_number text,
  whatsapp text,
  bkash_number text not null,
  transaction_id text not null,
  amount numeric not null,
  status text not null default 'pending',
  reject_reason text,
  device_id text,
  submitted_at timestamptz not null default now(),
  approved_at timestamptz,
  run_at timestamptz,
  expires_at timestamptz,
  refund_status text,
  refund_note text,
  request_id text,
  reminders_sent jsonb not null default '{}'::jsonb
);

create unique index if not exists applications_request_id_uid_idx
  on public.applications (uid, request_id) where request_id is not null;
create unique index if not exists applications_txn_idx
  on public.applications (transaction_id);
create index if not exists applications_uid_submitted_idx
  on public.applications (uid, submitted_at desc);
create index if not exists applications_uid_type_status_expiry_idx
  on public.applications (uid, type, status, expires_at);
create index if not exists applications_status_expiry_idx
  on public.applications (status, expires_at);

create table if not exists public.referrals (
  id uuid primary key default gen_random_uuid(),
  referrer_uid uuid references public.profiles (id) on delete set null,
  referrer_mobile text not null default '',
  tag text not null check (tag in ('gps', 'auction')),
  referred_uid uuid references public.profiles (id) on delete set null,
  referred_mobile text not null default '',
  first_application_id uuid,
  status text not null default 'pending',
  reward_given boolean not null default false,
  reward_date timestamptz,
  created_at timestamptz not null default now(),
  confirmed_at timestamptz,
  unique (referred_uid, tag)
);
create index if not exists referrals_referrer_created_idx
  on public.referrals (referrer_uid, created_at desc);

create table if not exists public.notices (
  id uuid primary key default gen_random_uuid(),
  uid text not null, -- auth uid or 'broadcast'
  title text not null,
  body text not null,
  image_url text,
  type text not null default 'status',
  created_at timestamptz not null default now(),
  read_by text[] not null default '{}',
  version integer not null default 1
);
create index if not exists notices_uid_created_idx
  on public.notices (uid, created_at desc);

create table if not exists public.popups (
  id uuid primary key default gen_random_uuid(),
  target text not null default 'broadcast', -- auth uid or 'broadcast'
  image_url text,
  text text not null default '',
  "on" boolean not null default true,
  version integer not null default 1,
  seen_by text[] not null default '{}',
  created_at timestamptz not null default now()
);

-- config/public and config/private as single-row jsonb tables.
-- data keys stay camelCase exactly like the old Firestore documents
-- (sliderImages, gpsPrice, reminderText, ...) so the app UI is unchanged.
create table if not exists public.config_public (
  id text primary key check (id = 'public'),
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
insert into public.config_public (id, data) values ('public', '{}'::jsonb)
  on conflict (id) do nothing;

create table if not exists public.config_private (
  id text primary key check (id = 'private'),
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
insert into public.config_private (id, data) values ('private', '{}'::jsonb)
  on conflict (id) do nothing;

create table if not exists public.admin_logs (
  id bigint generated always as identity primary key,
  admin_uid uuid,
  action text not null,
  target_uid text,
  target_app_id text,
  note text,
  at timestamptz not null default now()
);

create table if not exists public.command_logs (
  id bigint generated always as identity primary key,
  uid uuid not null,
  device_id text not null,
  command text not null,
  result text not null default 'sent',
  confirmed boolean not null default false,
  at timestamptz not null default now()
);

-- Realtime for client streams (idempotent).
do $$
begin
  alter publication supabase_realtime add table public.profiles;
exception when duplicate_object then null; end $$;
do $$
begin
  alter publication supabase_realtime add table public.applications;
exception when duplicate_object then null; end $$;
do $$
begin
  alter publication supabase_realtime add table public.gps_credentials;
exception when duplicate_object then null; end $$;
do $$
begin
  alter publication supabase_realtime add table public.notices;
exception when duplicate_object then null; end $$;
do $$
begin
  alter publication supabase_realtime add table public.popups;
exception when duplicate_object then null; end $$;
do $$
begin
  alter publication supabase_realtime add table public.config_public;
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------------
-- Row Level Security (mirrors firestore.rules)
-- ---------------------------------------------------------------------------

create or replace function public.is_admin()
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and is_admin
  );
$$;

alter table public.profiles enable row level security;
alter table public.mobiles enable row level security;
alter table public.txn_ids enable row level security;
alter table public.login_guards enable row level security;
alter table public.gps_guards enable row level security;
alter table public.gps_credentials enable row level security;
alter table public.gps_sessions enable row level security;
alter table public.applications enable row level security;
alter table public.referrals enable row level security;
alter table public.notices enable row level security;
alter table public.popups enable row level security;
alter table public.config_public enable row level security;
alter table public.config_private enable row level security;
alter table public.admin_logs enable row level security;
alter table public.command_logs enable row level security;

-- Table privileges. service_role bypasses RLS but still needs DML grants
-- (creating tables via the SQL API does not auto-grant them here).
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
grant select on public.config_public to anon, authenticated;
grant select on public.profiles, public.applications, public.gps_credentials,
  public.notices, public.popups, public.referrals to authenticated;

-- config: public read, no client writes (admin writes via Edge Function).
drop policy if exists config_public_read on public.config_public;
create policy config_public_read on public.config_public
  for select to anon, authenticated using (true);

-- profiles: read own/admin; update own (column grants below restrict
-- sensitive columns); no client insert/delete (Edge Function only).
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_admin());

drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

revoke insert, delete on public.profiles from anon, authenticated;
revoke update on public.profiles from anon, authenticated;
grant update (name, profession, fcm_tokens) on public.profiles to authenticated;
-- mobile changes only via the updateMyProfile Edge action (registry + auth email sync).

-- applications: read own/admin; writes via Edge Function only.
drop policy if exists applications_select on public.applications;
create policy applications_select on public.applications
  for select to authenticated
  using (uid = auth.uid() or public.is_admin());
revoke insert, update, delete on public.applications from anon, authenticated;

-- gps_credentials: read own/admin; writes via Edge Function only.
drop policy if exists gps_credentials_select on public.gps_credentials;
create policy gps_credentials_select on public.gps_credentials
  for select to authenticated
  using (uid = auth.uid() or public.is_admin());
revoke insert, update, delete on public.gps_credentials from anon, authenticated;

-- notices: read own/broadcast/admin; append own uid to read_by only.
drop policy if exists notices_select on public.notices;
create policy notices_select on public.notices
  for select to authenticated
  using (uid = auth.uid()::text or uid = 'broadcast' or public.is_admin());
drop policy if exists notices_update on public.notices;
create policy notices_update on public.notices
  for update to authenticated
  using (uid = auth.uid()::text or uid = 'broadcast' or public.is_admin())
  with check (uid = auth.uid()::text or uid = 'broadcast' or public.is_admin());
revoke insert, delete on public.notices from anon, authenticated;
revoke update on public.notices from anon, authenticated;
grant update (read_by) on public.notices to authenticated;

-- popups: signed-in read; append own uid to seen_by only.
drop policy if exists popups_select on public.popups;
create policy popups_select on public.popups
  for select to authenticated using (true);
drop policy if exists popups_update on public.popups;
create policy popups_update on public.popups
  for update to authenticated
  using (target = 'broadcast' or target = auth.uid()::text or public.is_admin())
  with check (target = 'broadcast' or target = auth.uid()::text or public.is_admin());
revoke insert, delete on public.popups from anon, authenticated;
revoke update on public.popups from anon, authenticated;
grant update (seen_by) on public.popups to authenticated;

-- referrals: read admin/referrer/referred; writes via Edge Function only.
drop policy if exists referrals_select on public.referrals;
create policy referrals_select on public.referrals
  for select to authenticated
  using (
    public.is_admin()
    or referrer_uid = auth.uid()
    or referred_uid = auth.uid()
  );
revoke insert, update, delete on public.referrals from anon, authenticated;

-- Service-role only tables: no anon/authenticated policies at all.
revoke all on public.mobiles, public.txn_ids, public.login_guards,
  public.gps_guards, public.gps_sessions, public.config_private,
  public.admin_logs, public.command_logs
  from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Reminder / expiry cron (pg_cron + pg_net)
-- Edge actions runExpirySweep (00:05 Asia/Dhaka = 18:05 UTC) and
-- runReminders (10:00 Asia/Dhaka = 04:00 UTC). Enabled live 2026-12-15:
--   select cron.schedule('nogorcar-expire', '5 18 * * *', ...
--   select cron.schedule('nogorcar-remind', '0 4 * * *', ...
-- Headers carry x-cron-secret matching the CRON_SECRET Edge secret.
-- ---------------------------------------------------------------------------
-- create extension if not exists pg_cron;
-- create extension if not exists pg_net;
-- select cron.schedule('nogorcar-expire', '5 0 * * *',
--   $$select net.http_post(
--     url := 'https://<PROJECT_REF>.supabase.co/functions/v1/nogorcar-api',
--     headers := '{"Content-Type":"application/json","x-cron-secret":"<CRON_SECRET>"}'::jsonb,
--     body := '{"action":"runExpirySweep"}'::jsonb);$$);
-- select cron.schedule('nogorcar-remind', '0 10 * * *',
--   $$select net.http_post(
--     url := 'https://<PROJECT_REF>.supabase.co/functions/v1/nogorcar-api',
--     headers := '{"Content-Type":"application/json","x-cron-secret":"<CRON_SECRET>"}'::jsonb,
--     body := '{"action":"runReminders"}'::jsonb);$$);
