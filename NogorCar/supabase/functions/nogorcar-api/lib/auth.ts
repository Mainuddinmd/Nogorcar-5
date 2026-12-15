// Auth actions — Supabase port of functions/src/auth.ts.
// Identity: GoTrue (auth.users). Mobile users get a synthetic email
// (<mobile>@mobile.nogorcar.app) so mobile+password works without an SMS
// provider; email users use their real email. Both can log in.
// Passwords are verified by GoTrue (anon client signInWithPassword);
// this server additionally enforces lockout (login_guards), blocked
// state, referral capture and profile bookkeeping — same messages/rules
// as the Firebase version.

import {
  admin,
  anon,
  ApiError,
  assertNotBlocked,
  assertNotLocked,
  clearGuard,
  Ctx,
  env,
  generateReferralCode,
  isSyntheticMobileEmail,
  loadProfile,
  MOBILE_RE,
  mobileToEmail,
  PROFESSIONS,
  recordWrongAttempt,
  requireAuth,
  revokeUserSessions,
  str,
} from "./util.ts";

type Data = Record<string, unknown>;

async function verifyPassword(email: string, password: string): Promise<boolean> {
  const {error} = await anon().auth.signInWithPassword({email, password});
  return !error;
}

async function profileByMobile(mobile: string) {
  const {data} = await admin().from("profiles").select("*").eq("mobile", mobile).maybeSingle();
  return data as Record<string, unknown> | null;
}

async function profileByEmail(email: string) {
  const {data} = await admin().from("profiles").select("*").eq("email", email).maybeSingle();
  return data as Record<string, unknown> | null;
}

/** registerUser({name, mobile, profession, password, termsAccepted, email?, referralCodeFrom?, referralTag?}) -> {uid, authEmail} */
export async function registerUser(_ctx: Ctx, d: Data) {
  const name = String(d.name ?? "").trim();
  const mobile = String(d.mobile ?? "").trim();
  const profession = String(d.profession ?? "").trim();
  const password = String(d.password ?? "");
  const termsAccepted = d.termsAccepted === true;
  const emailRaw = typeof d.email === "string" ? d.email.trim() : "";

  if (name.length < 3) throw new ApiError("invalid-argument", "নাম কমপক্ষে ৩ অক্ষরের হতে হবে");
  if (!MOBILE_RE.test(mobile)) throw new ApiError("invalid-argument", "সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)");
  if (!PROFESSIONS.includes(profession)) throw new ApiError("invalid-argument", "সঠিক পেশা বাছাই করুন");
  if (password.length < 6) throw new ApiError("invalid-argument", "Password কমপক্ষে ৬ অক্ষরের হতে হবে");
  if (!termsAccepted) throw new ApiError("invalid-argument", "শর্তাবলীতে সম্মত হতে হবে");
  if (emailRaw && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(emailRaw)) {
    throw new ApiError("invalid-argument", "সঠিক Email দিন");
  }
  const authEmail = emailRaw || mobileToEmail(mobile);

  const store = admin();
  const {data: mobileTaken} = await store.from("mobiles").select("uid").eq("mobile", mobile).maybeSingle();
  if (mobileTaken) throw new ApiError("already-exists", "এই নম্বর আছে, লগইন করুন");

  // Resolve referrer (optional, Web-First ?ref=&tag=).
  let referredBy: string | null = null;
  let referredTag: string | null = null;
  const refCode = typeof d.referralCodeFrom === "string" ? d.referralCodeFrom.trim() : "";
  const refTag = typeof d.referralTag === "string" ? d.referralTag.trim() : "";
  if (refCode && (refTag === "gps" || refTag === "auction")) {
    const {data: refRow} = await store.from("profiles").select("id").eq("referral_code", refCode).maybeSingle();
    if (refRow) {
      referredBy = (refRow as {id: string}).id;
      referredTag = refTag;
    }
  }

  const {data: created, error: createErr} = await store.auth.admin.createUser({
    email: authEmail,
    password,
    email_confirm: true,
    user_metadata: {mobile, name},
  });
  if (createErr || !created?.user) {
    const msg = createErr?.message ?? "";
    if (/already.*registered|already.*exists/i.test(msg)) {
      throw new ApiError("already-exists", "এই নম্বর আছে, লগইন করুন");
    }
    throw new ApiError("internal", "রেজিস্ট্রেশন ব্যর্থ হয়েছে, আবার চেষ্টা করুন");
  }
  const uid = created.user.id;

  // Unique referral code (own).
  let ownCode = generateReferralCode(mobile);
  for (let i = 0; i < 5; i++) {
    const {data: dup} = await store.from("profiles").select("id").eq("referral_code", ownCode).maybeSingle();
    if (!dup) break;
    ownCode = generateReferralCode(mobile);
  }

  const {error: profErr} = await store.from("profiles").insert({
    id: uid,
    name,
    email: authEmail,
    mobile,
    profession,
    referral_code: ownCode,
    referred_by: referredBy,
    referred_tag: referredTag,
    blocked: false,
    is_admin: false,
    fcm_tokens: [],
  });
  if (!profErr) {
    const {error: mobErr} = await store.from("mobiles").insert({mobile, uid});
    if (!mobErr) return {uid, authEmail};
  }
  // Compensate: remove the just-created Auth user.
  await store.auth.admin.deleteUser(uid).catch(() => undefined);
  throw new ApiError("already-exists", "এই নম্বর আছে, লগইন করুন");
}

