import {onCall, HttpsError} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";
import {createHash} from "crypto";
import {getAuth} from "firebase-admin/auth";
import {FieldValue, Timestamp} from "firebase-admin/firestore";
import bcrypt from "bcryptjs";
import {
  db,
  requireAdmin,
  logAdmin,
  renewExpiry,
  MOBILE_RE,
} from "./util";
import {fetchDevicesWithCredentials} from "./gps";
import {createNotice} from "./notify";

function str(v: unknown, max: number): string {
  const s = typeof v === "string" ? v : v == null ? "" : String(v);
  return s.slice(0, max);
}

function optMobile(v: unknown, field: string): string {
  const s = str(v, 32).trim();
  if (s === "") return "";
  if (!MOBILE_RE.test(s)) {
    throw new HttpsError("invalid-argument", `${field} সঠিক নয় (01XXXXXXXXX)`);
  }
  return s;
}

function optPrice(v: unknown): number | null {
  if (v === null || v === undefined || v === "") return null;
  const n = typeof v === "number" ? v : Number(v);
  if (!Number.isFinite(n) || n < 0) {
    throw new HttpsError("invalid-argument", "দাম সঠিক নয়");
  }
  return n;
}

/** adminSavePublicConfig({...}) — writes config/public (guest-readable). */
export const adminSavePublicConfig = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const d = (req.data ?? {}) as Record<string, unknown>;
  const updates: Record<string, unknown> = {};

  if (Array.isArray(d.sliderImages)) {
    updates.sliderImages = d.sliderImages
      .filter((s): s is string => typeof s === "string" && s.startsWith("http"))
      .slice(0, 20);
  }
  if (d.adminText !== undefined) updates.adminText = str(d.adminText, 5000);
  if (d.gpsPrice !== undefined) updates.gpsPrice = optPrice(d.gpsPrice);
  if (d.gpsBkash !== undefined) updates.gpsBkash = optMobile(d.gpsBkash, "GPS bKash নম্বর");
  if (d.auctionPrice !== undefined) updates.auctionPrice = optPrice(d.auctionPrice);
  if (d.auctionBkash !== undefined) {
    updates.auctionBkash = optMobile(d.auctionBkash, "Auction bKash নম্বর");
  }
  if (d.whatsapp !== undefined) updates.whatsapp = optMobile(d.whatsapp, "WhatsApp");
  if (d.shareMessage !== undefined) updates.shareMessage = str(d.shareMessage, 1000);
  if (d.termsUrl !== undefined) updates.termsUrl = str(d.termsUrl, 500);
  if (d.privacyUrl !== undefined) updates.privacyUrl = str(d.privacyUrl, 500);
  if (d.tileUrl !== undefined) updates.tileUrl = str(d.tileUrl, 500);

  if (Array.isArray(d.gpsTools)) {
    const allowedActions = ["reports", "maintenance", "sharing", "command", "sensors", "drivers", "address"];
    updates.gpsTools = d.gpsTools.slice(0, 13).map((t) => {
      const tool = (t ?? {}) as Record<string, unknown>;
      const action = str(tool.action, 32);
      return {
        key: str(tool.key, 32),
        label: str(tool.label, 40),
        icon: str(tool.icon, 40),
        order: typeof tool.order === "number" ? tool.order : 0,
        on: tool.on !== false,
        action: allowedActions.includes(action) ? action : null,
      };
    });
  }

  updates.updatedAt = FieldValue.serverTimestamp();
  await db().doc("config/public").set(updates, {merge: true});
  await logAdmin(adminUid, "save_public_config", null, null, Object.keys(updates).join(","));
  return {ok: true};
});

/** adminSaveReminderText({d7, d3, d1, d0}) -> config/private.reminderText */
export const adminSaveReminderText = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const d = (req.data ?? {}) as Record<string, unknown>;
  const reminderText: Record<string, string> = {};
  for (const k of ["d7", "d3", "d1", "d0"]) {
    if (d[k] !== undefined) reminderText[k] = str(d[k], 2000);
  }
  await db()
    .doc("config/private")
    .set({reminderText}, {merge: true});
  await logAdmin(adminUid, "save_reminder_text", null, null, Object.keys(reminderText).join(","));
  return {ok: true};
});

