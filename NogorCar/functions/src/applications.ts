import {onCall, HttpsError} from "firebase-functions/v2/https";
import {onDocumentUpdated} from "firebase-functions/v2/firestore";
import {FieldValue, Timestamp} from "firebase-admin/firestore";
import {
  db,
  requireAuth,
  assertNotBlocked,
  MOBILE_RE,
  TXN_RE,
  CHASSIS_RE,
} from "./util";
import {notifyUser} from "./notify";

type AppType = "gps" | "auction";

async function publicPrice(field: string): Promise<number> {
  const snap = await db().doc("config/public").get();
  const v = snap.exists ? snap.get(field) : undefined;
  if (v === null || v === undefined || v === "") {
    throw new HttpsError(
      "failed-precondition",
      "এই সেবা এখনো চালু হয়নি (দাম নির্ধারণ বাকি)",
    );
  }
  const n = typeof v === "number" ? v : Number(v);
  if (!Number.isFinite(n) || n <= 0) {
    throw new HttpsError("failed-precondition", "সঠিক দাম নির্ধারণ করা হয়নি");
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
    const userSnap = await db().doc(`users/${uid}`).get();
    if (!userSnap.exists) return;
    const referredBy = userSnap.get("referredBy") as string | null;
    const referredTag = userSnap.get("referredTag") as string | null;
    if (!referredBy || referredTag !== type) return;

    const existing = await db()
      .collection("referrals")
      .where("referredUid", "==", uid)
      .where("tag", "==", type)
      .limit(1)
      .get();
    if (!existing.empty) return;

    const referrerSnap = await db().doc(`users/${referredBy}`).get();
    await db().collection("referrals").add({
      referrerUid: referredBy,
      referrerMobile: referrerSnap.exists
        ? String(referrerSnap.get("mobile") ?? "")
        : "",
      tag: type,
      referredUid: uid,
      referredMobile: String(userSnap.get("mobile") ?? ""),
      firstApplicationId: appId,
      status: "pending",
      rewardGiven: false,
      rewardDate: null,
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (e) {
    console.warn("ensureReferral failed:", e);
  }
}

async function submitApplication(
  req: import("firebase-functions/v2/https").CallableRequest,
  type: AppType,
): Promise<{appId: string; duplicate?: boolean}> {
  const uid = requireAuth(req);
  await assertNotBlocked(uid);
  const d = (req.data ?? {}) as Record<string, unknown>;

  const bkashNumber = String(d.bkashNumber ?? "").trim();
  const transactionId = String(d.transactionId ?? "").trim();
  const requestId =
    typeof d.requestId === "string" && d.requestId.length >= 8
      ? d.requestId
      : null;

  if (!MOBILE_RE.test(bkashNumber)) {
    throw new HttpsError("invalid-argument", "সঠিক bKash নম্বর দিন (01XXXXXXXXX)");
  }
  if (!TXN_RE.test(transactionId)) {
    throw new HttpsError("invalid-argument", "সঠিক Transaction ID দিন (৬–২০ অক্ষর/সংখ্যা)");
  }

  const extra: Record<string, unknown> = {};
  if (type === "gps") {
    const carName = String(d.carName ?? "").trim();
    if (carName.length < 3) {
      throw new HttpsError("invalid-argument", "গাড়ির নাম কমপক্ষে ৩ অক্ষরের হতে হবে");
    }
    extra.carName = carName;
    extra.whatsapp = null;
  } else {
    const chassisNumber = String(d.chassisNumber ?? "").trim();
    const whatsapp = String(d.whatsappNumber ?? "").trim();
    if (!CHASSIS_RE.test(chassisNumber)) {
      throw new HttpsError("invalid-argument", "সঠিক Chassis Number দিন (কমপক্ষে ৬ অক্ষর, English)");
    }
    if (!MOBILE_RE.test(whatsapp)) {
      throw new HttpsError("invalid-argument", "সঠিক WhatsApp নম্বর দিন (01XXXXXXXXX)");
    }
    extra.chassisNumber = chassisNumber;
    extra.whatsapp = whatsapp;
  }

  const store = db();

  // Idempotent retry: same requestId from the same user returns the same doc.
  if (requestId) {
    const dup = await store
      .collection("applications")
      .where("requestId", "==", requestId)
      .where("uid", "==", uid)
      .limit(1)
      .get();
    if (!dup.empty) return {appId: dup.docs[0].id, duplicate: true};
  }

  const amount = await publicPrice(type === "gps" ? "gpsPrice" : "auctionPrice");

  const appRef = store.collection("applications").doc();
  const txnRef = store.doc(`txnIds/${transactionId}`);
  await store.runTransaction(async (t) => {
    const txnSnap = await t.get(txnRef);
    if (txnSnap.exists) {
      throw new HttpsError("already-exists", "এই Transaction ID আগে ব্যবহৃত হয়েছে");
    }
    t.set(txnRef, {appId: appRef.id});
    t.set(appRef, {
      uid,
      type,
      ...extra,
      bkashNumber,
      transactionId,
      amount,
      status: "pending",
      rejectReason: null,
      deviceId: null,
      submittedAt: FieldValue.serverTimestamp(),
      approvedAt: null,
      runAt: null,
      expiresAt: null,
      refundStatus: null,
      refundNote: null,
      requestId,
      remindersSent: {},
    });
  });

  await ensureReferral(uid, type, appRef.id);
  return {appId: appRef.id};
}

/** submitGpsApplication({carName, bkashNumber, transactionId, requestId}) */
export const submitGpsApplication = onCall(async (req) =>
  submitApplication(req, "gps"),
);

/** submitAuctionApplication({chassisNumber, bkashNumber, transactionId, whatsappNumber, requestId}) */
export const submitAuctionApplication = onCall(async (req) =>
  submitApplication(req, "auction"),
);

function fmtDate(v: unknown): string {
  if (v instanceof Timestamp) return v.toDate().toISOString().slice(0, 10);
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
  const q = await db()
    .collection("referrals")
    .where("referredUid", "==", uid)
    .where("tag", "==", type)
    .limit(1)
    .get();
  if (q.empty) return;
  const ref = db().doc(`referrals/${q.docs[0].id}`);
  const cur = String(q.docs[0].get("status") ?? "");
  if (confirm && cur !== "confirmed") {
    await ref.update({
      status: "confirmed",
      confirmedAt: FieldValue.serverTimestamp(),
    });
  } else if (reject && cur === "pending") {
    await ref.update({status: "rejected"});
  }
}

/**
 * On every application status change: in-app notice + push to the owner,
 * and referral confirmation/rejection sync. Expiry is handled by the
 * 00:05 scheduler (includes its own d0 notice), so it is skipped here.
 */
export const onApplicationStatusChanged = onDocumentUpdated(
  "applications/{appId}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after) return;
    const oldStatus = String(before.status ?? "");
    const newStatus = String(after.status ?? "");
    if (oldStatus === newStatus) return;

    const uid = String(after.uid ?? "");
    if (!uid) return;
    const type = (after.type === "auction" ? "auction" : "gps") as AppType;
    const reason = String(after.rejectReason ?? "");

    let title: string | null = null;
    let body: string | null = null;
    if (type === "gps") {
      if (newStatus === "approved") {
        title = "আবেদন অনুমোদিত হয়েছে";
        body = "আপনার GPS আবেদন অনুমোদিত হয়েছে। Admin GPS চালু (Run) করলে Go to GPS থেকে লাইভ ম্যাপ দেখতে পারবেন।";
      } else if (newStatus === "active") {
        title = "GPS চালু হয়েছে";
        body = `আপনার গাড়ির GPS সাবস্ক্রিপশন চালু হয়েছে। মেয়াদ শেষ: ${fmtDate(after.expiresAt)}।`;
      } else if (newStatus === "rejected") {
        title = "আবেদন বাতিল হয়েছে";
        body = reason ? `কারণ: ${reason}` : "আপনার আবেদনটি বাতিল করা হয়েছে।";
      } else if (newStatus === "expired") {
        return; // scheduler owns the expiry notice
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
        const rs = String(after.refundStatus ?? "");
        const note = String(after.refundNote ?? "");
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
  },
);