/** loginUser({mobile?, email?, identity?, password}) -> {uid, authEmail} */
export async function loginUser(_ctx: Ctx, d: Data) {
  const identity = String(d.identity ?? d.email ?? d.mobile ?? "").trim();
  const password = String(d.password ?? "");
  if (password.length < 6) throw new ApiError("invalid-argument", "Password কমপক্ষে ৬ অক্ষরের হতে হবে");

  let profile: Record<string, unknown> | null = null;
  if (identity.includes("@")) {
    profile = await profileByEmail(identity);
  } else if (MOBILE_RE.test(identity)) {
    profile = await profileByMobile(identity);
  } else {
    throw new ApiError("invalid-argument", "সঠিক মোবাইল নম্বর বা Email দিন");
  }
  if (!profile) {
    throw new ApiError("not-found", "এই নম্বর নিবন্ধিত নয়, অনুগ্রহ করে নিবন্ধন করুন");
  }
  if (profile.blocked === true) {
    throw new ApiError("permission-denied", "Admin-এর সাথে যোগাযোগ করুন");
  }
  const uid = String(profile.id);
  const authEmail = String(profile.email ?? "");
  if (!authEmail) throw new ApiError("internal", "অ্যাকাউন্ট সম্পূর্ণ হয়নি, Admin-এর সাথে যোগাযোগ করুন");

  await assertNotLocked(uid);
  const ok = await verifyPassword(authEmail, password);
  if (!ok) {
    const msg = await recordWrongAttempt(uid);
    throw new ApiError("failed-precondition", msg);
  }
  await clearGuard(uid);
  return {uid, authEmail};
}

function adminEmail(): string {
  return env("ADMIN_EMAIL") || "admin@nogorcar.app";
}

/** adminLogin({username, password}) -> {uid, authEmail} (username from secrets/env). */
export async function adminLogin(_ctx: Ctx, d: Data) {
  const username = String(d.username ?? "").trim();
  const password = String(d.password ?? "");
  const expectedUser = env("ADMIN_USERNAME") || "mainuddin";

  await assertNotLocked("admin");
  const profile = await profileByEmail(adminEmail());
  if (!profile || profile.is_admin !== true) {
    throw new ApiError("failed-precondition", "Admin সেটআপ সম্পন্ন হয়নি");
  }
  const userOk = username === expectedUser && expectedUser !== "";
  const passOk = userOk && (await verifyPassword(adminEmail(), password));
  if (!passOk) {
    const msg = await recordWrongAttempt("admin", "Username বা Password");
    throw new ApiError("failed-precondition", msg);
  }
  await clearGuard("admin");
  return {uid: String(profile.id), authEmail: adminEmail()};
}

