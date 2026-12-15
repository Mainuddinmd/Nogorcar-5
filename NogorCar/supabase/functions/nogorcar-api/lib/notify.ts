// Notices + FCM push. Port of functions/src/notify.ts.
// Push uses FCM HTTP v1 with a service-account JSON secret
// (FCM_SERVICE_ACCOUNT_JSON + FCM_PROJECT_ID). Without those secrets push
// is skipped silently — in-app notices are always created.

import {admin, env} from "./util.ts";

/** Create an in-app notice (always delivered, even without push permission). */
export async function createNotice(
  uid: string,
  title: string,
  body: string,
  type = "status",
): Promise<void> {
  const {error} = await admin().from("notices").insert({
    uid,
    title,
    body,
    image_url: null,
    type,
    read_by: [],
    version: 1,
  });
  if (error) console.warn("createNotice failed:", error.message);
}

function base64UrlEncode(bytes: Uint8Array): string {
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function pemToDer(pem: string): Uint8Array {
  const b64 = pem.replace(/-----BEGIN [^-]+-----/g, "").replace(/-----END [^-]+-----/g, "").replace(/\s+/g, "");
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

// deno-lint-ignore no-explicit-any
let cachedAccessToken: {token: string; exp: number} | null = null;

async function fcmAccessToken(sa: {
  client_email: string;
  private_key: string;
  token_uri?: string;
}): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedAccessToken && cachedAccessToken.exp > now + 60) return cachedAccessToken.token;
  const enc = new TextEncoder();
  const header = base64UrlEncode(enc.encode(JSON.stringify({alg: "RS256", typ: "JWT"})));
  const payload = base64UrlEncode(
    enc.encode(JSON.stringify({
      iss: sa.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: sa.token_uri ?? "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    })),
  );
  const signingInput = `${header}.${payload}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(sa.private_key).buffer as ArrayBuffer,
    {name: "RSASSA-PKCS1-v1_5", hash: "SHA-256"},
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, enc.encode(signingInput));
  const jwt = `${signingInput}.${base64UrlEncode(new Uint8Array(sig))}`;
  const res = await fetch(sa.token_uri ?? "https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: {"Content-Type": "application/x-www-form-urlencoded"},
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!res.ok) throw new Error(`FCM token exchange failed (${res.status})`);
  const json = await res.json() as {access_token: string; expires_in?: number};
  cachedAccessToken = {token: json.access_token, exp: now + (json.expires_in ?? 3600)};
  return json.access_token;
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
    const saJson = env("FCM_SERVICE_ACCOUNT_JSON");
    const projectId = env("FCM_PROJECT_ID");
    if (!saJson || !projectId) return; // push not configured — notices still work
    const sa = JSON.parse(saJson) as {
      client_email: string;
      private_key: string;
      token_uri?: string;
    };

    const {data} = await admin()
      .from("profiles")
      .select("fcm_tokens")
      .eq("id", uid)
      .maybeSingle();
    const raw = (data as {fcm_tokens?: unknown} | null)?.fcm_tokens;
    const tokens: string[] = Array.isArray(raw)
      ? [...new Set(raw.filter((t: unknown) => typeof t === "string" && t !== ""))] as string[]
      : [];
    if (tokens.length === 0) return;

    const accessToken = await fcmAccessToken(sa);
    const dead: string[] = [];
    for (const token of tokens) {
      try {
        const res = await fetch(
          `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${accessToken}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              message: {
                token,
                notification: {title, body},
                data: {title, body},
              },
            }),
          },
        );
        if (!res.ok) {
          const text = await res.text().catch(() => "");
          if (/UNREGISTERED|INVALID_ARGUMENT/i.test(text)) dead.push(token);
        }
      } catch {
        // per-token failure: ignore
      }
    }
    if (dead.length > 0) {
      const alive = tokens.filter((t) => !dead.includes(t));
      await admin().from("profiles").update({fcm_tokens: alive}).eq("id", uid);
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
