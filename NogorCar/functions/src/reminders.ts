import {onSchedule} from "firebase-functions/v2/scheduler";
import {Timestamp} from "firebase-admin/firestore";
import {db, dhakaDayDiff} from "./util";
import {notifyUser} from "./notify";

const FALLBACK_TEXTS: Record<string, string> = {
  d7: "আপনার GPS সাবস্ক্রিপশনের মেয়াদ শেষ হতে আর ৭ দিন বাকি। Renew করতে Admin-এর সাথে যোগাযোগ করুন।",
  d3: "আপনার GPS সাবস্ক্রিপশনের মেয়াদ শেষ হতে আর ৩ দিন বাকি। Renew করতে Admin-এর সাথে যোগাযোগ করুন।",
  d1: "আপনার GPS সাবস্ক্রিপশনের মেয়াদ শেষ হতে আর ১ দিন বাকি। Renew করতে Admin-এর সাথে যোগাযোগ করুন।",
  d0: "আপনার GPS মেয়াদ শেষ হয়েছে এবং সেবা বন্ধ করা হয়েছে। নতুন করে চালাতে Admin-এর সাথে যোগাযোগ করুন।",
};

async function reminderTexts(): Promise<Record<string, string>> {
  const snap = await db().doc("config/private").get();
  const rt = (snap.exists ? snap.get("reminderText") : null) as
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

/**
 * 00:05 Asia/Dhaka — expire GPS applications whose 30-day window ended,
 * and drop the owner's GPS session when no active car remains.
 */
export const expireGpsApplications = onSchedule(
  {schedule: "5 0 * * *", timeZone: "Asia/Dhaka"},
  async () => {
    const store = db();
    const texts = await reminderTexts();
    const now = Timestamp.now();
    const q = await store
      .collection("applications")
      .where("status", "==", "active")
      .where("expiresAt", "<=", now)
      .limit(500)
      .get();

    for (const doc of q.docs) {
      const uid = String(doc.get("uid") ?? "");
      await store.doc(`applications/${doc.id}`).update({status: "expired"});
      if (!uid) continue;
      const still = await store
        .collection("applications")
        .where("uid", "==", uid)
        .where("type", "==", "gps")
        .where("status", "==", "active")
        .limit(1)
        .get();
      if (still.empty) {
        await store.doc(`gps_sessions/${uid}`).delete();
      }
      await notifyUser(uid, "GPS মেয়াদ শেষ", texts.d0, "expired");
    }
  },
);

/**
 * 10:00 Asia/Dhaka — send d7/d3/d1 reminders exactly once per application
 * (tracked in `remindersSent` on the application doc).
 */
export const sendExpiryReminders = onSchedule(
  {schedule: "0 10 * * *", timeZone: "Asia/Dhaka"},
  async () => {
    const store = db();
    const texts = await reminderTexts();
    const now = new Date();
    const q = await store
      .collection("applications")
      .where("status", "==", "active")
      .limit(500)
      .get();

    for (const doc of q.docs) {
      const expiresAt = doc.get("expiresAt");
      if (!(expiresAt instanceof Timestamp)) continue;
      const diff = dhakaDayDiff(now, expiresAt.toDate());
      if (diff !== 7 && diff !== 3 && diff !== 1) continue;
      const key = `d${diff}`;
      const sent = (doc.get("remindersSent") ?? {}) as Record<string, unknown>;
      if (sent[key] === true) continue;
      const uid = String(doc.get("uid") ?? "");
      if (!uid) continue;
      await store.doc(`applications/${doc.id}`).update({[`remindersSent.${key}`]: true});
      await notifyUser(uid, "GPS মেয়াদের মনে করিয়ে দেওয়া", texts[key], "reminder");
    }
  },
);