/** bootstrapAdmin({password, name?, mobile?}) — one-time setup, x-setup-token header required. */
export async function bootstrapAdmin(_ctx: Ctx, d: Data, headers: Headers) {
  const token = env("SETUP_TOKEN");
  if (!token || headers.get("x-setup-token") !== token) {
    throw new ApiError("failed-precondition", "Setup disabled বা token ভুল");
  }
  const password = String(d.password ?? "");
  if (password.length < 12) {
    throw new ApiError("invalid-argument", "Admin Password কমপক্ষে ১২ অক্ষরের হতে হবে");
  }
  const email = adminEmail();
  const store = admin();

  let uid: string | null = null;
  const {data: created, error} = await store.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: {admin: true},
  });
  if (created?.user) {
    uid = created.user.id;
  } else {
    // User exists: find it and reset the password.
    const {data: list} = await store.auth.admin.listUsers({page: 1, perPage: 1000});
    const found = list?.users?.find((u) => u.email === email);
    if (!found) throw new ApiError("internal", error?.message ?? "Admin তৈরি করা যায়নি");
    uid = found.id;
    await store.auth.admin.updateUserById(uid, {password});
  }

  const mobile = str(d.mobile, 32).trim() || env("ADMIN_MOBILE") || "01000000001";
  const name = str(d.name, 120).trim() || "Admin";
  const {data: existing} = await store.from("profiles").select("referral_code").eq("id", uid).maybeSingle();
  const referralCode = (existing as {referral_code?: string} | null)?.referral_code || generateReferralCode(mobile);
  const {error: upErr} = await store.from("profiles").upsert({
    id: uid,
    name,
    email,
    mobile,
    profession: "Other",
    referral_code: referralCode,
    blocked: false,
    is_admin: true,
  });
  if (upErr) throw new ApiError("internal", "Admin profile তৈরি করা যায়নি");
  await store.from("mobiles").upsert({mobile, uid});
  return {ok: true, uid, email};
}

/** changePassword({oldPassword, newPassword}) — own password. */
export async function changePassword(ctx: Ctx, d: Data) {
  const uid = await requireAuth(ctx);
  await assertNotBlocked(ctx);
  const oldPassword = String(d.oldPassword ?? "");
  const newPassword = String(d.newPassword ?? "");
  if (newPassword.length < 6) throw new ApiError("invalid-argument", "নতুন Password কমপক্ষে ৬ অক্ষরের হতে হবে");
  const profile = await loadProfile(ctx);
  const email = String(profile?.email ?? "");
  if (!email) throw new ApiError("internal", "সিক্রেট তথ্য পাওয়া যায়নি");
  const ok = await verifyPassword(email, oldPassword);
  if (!ok) throw new ApiError("failed-precondition", "পুরনো Password ভুল");
  const {error} = await admin().auth.admin.updateUserById(uid, {password: newPassword});
  if (error) throw new ApiError("internal", "Password বদলানো যায়নি");
  await clearGuard(uid);
  await revokeUserSessions(uid);
  return {ok: true};
}

