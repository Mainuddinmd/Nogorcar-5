import {HttpsError, CallableRequest} from "firebase-functions/v2/https";
import {getFirestore, Timestamp, FieldValue} from "firebase-admin/firestore";

export const SUBSCRIPTION_DAYS = 30;
export const LOCK_MINUTES = 10;
export const MAX_WRONG_ATTEMPTS = 5;

export function db() {
  return getFirestore();
}

export function requireAuth(req: CallableRequest): string {
  const uid = req.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "লগইন করুন");
  }
  return uid;
}

export function requireAdmin(req: CallableRequest): string {
  const uid = requireAuth(req);
  if (req.auth?.token.admin !== true) {
    throw new HttpsError("permission-denied", "এই কাজটি শুধু Admin করতে পারবেন");
  }
  return uid;
}

export async function assertNotBlocked(uid: string): Promise<void> {
  const snap = await db().doc(`users/${uid}`).get();
  if (!snap.exists || snap.get("blocked") === true) {
    throw new HttpsError("permission-denied", "Admin-এর সাথে যোগাযোগ করুন");
  }
}

export async function logAdmin(
  adminUid: string,
  action: string,
  targetUid?: string | null,
  targetAppId?: string | null,
  note?: string | null,
): Promise<void> {
  await db().collection("admin_logs").add({
    adminUid,
    action,
    targetUid: targetUid ?? null,
    targetAppId: targetAppId ?? null,
    note: note ?? null,
    timestamp: FieldValue.serverTimestamp(),
  });
}

/**
 * Dhaka (UTC+6, no DST) helpers. All expiry math uses Asia/Dhaka wall-clock days:
 * run day = day 1, valid through 23:59:59 Dhaka on day 30.
 */

/** Epoch ms of Dhaka wall-clock (date as if UTC) for a given instant. */
function dhakaWallMs(d: Date): number {
  return d.getTime() + 6 * 3600_000;
}

/** Expiry for a fresh run starting `now`: end of Dhaka day (today + 29 days). */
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

/** Renewal: before expiry -> old expiry + 30 days; after expiry -> fresh 30 days. */
export function renewExpiry(oldExpiry: Timestamp | null, now: Date): Date {
  if (oldExpiry && oldExpiry.toDate().getTime() > now.getTime()) {
    return new Date(oldExpiry.toDate().getTime() + SUBSCRIPTION_DAYS * 86400_000);
  }
  return expiryForNewRun(now);
}

/** Whole Dhaka calendar days from `from` to `to` (to_date - from_date). */
export function dhakaDayDiff(from: Date, to: Date): number {
  const a = new Date(dhakaWallMs(from));
  const b = new Date(dhakaWallMs(to));
  const aDay = Date.UTC(a.getUTCFullYear(), a.getUTCMonth(), a.getUTCDate());
  const bDay = Date.UTC(b.getUTCFullYear(), b.getUTCMonth(), b.getUTCDate());
  return Math.round((bDay - aDay) / 86400_000);
}

/** "2026-12-14" style date in Asia/Dhaka for a given instant. */
export function dhakaDateString(d: Date): string {
  return new Date(dhakaWallMs(d)).toISOString().slice(0, 10);
}

export function generateReferralCode(mobile: string): string {
  const prefix = mobile.slice(0, 4);
  const rand = Math.floor(1000 + Math.random() * 9000);
  return `${prefix}${rand}`;
}

export const MOBILE_RE = /^01\d{9}$/;
export const TXN_RE = /^[A-Za-z0-9]{6,20}$/;
export const CHASSIS_RE = /^[A-Za-z0-9]{6,}$/;
export const PROFESSIONS = ["Student", "Business", "Service", "Driver", "Other"];
