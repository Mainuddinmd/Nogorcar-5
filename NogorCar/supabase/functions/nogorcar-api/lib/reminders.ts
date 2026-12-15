// Expiry sweep + reminders — Supabase port of functions/src/reminders.ts.
// Invoked by pg_cron (see schema.sql notes) as actions runExpirySweep
// (00:05) and runReminders (10:00) Asia/Dhaka, guarded by CRON_SECRET.
// The router enforces the secret before calling these.

import {admin, dhakaDayDiff} from "./util.ts";
import {notifyUser} from "./notify.ts";

const FALLBACK_TEXTS: Record<string, string> = {
  d7: "আপনার GPS সাবস্ক্রিপশনের মেয়াদ শেষ হতে আর ৭ দিন বাকি। Renew করতে Admin-এর সাথে যোগাযোগ করুন।",
  d3: "আপনার GPS সাবস্ক্রিপশনের মেয়াদ শেষ হতে আর ৩ দিন বাকি। Renew করতে Admin-এর সাথে যোগাযোগ করুন।",
  d1: "আপনার GPS সাবস্ক্রিপশনের মেয়াদ শেষ হতে আর ১ দিন বাকি। Renew করতে Admin-এর সাথে যোগাযোগ করুন।",
  d0: "আপনার GPS মেয়াদ শেষ হয়েছে এবং সেবা বন্ধ করা হয়েছে। নতুন করে চালাতে Admin-এর সাথে যোগাযোগ করুন।",
};

async function reminderTexts(): Promise<Record<string, string>> {
  const {data} = await admin().from("config_private").select("data").eq("id", "private").maybeSingle();
  const rt = ((data as {data?: Record<string, unknown>} | null)?.data?.reminderText ?? null) as
    | Record<string, unknown>
    | null;
  const out: Record<string, string> = {...FALLBACK_TEXTS};
  if (rt) {
    for (const k of ["d7", "d3", "d1", "d0"]) {
      const v = rt[k];
      if (typeof v === "string" && v.trim() !== "") out[k] = v;
    }
  }
  return out;
}

/** Expire GPS applications whose 30-day window ended; drop the owner's
 *  GPS session when no active car remains. */
export async function runExpirySweep() {
  const store = admin();
  const texts = await reminderTexts();
  const nowIso = new Date().toISOString();
  const {data: rows} = await store
    .from("applications")
    .select("*")
    .eq("status", "active")
    .lte("expires_at", nowIso)
    .limit(500);

  let expired = 0;
  for (const row of rows ?? []) {
    const app = row as Record<string, unknown>;
    const uid = String(app.uid ?? "");
    await store.from("applications").update({status: "expired"}).eq("id", app.id);
    expired++;
    if (!uid) continue;
    const {data: still} = await store
      .from("applications")
      .select("id")
      .eq("uid", uid)
      .eq("type", "gps")
      .eq("status", "active")
      .limit(1);
    if (!still || still.length === 0) {
      await store.from("gps_sessions").delete().eq("uid", uid);
    }
    await notifyUser(uid, "GPS মেয়াদ শেষ", texts.d0, "expired");
  }
  return {ok: true, expired};
}

/** Send d7/d3/d1 reminders exactly once per application
 *  (tracked in `reminders_sent` on the row). */
export async function runReminders() {
  const store = admin();
  const texts = await reminderTexts();
  const now = new Date();
  const {data: rows} = await store
    .from("applications")
    .select("*")
    .eq("status", "active")
    .limit(500);

  let sent = 0;
  for (const row of rows ?? []) {
    const app = row as Record<string, unknown>;
    if (typeof app.expires_at !== "string") continue;
    const diff = dhakaDayDiff(now, new Date(app.expires_at));
    if (diff !== 7 && diff !== 3 && diff !== 1) continue;
    const key = `d${diff}`;
    const sentFlags = (app.reminders_sent ?? {}) as Record<string, unknown>;
    if (sentFlags[key] === true) continue;
    const uid = String(app.uid ?? "");
    if (!uid) continue;
    await store
      .from("applications")
      .update({reminders_sent: {...sentFlags, [key]: true}})
      .eq("id", app.id);
    await notifyUser(uid, "GPS মেয়াদের মনে করিয়ে দেওয়া", texts[key], "reminder");
    sent++;
  }
  return {ok: true, sent};
}