/** adminSavePopup({popupId?, target, imageUrl, text, on}) — new version resets seenBy. */
export const adminSavePopup = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const d = (req.data ?? {}) as Record<string, unknown>;
  const target = str(d.target, 128).trim() || "broadcast";
  const imageUrl = str(d.imageUrl, 2048);
  const text = str(d.text, 2000);
  const on = d.on !== false;
  const popupId = typeof d.popupId === "string" && d.popupId ? d.popupId : null;

  const store = db();
  if (target !== "broadcast") {
    const u = await store.doc(`users/${target}`).get();
    if (!u.exists) throw new HttpsError("not-found", "লক্ষ্য ব্যবহারকারী পাওয়া যায়নি");
  }

  if (popupId) {
    const ref = store.doc(`popups/${popupId}`);
    const snap = await ref.get();
    if (!snap.exists) throw new HttpsError("not-found", "Popup পাওয়া যায়নি");
    const version = (Number(snap.get("version") ?? 0) || 0) + 1;
    await ref.update({
      target,
      imageUrl: imageUrl || null,
      text,
      on,
      version,
      seenBy: [],
    });
    await logAdmin(adminUid, "update_popup", null, popupId, `v${version} -> ${target}`);
    return {ok: true, popupId, version};
  }

  const ref = store.collection("popups").doc();
  await ref.set({
    target,
    imageUrl: imageUrl || null,
    text,
    on,
    version: 1,
    seenBy: [],
    createdAt: FieldValue.serverTimestamp(),
  });
  await logAdmin(adminUid, "create_popup", null, ref.id, `-> ${target}`);
  return {ok: true, popupId: ref.id, version: 1};
});

/** adminSendNotice({targetUid, title, body, imageUrl?}) — targetUid = uid | "broadcast" */
export const adminSendNotice = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const d = (req.data ?? {}) as Record<string, unknown>;
  const targetUid = str(d.targetUid, 128).trim();
  const title = str(d.title, 120).trim();
  const body = str(d.body, 2000).trim();
  if (!targetUid || !title || !body) {
    throw new HttpsError("invalid-argument", "লক্ষ্য, শিরোনাম ও বার্তা দরকার");
  }
  if (targetUid !== "broadcast") {
    const u = await db().doc(`users/${targetUid}`).get();
    if (!u.exists) throw new HttpsError("not-found", "ব্যবহারকারী পাওয়া যায়নি");
  }
  const ref = db().collection("notices").doc();
  await ref.set({
    uid: targetUid,
    title,
    body,
    imageUrl: str(d.imageUrl, 2048) || null,
    type: "admin",
    createdAt: FieldValue.serverTimestamp(),
    readBy: [],
    version: 1,
  });
  await logAdmin(adminUid, "send_notice", targetUid === "broadcast" ? null : targetUid, null, title);
  return {ok: true, noticeId: ref.id};
});

/** adminApproveGps({appId}) — payment verified; Run is separate. */
export const adminApproveGps = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const appId = str(req.data?.appId, 128);
  const ref = db().doc(`applications/${appId}`);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "আবেদন পাওয়া যায়নি");
  if (snap.get("type") !== "gps" || snap.get("status") !== "pending") {
    throw new HttpsError("failed-precondition", "শুধু Pending GPS আবেদন অনুমোদন করা যায়");
  }
  await ref.update({status: "approved", approvedAt: FieldValue.serverTimestamp()});
  await logAdmin(adminUid, "approve_gps", String(snap.get("uid")), appId, null);
  return {ok: true};
});

/** adminRejectApplication({appId, reason}) — GPS & auction. */
export const adminRejectApplication = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const appId = str(req.data?.appId, 128);
  const reason = str(req.data?.reason, 500).trim();
  if (!reason) throw new HttpsError("invalid-argument", "Reject-এর কারণ লিখুন");
  const ref = db().doc(`applications/${appId}`);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "আবেদন পাওয়া যায়নি");
  const status = String(snap.get("status") ?? "");
  if (!["pending", "approved", "paid", "processing"].includes(status)) {
    throw new HttpsError("failed-precondition", "এই অবস্থা থেকে Reject করা যায় না");
  }
  await ref.update({status: "rejected", rejectReason: reason});
  await logAdmin(adminUid, "reject_application", String(snap.get("uid")), appId, reason);
  return {ok: true};
});

