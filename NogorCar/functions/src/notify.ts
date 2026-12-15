import {getMessaging} from "firebase-admin/messaging";
import {FieldValue} from "firebase-admin/firestore";
import {db} from "./util";

/** Create an in-app notice (always delivered, even without push permission). */
export async function createNotice(
  uid: string,
  title: string,
  body: string,
  type = "status",
): Promise<void> {
  await db().collection("notices").add({
    uid,
    title,
    body,
    imageUrl: null,
    type,
    createdAt: FieldValue.serverTimestamp(),
    readBy: [],
    version: 1,
  });
}

/**
 * Send an FCM push to all of the user's registered tokens.
 * Invalid tokens are pruned. Push failures never break the caller.
 */
export async function sendPush(
  uid: string,
  title: string,
  body: string,
): Promise<void> {
  try {
    const snap = await db().doc(`users/${uid}`).get();
    if (!snap.exists) return;
    const raw = snap.get("fcmTokens");
    const tokens: string[] = Array.isArray(raw)
      ? [...new Set(raw.filter((t: unknown) => typeof t === "string" && t !== ""))]
      : [];
    if (tokens.length === 0) return;

    const messaging = getMessaging();
    const dead: string[] = [];
    for (let i = 0; i < tokens.length; i += 500) {
      const chunk = tokens.slice(i, i + 500);
      const res = await messaging.sendEachForMulticast({
        tokens: chunk,
        notification: {title, body},
        data: {title, body},
      });
      res.responses.forEach((r, idx) => {
        if (!r.success) {
          const code = r.error?.code ?? "";
          if (
            code.includes("registration-token-not-registered") ||
            code.includes("invalid-registration-token") ||
            code.includes("invalid-argument")
          ) {
            dead.push(chunk[idx]);
          }
        }
      });
    }
    if (dead.length > 0) {
      await db().doc(`users/${uid}`).update({
        fcmTokens: FieldValue.arrayRemove(...dead),
      });
    }
  } catch (e) {
    console.warn(`sendPush failed for ${uid}:`, e);
  }
}

/** Notice + push together (used on every status change / reminder). */
export async function notifyUser(
  uid: string,
  title: string,
  body: string,
  type = "status",
): Promise<void> {
  await createNotice(uid, title, body, type);
  await sendPush(uid, title, body);
}
