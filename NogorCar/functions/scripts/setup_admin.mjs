// One-time Admin account setup (NogorCar).
// The admin password is NEVER in code/prompt/repo: it comes from the
// ADMIN_PASSWORD environment variable (minimum 12 characters).
//
// Prerequisite: Application Default Credentials, e.g.
//   gcloud auth application-default login
// or set GOOGLE_APPLICATION_CREDENTIALS to a service-account key JSON.
//
// Usage (from the functions/ folder, after `npm install`):
//   $env:ADMIN_PASSWORD="your-strong-password"; node scripts/setup_admin.mjs
// Re-running only rotates the password (username stays 'mainuddin' unless
// ADMIN_USERNAME is set) and keeps the same Auth uid + admin claim.

import {initializeApp, applicationDefault} from "firebase-admin/app";
import {getAuth} from "firebase-admin/auth";
import {getFirestore, FieldValue} from "firebase-admin/firestore";
import bcrypt from "bcryptjs";

const username = (process.env.ADMIN_USERNAME || "mainuddin").trim();
const password = process.env.ADMIN_PASSWORD || "";

if (password.length < 12) {
  console.error("ADMIN_PASSWORD পরিবেশ ভেরিয়েবল দরকার (কমপক্ষে ১২ অক্ষর)।");
  console.error('PowerShell: $env:ADMIN_PASSWORD="********"; node scripts/setup_admin.mjs');
  process.exit(1);
}

initializeApp({credential: applicationDefault()});

const auth = getAuth();
const db = getFirestore();
const ref = db.doc("secrets/admin");
const existing = await ref.get();
const passwordHash = await bcrypt.hash(password, 12);

if (existing.exists) {
  const uid = String(existing.get("uid") ?? "");
  await auth.setCustomUserClaims(uid, {admin: true});
  await ref.set(
    {
      username,
      passwordHash,
      wrongAttempts: 0,
      lockUntil: null,
    },
    {merge: true},
  );
  console.log(`Admin password হালনাগাদ হয়েছে (username: ${username}, uid: ${uid})।`);
} else {
  const created = await auth.createUser({displayName: "NogorCar Admin"});
  await auth.setCustomUserClaims(created.uid, {admin: true});
  await ref.set({
    uid: created.uid,
    username,
    passwordHash,
    wrongAttempts: 0,
    lockUntil: null,
    createdAt: FieldValue.serverTimestamp(),
  });
  console.log(`Admin account তৈরি হয়েছে (username: ${username}, uid: ${created.uid})।`);
  console.log("এই password কোথাও লিখে রাখবেন না; কোডে/রিপোতে কখনো রাখবেন না।");
}
