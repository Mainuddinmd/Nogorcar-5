// Admin actions — Supabase port of functions/src/admin.ts.
// Every status change invokes onApplicationStatusChanged() afterwards,
// replacing the old Firestore trigger.

import {
  admin,
  ApiError,
  Ctx,
  env,
  logAdmin,
  MOBILE_RE,
  renewExpiry,
  requireAdmin,
  revokeUserSessions,
  str,
} from "./util.ts";
import {fetchDevicesWithCredentials} from "./gps.ts";
import {onApplicationStatusChanged} from "./applications.ts";

type Data = Record<string, unknown>;

function optMobile(v: unknown, field: string): string {
  const s = str(v, 32).trim();
  if (s === "") return "";
  if (!MOBILE_RE.test(s)) {
    throw new ApiError("invalid-argument", `${field} সঠিক নয় (01XXXXXXXXX)`);
  }
  return s;
}

function optPrice(v: unknown): number | null {
  if (v === null || v === undefined || v === "") return null;
  const n = typeof v === "number" ? v : Number(v);
  if (!Number.isFinite(n) || n < 0) {
    throw new ApiError("invalid-argument", "দাম সঠিক নয়");
  }
  return n;
}

async function getConfig(table: string): Promise<Record<string, unknown>> {
  const {data} = await admin().from(table).select("data").eq("id", table === "config_public" ? "public" : "private").maybeSingle();
  return ((data as {data?: Record<string, unknown>} | null)?.data ?? {}) as Record<string, unknown>;
}

async function setConfig(table: string, patch: Record<string, unknown>): Promise<void> {
  const id = table === "config_public" ? "public" : "private";
  const current = await getConfig(table);
  await admin().from(table).upsert({
    id,
    data: {...current, ...patch},
    updated_at: new Date().toISOString(),
  });
}

async function getApplication(appId: string) {
  const {data} = await admin().from("applications").select("*").eq("id", appId).maybeSingle();
  return data as Record<string, unknown> | null;
}

async function profileExists(uid: string): Promise<boolean> {
  const {data} = await admin().from("profiles").select("id").eq("id", uid).maybeSingle();
  return !!data;
}

async function touchApplicationStatus(
  app: Record<string, unknown>,
  updates: Record<string, unknown>,
): Promise<void> {
  const oldStatus = String(app.status ?? "");
  const {data, error} = await admin()
    .from("applications")
    .update(updates)
    .eq("id", app.id)
    .select("*")
    .single();
  if (error || !data) throw new ApiError("internal", "আবেদন আপডেট করা যায়নি");
  await onApplicationStatusChanged(data as Record<string, unknown>, oldStatus);
}

/** adminSavePublicConfig({...}) — writes config/public data (guest-readable). */
export async function adminSavePublicConfig(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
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

  await setConfig("config_public", updates);
  await logAdmin(adminUid, "save_public_config", null, null, Object.keys(updates).join(","));
  return {ok: true};
}

/** adminSaveReminderText({d7, d3, d1, d0}) -> config/private.reminderText */
export async function adminSaveReminderText(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
  const reminderText: Record<string, string> = {};
  for (const k of ["d7", "d3", "d1", "d0"]) {
    if (d[k] !== undefined) reminderText[k] = str(d[k], 2000);
  }
  const current = await getConfig("config_private");
  const prev = (current.reminderText ?? {}) as Record<string, string>;
  await setConfig("config_private", {reminderText: {...prev, ...reminderText}});
  await logAdmin(adminUid, "save_reminder_text", null, null, Object.keys(reminderText).join(","));
  return {ok: true};
}

