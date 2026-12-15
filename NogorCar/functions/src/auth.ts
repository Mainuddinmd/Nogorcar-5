import {onCall, HttpsError} from "firebase-functions/v2/https";
import {getAuth} from "firebase-admin/auth";
import {FieldValue, Timestamp} from "firebase-admin/firestore";
import bcrypt from "bcryptjs";
import {
  db,
  requireAuth,
  assertNotBlocked,
  generateReferralCode,
  MOBILE_RE,
  PROFESSIONS,
  MAX_WRONG_ATTEMPTS,
  LOCK_MINUTES,
} from "./util";

const BCRYPT_ROUNDS = 12;

async function hashPassword(password: string): Promise<string> {
  return bcrypt.hash(password, BCRYPT_ROUNDS);
}

/**
 * Shared lockout bookkeeping on a secrets doc:
 * wrongAttempts++ ; at MAX_WRONG_ATTEMPTS set lockUntil = now + LOCK_MINUTES
 * (Firestore server-side Timestamp) and reset the counter.
 * Returns the error message to throw (already recorded).
 */
async function recordWrongAttempt(
  ref: FirebaseFirestore.DocumentReference,
  fields: {attempts: string; lock: string},
): Promise<string> {
  let message = "নম্বর বা Password ভুল";
  await db().runTransaction(async (t) => {
    const snap = await t.get(ref);
    const n = ((snap.get(fields.attempts) as number | undefined) ?? 0) + 1;
    if (n >= MAX_WRONG_ATTEMPTS) {
      t.set(
        ref,
        {
          [fields.attempts]: 0,
          [fields.lock]: Timestamp.fromMillis(
            Date.now() + LOCK_MINUTES * 60_000,
          ),
        },
        {merge: true},
      );
      message = `${MAX_WRONG_ATTEMPTS} বার ভুল হয়েছে! ${LOCK_MINUTES} মিনিট পর্যন্ত লক করা হয়েছে`;
    } else {
      t.set(ref, {[fields.attempts]: n}, {merge: true});
      message = `নম্বর বা Password ভুল (${n}/${MAX_WRONG_ATTEMPTS})`;
    }
  });
  return message;
}

function lockRemainingMinutes(lockUntil: unknown): number | null {
  if (!(lockUntil instanceof Timestamp)) return null;
  const ms = lockUntil.toMillis() - Date.now();
  if (ms <= 0) return null;
  return Math.ceil(ms / 60_000);
}

async function clearAttempts(
  ref: FirebaseFirestore.DocumentReference,
  fields: {attempts: string; lock: string},
): Promise<void> {
  await ref.set({[fields.attempts]: 0, [fields.lock]: null}, {merge: true});
}

