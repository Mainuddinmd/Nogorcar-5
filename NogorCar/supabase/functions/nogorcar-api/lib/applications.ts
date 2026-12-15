// Applications — Supabase port of functions/src/applications.ts.
// Difference vs Firebase: the onDocumentUpdated trigger becomes
// onApplicationStatusChanged(), invoked by the admin actions right after
// they update a row (same titles/bodies and referral sync rules).

import {
  admin,
  ApiError,
  assertNotBlocked,
  CHASSIS_RE,
  Ctx,
  MOBILE_RE,
  requireAuth,
  TXN_RE,
} from "./util.ts";
import {notifyUser} from "./notify.ts";

type AppType = "gps" | "auction";
type Data = Record<string, unknown>;

async function publicPrice(field: string): Promise<number> {
  const {data} = await admin()
    .from("config_public")
    .select("data")
    .eq("id", "public")
    .maybeSingle();
  const cfg = (data as {data?: Record<string, unknown>} | null)?.data ?? {};
  const v = cfg[field];
  if (v === null || v === undefined || v === "") {
    throw new ApiError("failed-precondition", "এই সেবা এখনো চালু হয়নি (দাম নির্ধারণ বাকি)");
  }
  const n = typeof v === "number" ? v : Number(v);
  if (!Number.isFinite(n) || n <= 0) {
    throw new ApiError("failed-precondition", "সঠিক দাম নির্ধারণ করা হয়নি");
  }
  return n;
}

/** Create the referral record on the referred user's first matching submit. */
async function ensureReferral(
  uid: string,
  type: AppType,
  appId: string,
): Promise<void> {
  try {
    const store = admin();
    const {data: user} = await store.from("profiles").select("*").eq("id", uid).maybeSingle();
    if (!user) return;
    const u = user as Record<string, unknown>;
    const referredBy = u.referred_by as string | null;
    const referredTag = u.referred_tag as string | null;
    if (!referredBy || referredTag !== type) return;

    const {data: existing} = await store
      .from("referrals")
      .select("id")
      .eq("referred_uid", uid)
      .eq("tag", type)
      .limit(1);
    if (existing && existing.length > 0) return;

    const {data: referrer} = await store.from("profiles").select("mobile").eq("id", referredBy).maybeSingle();
    await store.from("referrals").insert({
      referrer_uid: referredBy,
      referrer_mobile: String((referrer as {mobile?: string} | null)?.mobile ?? ""),
      tag: type,
      referred_uid: uid,
      referred_mobile: String(u.mobile ?? ""),
      first_application_id: appId,
      status: "pending",
      reward_given: false,
      reward_date: null,
    });
  } catch (e) {
    console.warn("ensureReferral failed:", e);
  }
}

async function submitApplication(
  ctx: Ctx,
  d: Data,
  type: AppType,
): Promise<{appId: string; duplicate?: boolean}> {
  const uid = await requireAuth(ctx);
  await assertNotBlocked(ctx);

  const bkashNumber = String(d.bkashNumber ?? "").trim();
  const transactionId = String(d.transactionId ?? "").trim();
  const requestId =
    typeof d.requestId === "string" && d.requestId.length >= 8 ? d.requestId : null;

  if (!MOBILE_RE.test(bkashNumber)) {
    throw new ApiError("invalid-argument", "সঠিক bKash নম্বর দিন (01XXXXXXXXX)");
  }
  if (!TXN_RE.test(transactionId)) {
    throw new ApiError("invalid-argument", "সঠিক Transaction ID দিন (৬–২০ অক্ষর/সংখ্যা)");
  }

  const extra: Record<string, unknown> = {};
  if (type === "gps") {
    const carName = String(d.carName ?? "").trim();
    if (carName.length < 3) {
      throw new ApiError("invalid-argument", "গাড়ির নাম কমপক্ষে ৩ অক্ষরের হতে হবে");
    }
    extra.car_name = carName;
    extra.whatsapp = null;
  } else {
    const chassisNumber = String(d.chassisNumber ?? "").trim();
    const whatsapp = String(d.whatsappNumber ?? "").trim();
    if (!CHASSIS_RE.test(chassisNumber)) {
      throw new ApiError("invalid-argument", "সঠিক Chassis Number দিন (কমপক্ষে ৬ অক্ষর, English)");
    }
    if (!MOBILE_RE.test(whatsapp)) {
      throw new ApiError("invalid-argument", "সঠিক WhatsApp নম্বর দিন (01XXXXXXXXX)");
    }
    extra.chassis_number = chassisNumber;
    extra.whatsapp = whatsapp;
  }

  const store = admin();

  // Idempotent retry: same requestId from the same user returns the same row.
  if (requestId) {
    const {data: dup} = await store
      .from("applications")
      .select("id")
      .eq("request_id", requestId)
      .eq("uid", uid)
      .limit(1);
    if (dup && dup.length > 0) return {appId: (dup[0] as {id: string}).id, duplicate: true};
  }

  const amount = await publicPrice(type === "gps" ? "gpsPrice" : "auctionPrice");

  const {data: inserted, error} = await store
    .from("applications")
    .insert({
      uid,
      type,
      ...extra,
      bkash_number: bkashNumber,
      transaction_id: transactionId,
      amount,
      status: "pending",
      reject_reason: null,
      device_id: null,
      approved_at: null,
      run_at: null,
      expires_at: null,
      refund_status: null,
      refund_note: null,
      request_id: requestId,
      reminders_sent: {},
    })
    .select("id")
    .single();
  if (error || !inserted) {
    if (/txn_ids|applications_txn|unique|duplicate/i.test(error?.message ?? "")) {
      throw new ApiError("already-exists", "এই Transaction ID আগে ব্যবহৃত হয়েছে");
    }
    throw new ApiError("internal", "আবেদন জমা দেওয়া যায়নি");
  }
  const appId = (inserted as {id: string}).id;

  const {error: txnErr} = await store.from("txn_ids").insert({txn_id: transactionId, app_id: appId});
  if (txnErr) {
    // Race lost on the unique registry — roll the application back.
    await store.from("applications").delete().eq("id", appId);
    throw new ApiError("already-exists", "এই Transaction ID আগে ব্যবহৃত হয়েছে");
  }

  await ensureReferral(uid, type, appId);
  return {appId};
}