/** adminListGpsDevices({username, password}) — one-off GPS login for the Run picker. */
export const adminListGpsDevices = onCall(async (req) => {
  requireAdmin(req);
  const username = str(req.data?.username, 256).trim();
  const password = str(req.data?.password, 256);
  if (!username || !password) {
    throw new HttpsError("invalid-argument", "GPS username/password দরকার");
  }
  try {
    const devices = await fetchDevicesWithCredentials(username, password);
    return {
      devices: devices.map((d) => ({
        id: d.id,
        name: d.name,
        status: d.status,
        lat: d.lat,
        lng: d.lng,
      })),
    };
  } catch (e) {
    if (e instanceof HttpsError) throw e;
    throw new HttpsError("failed-precondition", "GPS লগইন হয়নি — Username/Password যাচাই করুন");
  }
});

/**
 * adminRunGps({appId, deviceId, gpsUsername?, gpsPassword?})
 * Verifies the GPS account owns deviceId, saves credentials (owner-read),
 * starts/renews the 30-day window. App never generates GPS credentials.
 */
export const adminRunGps = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const d = (req.data ?? {}) as Record<string, unknown>;
  const appId = str(d.appId, 128);
  const deviceId = str(d.deviceId, 128).trim();
  if (!deviceId) throw new HttpsError("invalid-argument", "deviceId বাছুন");

  const store = db();
  const ref = store.doc(`applications/${appId}`);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "আবেদন পাওয়া যায়নি");
  if (snap.get("type") !== "gps") {
    throw new HttpsError("failed-precondition", "শুধু GPS আবেদনে Run দেওয়া যায়");
  }
  const status = String(snap.get("status") ?? "");
  if (status !== "approved" && status !== "active") {
    throw new HttpsError("failed-precondition", "আগে Approve করুন, তারপর Run দিন");
  }
  const uid = String(snap.get("uid"));

  let username = str(d.gpsUsername, 256).trim();
  let password = str(d.gpsPassword, 256);
  if (!username || !password) {
    const creds = await store.doc(`gps_credentials/${uid}`).get();
    if (!creds.exists) {
      throw new HttpsError("invalid-argument", "GPS username/password দিন");
    }
    username = String(creds.get("username") ?? "");
    password = String(creds.get("password") ?? "");
  }

  // Verify login + device ownership against the real GPS account.
  let devices;
  try {
    devices = await fetchDevicesWithCredentials(username, password);
  } catch (e) {
    if (e instanceof HttpsError) throw e;
    throw new HttpsError("failed-precondition", "GPS লগইন যাচাই হয়নি");
  }
  if (!devices.some((x) => x.id === deviceId)) {
    throw new HttpsError(
      "failed-precondition",
      "এই ডিভাইসটি এই GPS account-এ পাওয়া যায়নি",
    );
  }

  const oldExpiry = snap.get("expiresAt") as Timestamp | null;
  const expiresAt = renewExpiry(
    oldExpiry instanceof Timestamp ? oldExpiry : null,
    new Date(),
  );

  await store.doc(`gps_credentials/${uid}`).set({username, password}, {merge: true});
  // Force a fresh GPS login with the (possibly new) credentials next time.
  await store.doc(`gps_sessions/${uid}`).delete();

  const wasApprovedOnly = status === "approved";
  await ref.update({
    status: "active",
    deviceId,
    runAt: FieldValue.serverTimestamp(),
    ...(wasApprovedOnly ? {approvedAt: FieldValue.serverTimestamp()} : {}),
    expiresAt: Timestamp.fromDate(expiresAt),
  });
  await logAdmin(adminUid, "run_gps", uid, appId, `device ${deviceId}, expiry ${expiresAt.toISOString()}`);
  return {ok: true, expiresAt: expiresAt.toISOString()};
});