/** registerUser({name, mobile, profession, password, termsAccepted, referralCodeFrom?, referralTag?}) -> {token, uid} */
export const registerUser = onCall(async (req) => {
  const d = (req.data ?? {}) as Record<string, unknown>;
  const name = String(d.name ?? "").trim();
  const mobile = String(d.mobile ?? "").trim();
  const profession = String(d.profession ?? "").trim();
  const password = String(d.password ?? "");
  const termsAccepted = d.termsAccepted === true;

  if (name.length < 3) throw new HttpsError("invalid-argument", "নাম কমপক্ষে ৩ অক্ষরের হতে হবে");
  if (!MOBILE_RE.test(mobile)) throw new HttpsError("invalid-argument", "সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)");
  if (!PROFESSIONS.includes(profession)) throw new HttpsError("invalid-argument", "সঠিক পেশা বাছাই করুন");
  if (password.length < 6) throw new HttpsError("invalid-argument", "Password কমপক্ষে ৬ অক্ষরের হতে হবে");
  if (!termsAccepted) throw new HttpsError("invalid-argument", "শর্তাবলীতে সম্মত হতে হবে");

  const store = db();
  const mobileRef = store.doc(`mobiles/${mobile}`);
  const existing = await mobileRef.get();
  if (existing.exists) {
    throw new HttpsError("already-exists", "এই নম্বর আছে, লগইন করুন");
  }

  // Resolve referrer (optional, Web-First ?ref=&tag=).
  let referredBy: string | null = null;
  let referredTag: string | null = null;
  const refCode = typeof d.referralCodeFrom === "string" ? d.referralCodeFrom.trim() : "";
  const refTag = typeof d.referralTag === "string" ? d.referralTag.trim() : "";
  if (refCode && (refTag === "gps" || refTag === "auction")) {
    const q = await store
      .collection("users")
      .where("referralCode", "==", refCode)
      .limit(1)
      .get();
    if (!q.empty) {
      referredBy = q.docs[0].id;
      referredTag = refTag;
    }
  }

  const auth = getAuth();
  const created = await auth.createUser({});
  const uid = created.uid;

  // Unique referral code (own).
  let ownCode = generateReferralCode(mobile);
  for (let i = 0; i < 5; i++) {
    const dup = await store
      .collection("users")
      .where("referralCode", "==", ownCode)
      .limit(1)
      .get();
    if (dup.empty) break;
    ownCode = generateReferralCode(mobile);
  }

  try {
    await store.runTransaction(async (t) => {
      const m = await t.get(mobileRef);
      if (m.exists) {
        throw new HttpsError("already-exists", "এই নম্বর আছে, লগইন করুন");
      }
      t.set(mobileRef, {uid});
      t.set(store.doc(`users/${uid}`), {
        name,
        mobile,
        profession,
        joinDate: FieldValue.serverTimestamp(),
        referralCode: ownCode,
        referredBy,
        referredTag,
        blocked: false,
        fcmTokens: [],
      });
      t.set(store.doc(`secrets/${uid}`), {
        passwordHash: await hashPassword(password),
        wrongAttempts: 0,
        lockUntil: null,
      });
    });
  } catch (e) {
    // Compensate: remove the just-created Auth user.
    await auth.deleteUser(uid).catch(() => undefined);
    throw e;
  }

  const token = await auth.createCustomToken(uid);
  return {token, uid};
});

/** loginUser({mobile, password}) -> {token, uid} */
export const loginUser = onCall(async (req) => {
  const d = (req.data ?? {}) as Record<string, unknown>;
  const mobile = String(d.mobile ?? "").trim();
  const password = String(d.password ?? "");
  if (!MOBILE_RE.test(mobile)) {
    throw new HttpsError("invalid-argument", "সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)");
  }
  if (password.length < 6) {
    throw new HttpsError("invalid-argument", "Password কমপক্ষে ৬ অক্ষরের হতে হবে");
  }

  const store = db();
  const mSnap = await store.doc(`mobiles/${mobile}`).get();
  if (!mSnap.exists) {
    throw new HttpsError("not-found", "এই নম্বর নিবন্ধিত নয়, অনুগ্রহ করে নিবন্ধন করুন");
  }
  const uid = String(mSnap.get("uid"));
  const userSnap = await store.doc(`users/${uid}`).get();
  if (!userSnap.exists) {
    throw new HttpsError("not-found", "এই নম্বর নিবন্ধিত নয়, অনুগ্রহ করে নিবন্ধন করুন");
  }
  if (userSnap.get("blocked") === true) {
    throw new HttpsError("permission-denied", "Admin-এর সাথে যোগাযোগ করুন");
  }

  const secretRef = store.doc(`secrets/${uid}`);
  const secret = await secretRef.get();
  if (!secret.exists) {
    throw new HttpsError("internal", "অ্যাকাউন্ট সম্পূর্ণ হয়নি, Admin-এর সাথে যোগাযোগ করুন");
  }
  const remain = lockRemainingMinutes(secret.get("lockUntil"));
  if (remain !== null) {
    throw new HttpsError("resource-exhausted", `অনুগ্রহ করে ${remain} মিনিট পরে চেষ্টা করুন`);
  }

  const hash = String(secret.get("passwordHash") ?? "");
  const ok = await bcrypt.compare(password, hash);
  if (!ok) {
    const msg = await recordWrongAttempt(secretRef, {
      attempts: "wrongAttempts",
      lock: "lockUntil",
    });
    throw new HttpsError("failed-precondition", msg);
  }

  await clearAttempts(secretRef, {attempts: "wrongAttempts", lock: "lockUntil"});
  const token = await getAuth().createCustomToken(uid);
  return {token, uid};
});