/** submitGpsApplication({carName, bkashNumber, transactionId, requestId}) */
export async function submitGpsApplication(ctx: Ctx, d: Data) {
  return submitApplication(ctx, d, "gps");
}

/** submitAuctionApplication({chassisNumber, bkashNumber, transactionId, whatsappNumber, requestId}) */
export async function submitAuctionApplication(ctx: Ctx, d: Data) {
  return submitApplication(ctx, d, "auction");
}

function fmtDate(v: unknown): string {
  if (typeof v === "string" && v.length >= 10) return v.slice(0, 10);
  if (v instanceof Date) return v.toISOString().slice(0, 10);
  return "";
}

/** Referral status sync on the meaningful transitions. */
async function syncReferral(
  uid: string,
  type: AppType,
  newStatus: string,
): Promise<void> {
  const confirm =
    (type === "gps" && newStatus === "approved") ||
    (type === "auction" && newStatus === "paid");
  const reject = newStatus === "rejected";
  if (!confirm && !reject) return;
  const store = admin();
  const {data: rows} = await store
    .from("referrals")
    .select("*")
    .eq("referred_uid", uid)
    .eq("tag", type)
    .limit(1);
  if (!rows || rows.length === 0) return;
  const ref = rows[0] as Record<string, unknown>;
  const cur = String(ref.status ?? "");
  if (confirm && cur !== "confirmed") {
    await store.from("referrals").update({
      status: "confirmed",
      confirmed_at: new Date().toISOString(),
    }).eq("id", ref.id);
  } else if (reject && cur === "pending") {
    await store.from("referrals").update({status: "rejected"}).eq("id", ref.id);
  }
}

/**
 * Status-change side effects (was the Firestore trigger): in-app notice +
 * push to the owner, and referral confirmation/rejection sync. Expiry is
 * handled by the sweep (includes its own d0 notice), so it is skipped here.
 * Call right after an admin action updates applications.status.
 */
export async function onApplicationStatusChanged(
  after: Record<string, unknown>,
  oldStatus: string,
): Promise<void> {
  const newStatus = String(after.status ?? "");
  if (oldStatus === newStatus) return;

  const uid = String(after.uid ?? "");
  if (!uid) return;
  const type = (after.type === "auction" ? "auction" : "gps") as AppType;
  const reason = String(after.reject_reason ?? "");

  let title: string | null = null;
  let body: string | null = null;
  if (type === "gps") {
    if (newStatus === "approved") {
      title = "আবেদন অনুমোদিত হয়েছে";
      body = "আপনার GPS আবেদন অনুমোদিত হয়েছে। Admin GPS চালু (Run) করলে Go to GPS থেকে লাইভ ম্যাপ দেখতে পারবেন।";
    } else if (newStatus === "active") {
      title = "GPS চালু হয়েছে";
      body = `আপনার গাড়ির GPS সাবস্ক্রিপশন চালু হয়েছে। মেয়াদ শেষ: ${fmtDate(after.expires_at)}।`;
    } else if (newStatus === "rejected") {
      title = "আবেদন বাতিল হয়েছে";
      body = reason ? `কারণ: ${reason}` : "আপনার আবেদনটি বাতিল করা হয়েছে।";
    } else if (newStatus === "expired") {
      return; // sweep owns the expiry notice
    }
  } else {
    if (newStatus === "paid") {
      title = "পেমেন্ট নিশ্চিত হয়েছে";
      body = "আপনার Auction Sheet যাচাইয়ের পেমেন্ট নিশ্চিত করা হয়েছে।";
    } else if (newStatus === "processing") {
      title = "Auction Sheet যাচাই চলছে";
      body = "আপনার চাওয়া Chassis Number-এর Auction Sheet যাচাই করা হচ্ছে।";
    } else if (newStatus === "done") {
      title = "Auction Sheet পাঠানো হয়েছে";
      body = "আপনার Auction Sheet WhatsApp-এ পাঠানো হয়েছে।";
    } else if (newStatus === "notfound") {
      title = "Auction Sheet পাওয়া যায়নি";
      const rs = String(after.refund_status ?? "");
      const note = String(after.refund_note ?? "");
      body = `কারণ: ${note || "Sheet পাওয়া যায়নি"}${rs ? ` | Refund: ${rs}` : ""}`;
    } else if (newStatus === "rejected") {
      title = "আবেদন বাতিল হয়েছে";
      body = reason ? `কারণ: ${reason}` : "আপনার আবেদনটি বাতিল করা হয়েছে।";
    }
  }

  if (title && body) {
    await notifyUser(uid, title, body, "status");
  }
  await syncReferral(uid, type, newStatus).catch((e) =>
    console.warn("syncReferral failed:", e),
  );
}