/** adminSetAuctionStatus({appId, status, refundStatus?, refundNote?}) */
export const adminSetAuctionStatus = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const d = (req.data ?? {}) as Record<string, unknown>;
  const appId = str(d.appId, 128);
  const status = str(d.status, 32);
  if (!["paid", "processing", "done", "notfound"].includes(status)) {
    throw new HttpsError("invalid-argument", "সঠিক auction status দিন");
  }
  const ref = db().doc(`applications/${appId}`);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "আবেদন পাওয়া যায়নি");
  if (snap.get("type") !== "auction") {
    throw new HttpsError("failed-precondition", "এটি auction আবেদন নয়");
  }
  const updates: Record<string, unknown> = {status};
  if (status === "notfound") {
    const refundStatus = str(d.refundStatus, 32);
    if (!["pending", "refunded", "adjusted"].includes(refundStatus)) {
      throw new HttpsError("invalid-argument", "Refund status বাছুন (Pending/Refunded/সমন্বয়)");
    }
    updates.refundStatus = refundStatus;
    updates.refundNote = str(d.refundNote, 500);
  }
  await ref.update(updates);
  await logAdmin(
    adminUid,
    `auction_${status}`,
    String(snap.get("uid")),
    appId,
    status === "notfound" ? str(d.refundNote, 500) : null,
  );
  return {ok: true};
});

/** adminBlockUser({uid, blocked}) — block also revokes sessions + GPS access. */
export const adminBlockUser = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const uid = str(req.data?.uid, 128);
  const blocked = req.data?.blocked === true;
  const ref = db().doc(`users/${uid}`);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "ব্যবহারকারী পাওয়া যায়নি");
  await ref.update({blocked});
  if (blocked) {
    await getAuth().revokeRefreshTokens(uid).catch(() => undefined);
    await db().doc(`gps_sessions/${uid}`).delete();
  }
  await logAdmin(adminUid, blocked ? "block_user" : "unblock_user", uid, null, null);
  return {ok: true};
});

/** adminResetPassword({uid, newPassword}) — revokes all sessions. */
export const adminResetPassword = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const uid = str(req.data?.uid, 128);
  const newPassword = str(req.data?.newPassword, 256);
  if (newPassword.length < 6) {
    throw new HttpsError("invalid-argument", "নতুন Password কমপক্ষে ৬ অক্ষরের হতে হবে");
  }
  const ref = db().doc(`secrets/${uid}`);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "ব্যবহারকারীর সিক্রেট তথ্য নেই");
  await ref.set(
    {
      passwordHash: await bcrypt.hash(newPassword, 12),
      wrongAttempts: 0,
      lockUntil: null,
    },
    {merge: true},
  );
  await getAuth().revokeRefreshTokens(uid).catch(() => undefined);
  await logAdmin(adminUid, "reset_password", uid, null, "password reset (value not logged)");
  return {ok: true};
});

/** adminRewardReferral({refId}) — manual reward confirmation. */
export const adminRewardReferral = onCall(async (req) => {
  const adminUid = requireAdmin(req);
  const refId = str(req.data?.refId, 128);
  const ref = db().doc(`referrals/${refId}`);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("not-found", "Referral পাওয়া যায়নি");
  await ref.update({
    rewardGiven: true,
    rewardDate: FieldValue.serverTimestamp(),
  });
  await logAdmin(
    adminUid,
    "referral_reward",
    String(snap.get("referrerUid") ?? ""),
    null,
    `ref ${refId}`,
  );
  return {ok: true};
});

const CLOUDINARY_URL = defineSecret("CLOUDINARY_URL");

/** adminCloudinarySign({folder}) — signed Cloudinary upload params (admin only).
 *  Parses CLOUDINARY_URL=cloudinary://<api_key>:<api_secret>@<cloud_name>.
 *  The api_secret never leaves the server; the client uploads directly. */
export const adminCloudinarySign = onCall(
  {secrets: [CLOUDINARY_URL]},
  async (req) => {
    requireAdmin(req);
    const folderRaw = str(req.data?.folder, 64).trim();
    const folder = ["sliders", "popups"].includes(folderRaw)
      ? folderRaw
      : "nogorcar";
    const m = /^cloudinary:\/\/([^:]+):([^@]+)@(.+)$/.exec(
      CLOUDINARY_URL.value().trim(),
    );
    if (!m) {
      throw new HttpsError("failed-precondition", "Cloudinary কনফিগার করা হয়নি");
    }
    const [, apiKey, apiSecret, cloudName] = m;
    const timestamp = Math.floor(Date.now() / 1000);
    const toSign = `folder=${folder}&timestamp=${timestamp}`;
    const signature = createHash("sha1")
      .update(toSign + apiSecret)
      .digest("hex");
    return {cloudName, apiKey, timestamp, signature, folder};
  },
);

// Re-exported for admin notice helper parity (created above inline).
export {createNotice};