/** adminLogin({username, password}) -> {token, uid} (custom claim admin set by setup script) */
export const adminLogin = onCall(async (req) => {
  const d = (req.data ?? {}) as Record<string, unknown>;
  const username = String(d.username ?? "").trim();
  const password = String(d.password ?? "");

  const store = db();
  const ref = store.doc("secrets/admin");
  const snap = await ref.get();
  if (!snap.exists) {
    throw new HttpsError("failed-precondition", "Admin সেটআপ সম্পন্ন হয়নি");
  }
  const remain = lockRemainingMinutes(snap.get("lockUntil"));
  if (remain !== null) {
    throw new HttpsError("resource-exhausted", `অনুগ্রহ করে ${remain} মিনিট পরে চেষ্টা করুন`);
  }
  const expectedUser = String(snap.get("username") ?? "");
  const hash = String(snap.get("passwordHash") ?? "");
  const userOk = username === expectedUser && expectedUser !== "";
  const passOk = userOk && (await bcrypt.compare(password, hash));
  if (!passOk) {
    const msg = await recordWrongAttempt(ref, {
      attempts: "wrongAttempts",
      lock: "lockUntil",
    });
    throw new HttpsError("failed-precondition", msg.replace("নম্বর বা Password", "Username বা Password"));
  }
  await clearAttempts(ref, {attempts: "wrongAttempts", lock: "lockUntil"});
  const uid = String(snap.get("uid") ?? "");
  if (!uid) throw new HttpsError("internal", "Admin uid পাওয়া যায়নি");
  const token = await getAuth().createCustomToken(uid);
  return {token, uid};
});

/** changePassword({oldPassword, newPassword}) — own password, revokes all sessions. */
export const changePassword = onCall(async (req) => {
  const uid = requireAuth(req);
  await assertNotBlocked(uid);
  const d = (req.data ?? {}) as Record<string, unknown>;
  const oldPassword = String(d.oldPassword ?? "");
  const newPassword = String(d.newPassword ?? "");
  if (newPassword.length < 6) {
    throw new HttpsError("invalid-argument", "নতুন Password কমপক্ষে ৬ অক্ষরের হতে হবে");
  }
  const ref = db().doc(`secrets/${uid}`);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError("internal", "সিক্রেট তথ্য পাওয়া যায়নি");
  const ok = await bcrypt.compare(oldPassword, String(snap.get("passwordHash") ?? ""));
  if (!ok) throw new HttpsError("failed-precondition", "পুরনো Password ভুল");
  await ref.set(
    {passwordHash: await hashPassword(newPassword), wrongAttempts: 0, lockUntil: null},
    {merge: true},
  );
  await getAuth().revokeRefreshTokens(uid);
  return {ok: true};
});

