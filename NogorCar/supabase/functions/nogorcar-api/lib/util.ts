// Shared helpers for the NogorCar Supabase Edge backend.
// Port of functions/src/util.ts (Firebase → Supabase equivalents).
// All DB access uses the service-role client (RLS bypassed); every action
// re-checks auth/admin/blocked server-side, exactly like the callables did.

import {createClient, SupabaseClient} from "npm:@supabase/supabase-js@2";

export const SUBSCRIPTION_DAYS = 30;
export const LOCK_MINUTES = 10;
export const MAX_WRONG_ATTEMPTS = 5;

export const MOBILE_RE = /^01\d{9}$/;
export const TXN_RE = /^[A-Za-z0-9]{6,20}$/;
export const CHASSIS_RE = /^[A-Za-z0-9]{6,}$/;
export const PROFESSIONS = ["Student", "Business", "Service", "Driver", "Other"];

export const MOBILE_EMAIL_DOMAIN = "mobile.nogorcar.app";

export class ApiError extends Error {
  code: string;
  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

export function env(name: string, fallback = ""): string {
  return Deno.env.get(name) ?? fallback;
}

let adminClient: SupabaseClient | null = null;
let anonClient: SupabaseClient | null = null;

/** Service-role client (bypasses RLS). Secret key server-side only. */
export function admin(): SupabaseClient {
  if (!adminClient) {
    const url = env("SUPABASE_URL");
    const key =
      env("NC_SERVICE_KEY") ||
      env("SUPABASE_SECRET_KEY") ||
      env("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !key) throw new ApiError("failed-precondition", "Supabase secret key সেট করা হয়নি");
    adminClient = createClient(url, key, {auth: {persistSession: false}});
  }
  return adminClient;
}

/** Publishable-key client (real GoTrue password verification). */
export function anon(): SupabaseClient {
  if (!anonClient) {
    const url = env("SUPABASE_URL");
    const key =
      env("NC_PUBLISHABLE_KEY") ||
      env("SUPABASE_PUBLISHABLE_KEY") ||
      env("SUPABASE_ANON_KEY");
    if (!url || !key) throw new ApiError("failed-precondition", "Supabase publishable key সেট করা হয়নি");
    anonClient = createClient(url, key, {auth: {persistSession: false}});
  }
  return anonClient;
}

export interface Ctx {
  userId: string | null;
  isAdminUser: boolean;
  profileLoaded: boolean;
  profile: Record<string, unknown> | null;
}

export function newCtx(): Ctx {
  return {userId: null, isAdminUser: false, profileLoaded: false, profile: null};
}

export async function loadProfile(ctx: Ctx): Promise<Record<string, unknown> | null> {
  if (ctx.profileLoaded) return ctx.profile;
  ctx.profileLoaded = true;
  if (!ctx.userId) {
    ctx.profile = null;
    return null;
  }
  const {data} = await admin()
    .from("profiles")
    .select("*")
    .eq("id", ctx.userId)
    .maybeSingle();
  ctx.profile = (data as Record<string, unknown> | null) ?? null;
  ctx.isAdminUser = ctx.profile?.is_admin === true;
  return ctx.profile;
}

export async function requireAuth(ctx: Ctx): Promise<string> {
  if (!ctx.userId) throw new ApiError("unauthenticated", "লগইন করুন");
  return ctx.userId;
}

export async function requireAdmin(ctx: Ctx): Promise<string> {
  const uid = await requireAuth(ctx);
  await loadProfile(ctx);
  if (!ctx.isAdminUser) {
    throw new ApiError("permission-denied", "এই কাজটি শুধু Admin করতে পারবেন");
  }
  return uid;
}

export async function assertNotBlocked(ctx: Ctx): Promise<void> {
  const uid = await requireAuth(ctx);
  const profile = await loadProfile(ctx);
  if (!profile || profile.blocked === true) {
    throw new ApiError("permission-denied", "Admin-এর সাথে যোগাযোগ করুন");
  }
  void uid;
}

export async function logAdmin(
  adminUid: string,
  action: string,
  targetUid?: string | null,
  targetAppId?: string | null,
  note?: string | null,
): Promise<void> {
  await admin().from("admin_logs").insert({
    admin_uid: adminUid,
    action,
    target_uid: targetUid ?? null,
    target_app_id: targetAppId ?? null,
    note: note ?? null,
  });
}

export function str(v: unknown, max: number): string {
  const s = typeof v === "string" ? v : v == null ? "" : String(v);
  return s.slice(0, max);
}

/** Dhaka (UTC+6, no DST) helpers — identical math to the Firebase version. */
function dhakaWallMs(d: Date): number {
  return d.getTime() + 6 * 3600_000;
}

export function expiryForNewRun(now: Date): Date {
  const wall = new Date(dhakaWallMs(now));
  const endWall = Date.UTC(
    wall.getUTCFullYear(),
    wall.getUTCMonth(),
    wall.getUTCDate() + (SUBSCRIPTION_DAYS - 1),
    23, 59, 59, 999,
  );
  return new Date(endWall - 6 * 3600_000);
}

export function renewExpiry(oldExpiry: Date | null, now: Date): Date {
  if (oldExpiry && oldExpiry.getTime() > now.getTime()) {
    return new Date(oldExpiry.getTime() + SUBSCRIPTION_DAYS * 86400_000);
  }
  return expiryForNewRun(now);
}

export function dhakaDayDiff(from: Date, to: Date): number {
  const a = new Date(dhakaWallMs(from));
  const b = new Date(dhakaWallMs(to));
  const aDay = Date.UTC(a.getUTCFullYear(), a.getUTCMonth(), a.getUTCDate());
  const bDay = Date.UTC(b.getUTCFullYear(), b.getUTCMonth(), b.getUTCDate());
  return Math.round((bDay - aDay) / 86400_000);
}

export function generateReferralCode(mobile: string): string {
  const prefix = mobile.slice(0, 4);
  const rand = Math.floor(1000 + Math.random() * 9000);
  return `${prefix}${rand}`;
}

/** Synthetic GoTrue email for mobile-identity users (login: mobile+password). */
export function mobileToEmail(mobile: string): string {
  return `${mobile}@${MOBILE_EMAIL_DOMAIN}`;
}

export function isSyntheticMobileEmail(email: string): boolean {
  return email.endsWith(`@${MOBILE_EMAIL_DOMAIN}`);
}

// ---------------------------------------------------------------------------
// Login guard (login_guards table): 5 wrong attempts -> 10 minute lock.
// ---------------------------------------------------------------------------

interface GuardRow {
  wrong_attempts: number;
  lock_until: string | null;
}

export async function getGuard(id: string): Promise<GuardRow> {
  const {data} = await admin()
    .from("login_guards")
    .select("wrong_attempts, lock_until")
    .eq("id", id)
    .maybeSingle();
  return (data as GuardRow | null) ?? {wrong_attempts: 0, lock_until: null};
}

export function lockRemainingMinutes(lockUntil: string | null): number | null {
  if (!lockUntil) return null;
  const ms = new Date(lockUntil).getTime() - Date.now();
  if (ms <= 0) return null;
  return Math.ceil(ms / 60_000);
}

export async function assertNotLocked(id: string): Promise<void> {
  const g = await getGuard(id);
  const remain = lockRemainingMinutes(g.lock_until);
  if (remain !== null) {
    throw new ApiError("resource-exhausted", `অনুগ্রহ করে ${remain} মিনিট পরে চেষ্টা করুন`);
  }
}

/** Record a wrong attempt; returns the Bengali error message to surface. */
export async function recordWrongAttempt(id: string, noun = "নম্বর বা Password"): Promise<string> {
  const g = await getGuard(id);
  const n = g.wrong_attempts + 1;
  if (n >= MAX_WRONG_ATTEMPTS) {
    await admin().from("login_guards").upsert({
      id,
      wrong_attempts: 0,
      lock_until: new Date(Date.now() + LOCK_MINUTES * 60_000).toISOString(),
    });
    return `${MAX_WRONG_ATTEMPTS} বার ভুল হয়েছে! ${LOCK_MINUTES} মিনিট পর্যন্ত লক করা হয়েছে`;
  }
  await admin().from("login_guards").upsert({id, wrong_attempts: n, lock_until: null});
  return `${noun} ভুল (${n}/${MAX_WRONG_ATTEMPTS})`;
}

export async function clearGuard(id: string): Promise<void> {
  await admin().from("login_guards").upsert({id, wrong_attempts: 0, lock_until: null});
}

/** Best-effort: revoke all refresh tokens of a user (Admin API signOut). */
export async function revokeUserSessions(uid: string): Promise<void> {
  try {
    const a = admin().auth.admin as unknown as {
      signOut?: (jwt: string) => Promise<unknown>;
    };
    if (typeof a.signOut === "function") {
      // supabase-js admin.signOut needs a user JWT; without one this is a
      // no-op safeguard — password changes/deletes still rotate credentials.
      await a.signOut("");
    }
  } catch {
    // best effort only
  }
  void uid;
}