/** adminSavePopup({popupId?, target, imageUrl, text, on}) — new version resets seenBy. */
export async function adminSavePopup(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
  const target = str(d.target, 128).trim() || "broadcast";
  const imageUrl = str(d.imageUrl, 2048);
  const text = str(d.text, 2000);
  const on = d.on !== false;
  const popupId = typeof d.popupId === "string" && d.popupId ? d.popupId : null;

  const store = admin();
  if (target !== "broadcast" && !(await profileExists(target))) {
    throw new ApiError("not-found", "লক্ষ্য ব্যবহারকারী পাওয়া যায়নি");
  }

  if (popupId) {
    const {data: snap} = await store.from("popups").select("*").eq("id", popupId).maybeSingle();
    if (!snap) throw new ApiError("not-found", "Popup পাওয়া যায়নি");
    const version = (Number((snap as Record<string, unknown>).version ?? 0) || 0) + 1;
    const {error} = await store.from("popups").update({
      target,
      image_url: imageUrl || null,
      text,
      on,
      version,
      seen_by: [],
    }).eq("id", popupId);
    if (error) throw new ApiError("internal", "Popup আপডেট করা যায়নি");
    await logAdmin(adminUid, "update_popup", null, popupId, `v${version} -> ${target}`);
    return {ok: true, popupId, version};
  }

  const {data: inserted, error} = await store.from("popups").insert({
    target,
    image_url: imageUrl || null,
    text,
    on,
    version: 1,
    seen_by: [],
  }).select("id").single();
  if (error || !inserted) throw new ApiError("internal", "Popup তৈরি করা যায়নি");
  const id = (inserted as {id: string}).id;
  await logAdmin(adminUid, "create_popup", null, id, `-> ${target}`);
  return {ok: true, popupId: id, version: 1};
}

/** adminSendNotice({targetUid, title, body, imageUrl?}) — targetUid = uid | "broadcast" */
export async function adminSendNotice(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
  const targetUid = str(d.targetUid, 128).trim();
  const title = str(d.title, 120).trim();
  const body = str(d.body, 2000).trim();
  if (!targetUid || !title || !body) {
    throw new ApiError("invalid-argument", "লক্ষ্য, শিরোনাম ও বার্তা দরকার");
  }
  if (targetUid !== "broadcast" && !(await profileExists(targetUid))) {
    throw new ApiError("not-found", "ব্যবহারকারী পাওয়া যায়নি");
  }
  const {data: inserted, error} = await admin().from("notices").insert({
    uid: targetUid,
    title,
    body,
    image_url: str(d.imageUrl, 2048) || null,
    type: "admin",
    read_by: [],
    version: 1,
  }).select("id").single();
  if (error || !inserted) throw new ApiError("internal", "Notice পাঠানো যায়নি");
  const noticeId = (inserted as {id: string}).id;
  await logAdmin(adminUid, "send_notice", targetUid === "broadcast" ? null : targetUid, null, title);
  return {ok: true, noticeId};
}

/** adminApproveGps({appId}) — payment verified; Run is separate. */
export async function adminApproveGps(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
  const appId = str(d.appId, 128);
  const app = await getApplication(appId);
  if (!app) throw new ApiError("not-found", "আবেদন পাওয়া যায়নি");
  if (app.type !== "gps" || app.status !== "pending") {
    throw new ApiError("failed-precondition", "শুধু Pending GPS আবেদন অনুমোদন করা যায়");
  }
  await touchApplicationStatus(app, {
    status: "approved",
    approved_at: new Date().toISOString(),
  });
  await logAdmin(adminUid, "approve_gps", String(app.uid ?? ""), appId, null);
  return {ok: true};
}

/** adminRejectApplication({appId, reason}) — GPS & auction. */
export async function adminRejectApplication(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
  const appId = str(d.appId, 128);
  const reason = str(d.reason, 500).trim();
  if (!reason) throw new ApiError("invalid-argument", "Reject-এর কারণ লিখুন");
  const app = await getApplication(appId);
  if (!app) throw new ApiError("not-found", "আবেদন পাওয়া যায়নি");
  const status = String(app.status ?? "");
  if (!["pending", "approved", "paid", "processing"].includes(status)) {
    throw new ApiError("failed-precondition", "এই অবস্থা থেকে Reject করা যায় না");
  }
  await touchApplicationStatus(app, {status: "rejected", reject_reason: reason});
  await logAdmin(adminUid, "reject_application", String(app.uid ?? ""), appId, reason);
  return {ok: true};
}