/** updateMyProfile({name?, profession?, mobile?}) */
export const updateMyProfile = onCall(async (req) => {
  const uid = requireAuth(req);
  await assertNotBlocked(uid);
  const d = (req.data ?? {}) as Record<string, unknown>;
  const store = db();
  const userRef = store.doc(`users/${uid}`);
  const userSnap = await userRef.get();
  if (!userSnap.exists) throw new HttpsError("not-found", "ব্যবহারকারী পাওয়া যায়নি");

  const updates: Record<string, unknown> = {};
  if (typeof d.name === "string") {
    const name = d.name.trim();
    if (name.length < 3) throw new HttpsError("invalid-argument", "নাম কমপক্ষে ৩ অক্ষরের হতে হবে");
    updates.name = name;
  }
  if (typeof d.profession === "string") {
    if (!PROFESSIONS.includes(d.profession)) {
      throw new HttpsError("invalid-argument", "সঠিক পেশা বাছাই করুন");
    }
    updates.profession = d.profession;
  }

  const newMobile = typeof d.mobile === "string" ? d.mobile.trim() : null;
  const oldMobile = String(userSnap.get("mobile") ?? "");
  if (newMobile !== null && newMobile !== oldMobile) {
    if (!MOBILE_RE.test(newMobile)) {
      throw new HttpsError("invalid-argument", "সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)");
    }
    await store.runTransaction(async (t) => {
      const targetRef = store.doc(`mobiles/${newMobile}`);
      const target = await t.get(targetRef);
      if (target.exists && String(target.get("uid")) !== uid) {
        throw new HttpsError("already-exists", "এই নম্বর আছে, অন্য নম্বর দিন");
      }
      t.delete(store.doc(`mobiles/${oldMobile}`));
      t.set(targetRef, {uid});
      t.update(userRef, {...updates, mobile: newMobile});
    });
  } else if (Object.keys(updates).length > 0) {
    await userRef.update(updates);
  }
  return {ok: true};
});

/** deleteMyAccount({password}) — removes profile/credentials/session/tokens; admin records stay. */
export const deleteMyAccount = onCall(async (req) => {
  const uid = requireAuth(req);
  const d = (req.data ?? {}) as Record<string, unknown>;
  const password = String(d.password ?? "");
  const store = db();
  const secretRef = store.doc(`secrets/${uid}`);
  const secret = await secretRef.get();
  if (!secret.exists) throw new HttpsError("internal", "সিক্রেট তথ্য পাওয়া যায়নি");
  const ok = await bcrypt.compare(password, String(secret.get("passwordHash") ?? ""));
  if (!ok) throw new HttpsError("failed-precondition", "Password ভুল");

  const userSnap = await store.doc(`users/${uid}`).get();
  const mobile = userSnap.exists ? String(userSnap.get("mobile") ?? "") : "";

  const batch = store.batch();
  batch.delete(store.doc(`gps_sessions/${uid}`));
  batch.delete(store.doc(`gps_credentials/${uid}`));
  batch.delete(secretRef);
  if (mobile) batch.delete(store.doc(`mobiles/${mobile}`));
  batch.delete(store.doc(`users/${uid}`));
  await batch.commit();

  const auth = getAuth();
  await auth.revokeRefreshTokens(uid).catch(() => undefined);
  await auth.deleteUser(uid);
  return {ok: true};
});

/** registerFcmToken({token}) */
export const registerFcmToken = onCall(async (req) => {
  const uid = requireAuth(req);
  const token = String((req.data ?? {}).token ?? "").trim();
  if (!token) throw new HttpsError("invalid-argument", "token দরকার");
  await db().doc(`users/${uid}`).update({
    fcmTokens: FieldValue.arrayUnion(token),
  });
  return {ok: true};
});

/** unregisterFcmToken({token}) */
export const unregisterFcmToken = onCall(async (req) => {
  const uid = requireAuth(req);
  const token = String((req.data ?? {}).token ?? "").trim();
  if (!token) return {ok: true};
  await db().doc(`users/${uid}`).update({
    fcmTokens: FieldValue.arrayRemove(token),
  });
  return {ok: true};
});

/**
 * logoutAll() — logout from every device: revoke refresh tokens and
 * drop the saved GPS session.
 */
export const logoutAll = onCall(async (req) => {
  const uid = requireAuth(req);
  await db().doc(`gps_sessions/${uid}`).delete();
  await getAuth().revokeRefreshTokens(uid);
  return {ok: true};
});