/** updateMyProfile({name?, profession?, mobile?}) */
export async function updateMyProfile(ctx: Ctx, d: Data) {
  const uid = await requireAuth(ctx);
  await assertNotBlocked(ctx);
  const store = admin();
  const profile = await loadProfile(ctx);
  if (!profile) throw new ApiError("not-found", "ব্যবহারকারী পাওয়া যায়নি");

  const updates: Record<string, unknown> = {};
  if (typeof d.name === "string") {
    const name = d.name.trim();
    if (name.length < 3) throw new ApiError("invalid-argument", "নাম কমপক্ষে ৩ অক্ষরের হতে হবে");
    updates.name = name;
  }
  if (typeof d.profession === "string") {
    if (!PROFESSIONS.includes(d.profession)) {
      throw new ApiError("invalid-argument", "সঠিক পেশা বাছাই করুন");
    }
    updates.profession = d.profession;
  }

  const newMobile = typeof d.mobile === "string" ? d.mobile.trim() : null;
  const oldMobile = String(profile.mobile ?? "");
  if (newMobile !== null && newMobile !== oldMobile) {
    if (!MOBILE_RE.test(newMobile)) {
      throw new ApiError("invalid-argument", "সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)");
    }
    const {data: taken} = await store.from("mobiles").select("uid").eq("mobile", newMobile).maybeSingle();
    if (taken && String((taken as {uid: string}).uid) !== uid) {
      throw new ApiError("already-exists", "এই নম্বর আছে, অন্য নম্বর দিন");
    }
    // Keep synthetic-email login in sync with the new mobile.
    const email = String(profile.email ?? "");
    if (isSyntheticMobileEmail(email)) {
      const {error} = await store.auth.admin.updateUserById(uid, {
        email: mobileToEmail(newMobile),
        email_confirm: true,
      });
      if (error) throw new ApiError("internal", "নম্বর বদলানো যায়নি");
      updates.email = mobileToEmail(newMobile);
    }
    await store.from("mobiles").delete().eq("mobile", oldMobile);
    await store.from("mobiles").insert({mobile: newMobile, uid});
    updates.mobile = newMobile;
  }

  if (Object.keys(updates).length > 0) {
    const {error} = await store.from("profiles").update(updates).eq("id", uid);
    if (error) throw new ApiError("internal", "Profile আপডেট করা যায়নি");
  }
  return {ok: true};
}

/** deleteMyAccount({password}) — profile rows deleted; admin/application records stay (uid set null). */
export async function deleteMyAccount(ctx: Ctx, d: Data) {
  const uid = await requireAuth(ctx);
  const password = String(d.password ?? "");
  const store = admin();
  const profile = await loadProfile(ctx);
  const email = String(profile?.email ?? "");
  if (!profile || !email) throw new ApiError("internal", "সিক্রেট তথ্য পাওয়া যায়নি");
  const ok = await verifyPassword(email, password);
  if (!ok) throw new ApiError("failed-precondition", "Password ভুল");

  const mobile = String(profile.mobile ?? "");
  await store.from("gps_sessions").delete().eq("uid", uid);
  await store.from("gps_credentials").delete().eq("uid", uid);
  await store.from("gps_guards").delete().eq("uid", uid);
  await store.from("login_guards").delete().eq("id", uid);
  if (mobile) await store.from("mobiles").delete().eq("mobile", mobile);
  const {error} = await store.from("profiles").delete().eq("id", uid);
  if (error) throw new ApiError("internal", "অ্যাকাউন্ট মোছা যায়নি");
  await store.auth.admin.deleteUser(uid).catch(() => undefined);
  return {ok: true};
}

/** registerFcmToken({token}) */
export async function registerFcmToken(ctx: Ctx, d: Data) {
  const uid = await requireAuth(ctx);
  const token = String(d.token ?? "").trim();
  if (!token) throw new ApiError("invalid-argument", "token দরকার");
  const profile = await loadProfile(ctx);
  const tokens = new Set([
    ...((profile?.fcm_tokens as string[] | undefined) ?? []),
    token,
  ]);
  await admin().from("profiles").update({fcm_tokens: [...tokens]}).eq("id", uid);
  return {ok: true};
}

/** unregisterFcmToken({token}) */
export async function unregisterFcmToken(ctx: Ctx, d: Data) {
  const uid = await requireAuth(ctx);
  const token = String(d.token ?? "").trim();
  if (!token) return {ok: true};
  const profile = await loadProfile(ctx);
  const tokens = ((profile?.fcm_tokens as string[] | undefined) ?? []).filter((t) => t !== token);
  await admin().from("profiles").update({fcm_tokens: tokens}).eq("id", uid);
  return {ok: true};
}

/** logoutAll() — drop the saved GPS session (refresh-token revoke is best effort). */
export async function logoutAll(ctx: Ctx) {
  const uid = await requireAuth(ctx);
  await admin().from("gps_sessions").delete().eq("uid", uid);
  await revokeUserSessions(uid);
  return {ok: true};
}