/** adminListGpsDevices({username, password}) — one-off GPS login for the Run picker. */
export async function adminListGpsDevices(ctx: Ctx, d: Data) {
  await requireAdmin(ctx);
  const username = str(d.username, 256).trim();
  const password = str(d.password, 256);
  if (!username || !password) {
    throw new ApiError("invalid-argument", "GPS username/password দরকার");
  }
  try {
    const devices = await fetchDevicesWithCredentials(username, password);
    return {
      devices: devices.map((x) => ({
        id: x.id,
        name: x.name,
        status: x.status,
        lat: x.lat,
        lng: x.lng,
      })),
    };
  } catch (e) {
    if (e instanceof ApiError) throw e;
    throw new ApiError("failed-precondition", "GPS লগইন হয়নি — Username/Password যাচাই করুন");
  }
}

/**
 * adminRunGps({appId, deviceId, gpsUsername?, gpsPassword?})
 * Verifies the GPS account owns deviceId, saves credentials (owner-read),
 * starts/renews the 30-day window. App never generates GPS credentials.
 */
export async function adminRunGps(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
  const appId = str(d.appId, 128);
  const deviceId = str(d.deviceId, 128).trim();
  if (!deviceId) throw new ApiError("invalid-argument", "deviceId বাছুন");

  const store = admin();
  const app = await getApplication(appId);
  if (!app) throw new ApiError("not-found", "আবেদন পাওয়া যায়নি");
  if (app.type !== "gps") {
    throw new ApiError("failed-precondition", "শুধু GPS আবেদনে Run দেওয়া যায়");
  }
  const status = String(app.status ?? "");
  if (status !== "approved" && status !== "active") {
    throw new ApiError("failed-precondition", "আগে Approve করুন, তারপর Run দিন");
  }
  const uid = String(app.uid ?? "");

  let username = str(d.gpsUsername, 256).trim();
  let password = str(d.gpsPassword, 256);
  if (!username || !password) {
    const {data: creds} = await store.from("gps_credentials").select("*").eq("uid", uid).maybeSingle();
    if (!creds) {
      throw new ApiError("invalid-argument", "GPS username/password দিন");
    }
    const c = creds as Record<string, unknown>;
    username = String(c.username ?? "");
    password = String(c.password ?? "");
  }

  // Verify login + device ownership against the real GPS account.
  let devices;
  try {
    devices = await fetchDevicesWithCredentials(username, password);
  } catch (e) {
    if (e instanceof ApiError) throw e;
    throw new ApiError("failed-precondition", "GPS লগইন যাচাই হয়নি");
  }
  if (!devices.some((x) => x.id === deviceId)) {
    throw new ApiError(
      "failed-precondition",
      "এই ডিভাইসটি এই GPS account-এ পাওয়া যায়নি",
    );
  }

  const oldExpiry = typeof app.expires_at === "string" ? new Date(app.expires_at) : null;
  const expiresAt = renewExpiry(
    oldExpiry && !Number.isNaN(oldExpiry.getTime()) ? oldExpiry : null,
    new Date(),
  );

  await store.from("gps_credentials").upsert({uid, username, password});
  // Force a fresh GPS login with the (possibly new) credentials next time.
  await store.from("gps_sessions").delete().eq("uid", uid);

  const wasApprovedOnly = status === "approved";
  const nowIso = new Date().toISOString();
  await touchApplicationStatus(app, {
    status: "active",
    device_id: deviceId,
    run_at: nowIso,
    ...(wasApprovedOnly ? {approved_at: nowIso} : {}),
    expires_at: expiresAt.toISOString(),
  });
  await logAdmin(adminUid, "run_gps", uid, appId, `device ${deviceId}, expiry ${expiresAt.toISOString()}`);
  return {ok: true, expiresAt: expiresAt.toISOString()};
}

/** adminSetAuctionStatus({appId, status, refundStatus?, refundNote?}) */
export async function adminSetAuctionStatus(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
  const appId = str(d.appId, 128);
  const status = str(d.status, 32);
  if (!["paid", "processing", "done", "notfound"].includes(status)) {
    throw new ApiError("invalid-argument", "সঠিক auction status দিন");
  }
  const app = await getApplication(appId);
  if (!app) throw new ApiError("not-found", "আবেদন পাওয়া যায়নি");
  if (app.type !== "auction") {
    throw new ApiError("failed-precondition", "এটি auction আবেদন নয়");
  }
  const updates: Record<string, unknown> = {status};
  if (status === "notfound") {
    const refundStatus = str(d.refundStatus, 32);
    if (!["pending", "refunded", "adjusted"].includes(refundStatus)) {
      throw new ApiError("invalid-argument", "Refund status বাছুন (Pending/Refunded/সমন্বয়)");
    }
    updates.refund_status = refundStatus;
    updates.refund_note = str(d.refundNote, 500);
  }
  await touchApplicationStatus(app, updates);
  await logAdmin(
    adminUid,
    `auction_${status}`,
    String(app.uid ?? ""),
    appId,
    status === "notfound" ? str(d.refundNote, 500) : null,
  );
  return {ok: true};
}

/** adminBlockUser({uid, blocked}) — block also drops the GPS session. */
export async function adminBlockUser(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
  const uid = str(d.uid, 128);
  const blocked = d.blocked === true;
  if (!(await profileExists(uid))) throw new ApiError("not-found", "ব্যবহারকারী পাওয়া যায়নি");
  await admin().from("profiles").update({blocked}).eq("id", uid);
  if (blocked) {
    await revokeUserSessions(uid);
    await admin().from("gps_sessions").delete().eq("uid", uid);
  }
  await logAdmin(adminUid, blocked ? "block_user" : "unblock_user", uid, null, null);
  return {ok: true};
}

/** adminResetPassword({uid, newPassword}) */
export async function adminResetPassword(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
  const uid = str(d.uid, 128);
  const newPassword = str(d.newPassword, 256);
  if (newPassword.length < 6) {
    throw new ApiError("invalid-argument", "নতুন Password কমপক্ষে ৬ অক্ষরের হতে হবে");
  }
  if (!(await profileExists(uid))) {
    throw new ApiError("not-found", "ব্যবহারকারীর সিক্রেট তথ্য নেই");
  }
  const {error} = await admin().auth.admin.updateUserById(uid, {password: newPassword});
  if (error) throw new ApiError("internal", "Password reset করা যায়নি");
  await clearLoginGuard(uid);
  await revokeUserSessions(uid);
  await logAdmin(adminUid, "reset_password", uid, null, "password reset (value not logged)");
  return {ok: true};
}

async function clearLoginGuard(uid: string): Promise<void> {
  await admin().from("login_guards").upsert({id: uid, wrong_attempts: 0, lock_until: null});
}

/** adminRewardReferral({refId}) — manual reward confirmation. */
export async function adminRewardReferral(ctx: Ctx, d: Data) {
  const adminUid = await requireAdmin(ctx);
  const refId = str(d.refId, 128);
  const {data: snap} = await admin().from("referrals").select("*").eq("id", refId).maybeSingle();
  if (!snap) throw new ApiError("not-found", "Referral পাওয়া যায়নি");
  await admin().from("referrals").update({
    reward_given: true,
    reward_date: new Date().toISOString(),
  }).eq("id", refId);
  await logAdmin(
    adminUid,
    "referral_reward",
    String((snap as Record<string, unknown>).referrer_uid ?? ""),
    null,
    `ref ${refId}`,
  );
  return {ok: true};
}

/** adminCloudinarySign({folder}) — signed Cloudinary upload params (admin only).
 *  Parses CLOUDINARY_URL=cloudinary://<api_key>:<api_secret>@<cloud_name>.
 *  The api_secret never leaves the server; the client uploads directly. */
export async function adminCloudinarySign(ctx: Ctx, d: Data) {
  await requireAdmin(ctx);
  const folderRaw = str(d.folder, 64).trim();
  const folder = ["sliders", "popups"].includes(folderRaw)
    ? folderRaw
    : "nogorcar";
  const m = /^cloudinary:\/\/([^:]+):([^@]+)@(.+)$/.exec(
    env("CLOUDINARY_URL").trim(),
  );
  if (!m) {
    throw new ApiError("failed-precondition", "Cloudinary কনফিগার করা হয়নি");
  }
  const [, apiKey, apiSecret, cloudName] = m;
  const timestamp = Math.floor(Date.now() / 1000);
  const toSign = `folder=${folder}&timestamp=${timestamp}`;
  const digest = await crypto.subtle.digest(
    "SHA-1",
    new TextEncoder().encode(toSign + apiSecret),
  );
  const signature = [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  return {cloudName, apiKey, timestamp, signature, folder};
}
