import {onCall, HttpsError, CallableRequest} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";
import {FieldValue, Timestamp} from "firebase-admin/firestore";
import {createCipheriv, createDecipheriv, randomBytes} from "node:crypto";
import {normalizeItems, findRawById, extractGroups, NormDevice} from "./normalize";
import {db, requireAuth} from "./util";

// Step 0 verified against the live account (2026-12-14): Method A works —
// POST /api/login {email,password} -> user_api_hash; data endpoints live
// under /api/<name>?user_api_hash=... (get_devices, get_alerts, get_events,
// get_reports_types, get_reports, sharing, get_user_drivers, get_sensors,
// get_services). get_history needs from_date/to_date/from_time/to_time.
// Method B (web session + /objects/items_json) is kept only as a fallback
// and is NOT verified. send_gprs_command / generate_report / create-share
// have never been exercised (see docs/gps_api.md).

const BASE = "https://gps.autofastgps.com";
const KEY = defineSecret("GPS_SESSION_KEY"); // 32 byte, base64
const opts = {secrets: [KEY]};
type Jar = Map<string, string>;

const TIMEOUT_MS = 15000;

async function call(
  jar: Jar,
  url: string,
  init: RequestInit = {},
): Promise<Response> {
  const headers = new Headers(init.headers);
  headers.set(
    "Cookie",
    [...jar].map(([k, v]) => `${k}=${v}`).join("; "),
  );
  const res = await fetch(new URL(url, BASE), {
    ...init,
    headers,
    redirect: "manual",
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  const anyHeaders = res.headers as Headers & {
    getSetCookie?: () => string[];
  };
  for (const c of anyHeaders.getSetCookie?.() ?? []) {
    const pair = c.split(";")[0];
    const i = pair.indexOf("=");
    if (i > 0) jar.set(pair.slice(0, i), pair.slice(i + 1));
  }
  return res;
}

async function itemsB(jar: Jar): Promise<unknown> {
  const res = await call(jar, "/objects/items_json", {
    headers: {"X-Requested-With": "XMLHttpRequest"},
  });
  const type = res.headers.get("content-type") ?? "";
  if (res.status !== 200 || !type.includes("json")) {
    throw new HttpsError("unauthenticated", "GPS-এ আবার লগইন করুন");
  }
  return res.json();
}

async function webLogin(email: string, password: string): Promise<Jar> {
  const jar: Jar = new Map();
  const html = await (await call(jar, "/authentication/create")).text();
  if (/captcha/i.test(html)) {
    throw new HttpsError("failed-precondition", "GPS লগইন পেজে CAPTCHA আছে — Admin-এর সাথে যোগাযোগ করুন");
  }
  const token = html.match(/name="_token"[^>]*value="([^"]+)"/)?.[1];
  const action = html.match(/<form[^>]*action="([^"]+)"/)?.[1];
  if (!token || !action || new URL(action, BASE).origin !== BASE) {
    throw new HttpsError("unavailable", "GPS লগইন পেজ বদলে গেছে");
  }
  await call(jar, action, {
    method: "POST",
    body: new URLSearchParams({_token: token, email, password}),
  });
  await itemsB(jar); // login succeeds when items_json answers
  return jar;
}

function findApiHash(obj: unknown): string | null {
  if (!obj || typeof obj !== "object") return null;
  for (const v of Object.values(obj as Record<string, unknown>)) {
    if (typeof v === "object" && v !== null) {
      const hit = findApiHash(v);
      if (hit) return hit;
    }
  }
  const rec = obj as Record<string, unknown>;
  const h = rec.user_api_hash;
  return typeof h === "string" && h.length > 0 ? h : null;
}

async function apiLogin(email: string, password: string): Promise<string | null> {
  try {
    const res = await fetch(`${BASE}/api/login`, {
      method: "POST",
      headers: {"Content-Type": "application/json", Accept: "application/json"},
      body: JSON.stringify({email, password}),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    if (!res.ok) return null;
    const json: unknown = await res.json().catch(() => null);
    return findApiHash(json);
  } catch {
    return null;
  }
}

async function apiGet(
  apiHash: string,
  path: string,
  params: Record<string, string> = {},
): Promise<unknown> {
  const qs = new URLSearchParams({lang: "en", user_api_hash: apiHash, ...params});
  const res = await fetch(`${BASE}/api/${path}?${qs}`, {
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  if (!res.ok) {
    throw new HttpsError("unavailable", `GPS সেবা উত্তর দিচ্ছে না (${path})`);
  }
  return res.json().catch(() => {
    throw new HttpsError("unavailable", `GPS সেবা থেকে সঠিক তথ্য পাওয়া যায়নি (${path})`);
  });
}

async function apiPost(
  apiHash: string,
  path: string,
  body: URLSearchParams,
): Promise<unknown> {
  const qs = new URLSearchParams({lang: "en", user_api_hash: apiHash});
  const res = await fetch(`${BASE}/api/${path}?${qs}`, {
    method: "POST",
    headers: {"Content-Type": "application/x-www-form-urlencoded"},
    body: body.toString(),
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  if (!res.ok) {
    throw new HttpsError("unavailable", `GPS সেবা উত্তর দিচ্ছে না (${path})`);
  }
  const text = await res.text();
  try {
    return JSON.parse(text) as unknown;
  } catch {
    return {result: text.slice(0, 200)};
  }
}

type Session =
  | {kind: "A"; apiHash: string}
  | {kind: "B"; jar: Jar};

async function tryLogin(email: string, password: string): Promise<Session> {
  const hash = await apiLogin(email, password);
  if (hash) return {kind: "A", apiHash: hash};
  const jar = await webLogin(email, password);
  return {kind: "B", jar};
}

/** Fetch + normalize devices with a one-off login (used by Admin Run picker). */
export async function fetchDevicesWithCredentials(
  email: string,
  password: string,
): Promise<NormDevice[]> {
  const s = await tryLogin(email, password);
  const raw =
    s.kind === "A" ? await apiGet(s.apiHash, "get_devices") : await itemsB(s.jar);
  return normalizeItems(raw);
}

function seal(text: string): string {
  const iv = randomBytes(12);
  const c = createCipheriv("aes-256-gcm", Buffer.from(KEY.value(), "base64"), iv);
  const data = Buffer.concat([c.update(text, "utf8"), c.final()]);
  return Buffer.concat([iv, c.getAuthTag(), data]).toString("base64");
}

function open(sealed: string): string {
  const b = Buffer.from(sealed, "base64");
  const d = createDecipheriv(
    "aes-256-gcm",
    Buffer.from(KEY.value(), "base64"),
    b.subarray(0, 12),
  );
  d.setAuthTag(b.subarray(12, 28));
  return Buffer.concat([d.update(b.subarray(28)), d.final()]).toString("utf8");
}

/** Verify login + block state + subscription validity; return active device ids. */
async function access(req: CallableRequest) {
  const uid = requireAuth(req);
  const store = db();
  const user = await store.doc(`users/${uid}`).get();
  if (!user.exists || user.get("blocked")) {
    throw new HttpsError("permission-denied", "Admin-এর সাথে যোগাযোগ করুন");
  }
  const apps = await store
    .collection("applications")
    .where("uid", "==", uid)
    .where("type", "==", "gps")
    .where("status", "==", "active")
    .where("expiresAt", ">", Timestamp.now())
    .get();
  if (apps.empty) {
    throw new HttpsError("permission-denied", "GPS-এর মেয়াদ শেষ");
  }
  return {
    uid,
    db: store,
    ids: new Set(apps.docs.map((a) => String(a.get("deviceId")))),
  };
}

async function loadSession(uid: string): Promise<Session> {
  const snap = await db().doc(`gps_sessions/${uid}`).get();
  if (!snap.exists) {
    throw new HttpsError("unauthenticated", "GPS-এ আবার লগইন করুন");
  }
  const kind = String(snap.get("kind") ?? "");
  if (kind === "A" && typeof snap.get("apiHash") === "string") {
    return {kind: "A", apiHash: open(String(snap.get("apiHash")))};
  }
  if (kind === "B" && typeof snap.get("cookie") === "string") {
    const arr = JSON.parse(open(String(snap.get("cookie")))) as [string, string][];
    return {kind: "B", jar: new Map(arr)};
  }
  throw new HttpsError("unauthenticated", "GPS-এ আবার লগইন করুন");
}

async function saveSessionB(uid: string, jar: Jar): Promise<void> {
  await db()
    .doc(`gps_sessions/${uid}`)
    .set(
      {
        kind: "B",
        cookie: seal(JSON.stringify([...jar])),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
    );
}

/** Raw device-list response for the user's saved session (A or B). */
async function loadRawItems(uid: string): Promise<unknown> {
  const s = await loadSession(uid);
  if (s.kind === "A") return apiGet(s.apiHash, "get_devices");
  const raw = await itemsB(s.jar);
  await saveSessionB(uid, s.jar).catch(() => undefined);
  return raw;
}

/** Verified payload nestings: alerts {items:{alerts:[...]}},
 *  drivers {items:{drivers:{data:[...]}}}, events {items:{data:[...]}},
 *  reports {items:{reports:[...]}}, sharing/sensors/services {data:[...]},
 *  reportTypes {items:[...]}. Unwrap recursively until an array is found. */
function unwrapList(raw: unknown): unknown[] {
  let cur: unknown = raw;
  for (let depth = 0; depth < 5; depth++) {
    if (Array.isArray(cur)) return cur;
    if (!cur || typeof cur !== "object") return [];
    const rec = cur as Record<string, unknown>;
    const next =
      rec.items ?? rec.data ?? rec.alerts ?? rec.drivers ?? rec.reports ??
      rec.devices ?? rec.objects;
    if (next === undefined || next === cur) return [];
    cur = next;
  }
  return Array.isArray(cur) ? cur : [];
}

function scalarRows(raw: unknown, cap = 200): Record<string, unknown>[] {
  const list = unwrapList(raw);
  const out: Record<string, unknown>[] = [];
  for (const it of list.slice(0, cap)) {
    if (!it || typeof it !== "object" || Array.isArray(it)) continue;
    const row: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(it as Record<string, unknown>)) {
      if (v === null || ["string", "number", "boolean"].includes(typeof v)) {
        row[k] = v;
      }
    }
    out.push(row);
  }
  return out;
}

function requireDevice(ids: Set<string>, deviceId: unknown): string {
  const id = String(deviceId ?? "");
  if (!id || !ids.has(id)) {
    throw new HttpsError("permission-denied", "এই গাড়িটি আপনার সাবস্ক্রিপশনে নেই");
  }
  return id;
}

function isoParts(iso: string): {date: string; time: string} {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) {
    throw new HttpsError("invalid-argument", "সঠিক তারিখ/সময় দিন");
  }
  return {date: d.toISOString().slice(0, 10), time: d.toISOString().slice(11, 19)};
}

export const gpsLogin = onCall(opts, async (req) => {
  const {uid, db: store} = await access(req);
  const email = String(req.data?.email ?? "").trim();
  const password = String(req.data?.password ?? "");
  const assigned = (await store.doc(`gps_credentials/${uid}`).get()).get("username");
  const lockRef = store.doc(`secrets/${uid}`);

  // Attempts are counted first so parallel requests cannot bypass the lock.
  await store.runTransaction(async (t) => {
    const s = await t.get(lockRef);
    const until = s.get("gpsLockUntil") as Timestamp | undefined;
    if (until && until.toMillis() > Date.now()) {
      throw new HttpsError("resource-exhausted", "১০ মিনিট পরে চেষ্টা করুন");
    }
    const n = (s.get("gpsAttempts") ?? 0) + 1;
    t.set(
      lockRef,
      {
        gpsAttempts: n >= 5 ? 0 : n,
        gpsLockUntil:
          n >= 5 ? Timestamp.fromMillis(Date.now() + 600_000) : null,
      },
      {merge: true},
    );
  });

  if (!assigned || email !== assigned) {
    throw new HttpsError("permission-denied", "Username বা Password ভুল");
  }

  let session: Session;
  try {
    session = await tryLogin(email, password);
  } catch (e) {
    if (e instanceof HttpsError && e.code === "failed-precondition") throw e;
    throw new HttpsError("failed-precondition", "Username বা Password ভুল");
  }

  await lockRef.set({gpsAttempts: 0, gpsLockUntil: null}, {merge: true});
  if (session.kind === "A") {
    await store.doc(`gps_sessions/${uid}`).set({
      kind: "A",
      apiHash: seal(session.apiHash),
      cookie: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  } else {
    await store.doc(`gps_sessions/${uid}`).set({
      kind: "B",
      cookie: seal(JSON.stringify([...session.jar])),
      apiHash: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  }
  return {ok: true};
});

export const gpsObjects = onCall(opts, async (req) => {
  const {uid, ids} = await access(req);
  const raw = await loadRawItems(uid);
  return {devices: normalizeItems(raw).filter((d) => ids.has(d.id))};
});

/**
 * Whitelisted GPS proxy actions. The client can never request arbitrary URLs;
 * every action re-checks subscription + device ownership server-side.
 * Method-A-only actions return failed-precondition on web-session (B) login
 * until Step 0 verification confirms the B paths.
 */
export const gpsProxy = onCall(opts, async (req) => {
  const {uid, ids} = await access(req);
  const action = String(req.data?.action ?? "");
  const p = (req.data?.params ?? {}) as Record<string, unknown>;

  const needA = (s: Session): string => {
    if (s.kind !== "A") {
      throw new HttpsError(
        "failed-precondition",
        "এই সেবাটি এখনো সংযুক্ত হয়নি (Step 0 যাচাই বাকি)",
      );
    }
    return s.apiHash;
  };

  switch (action) {
    case "deviceInfo": {
      const deviceId = requireDevice(ids, p.deviceId);
      const raw = await loadRawItems(uid);
      const all = normalizeItems(raw).filter((d) => ids.has(d.id));
      return {device: all.find((d) => d.id === deviceId) ?? null};
    }

    case "dashboard": {
      const deviceId = requireDevice(ids, p.deviceId);
      const raw = await loadRawItems(uid);
      const norm = normalizeItems(raw).find((d) => d.id === deviceId) ?? null;
      const rawDev = findRawById(raw, deviceId);
      const summary: Record<string, unknown> = {};
      if (rawDev) {
        const pick = (out: string, keys: string[]) => {
          for (const k of keys) {
            const v = rawDev[k];
            if (typeof v === "number" || typeof v === "string") {
              summary[out] = v;
              return;
            }
          }
        };
        pick("totalDistance", ["total_distance", "totalDistance", "distance", "odometer"]);
        pick("engineHours", ["engine_hours", "engineHours", "motor_hours"]);
        pick("fuel", ["fuel", "fuel_level", "fuelLevel"]);
        pick("ignition", ["engine_status", "ignition", "engine_on", "acc", "engine"]);
        pick("mileage", ["mileage", "avg_mileage", "fuel_consumption"]);
        pick("idleTime", ["idle_time", "idleTime", "idle_duration"]);
        pick("maxSpeed", ["max_speed", "maxSpeed"]);
      }
      return {deviceId, device: norm, summary};
    }

    case "history": {
      const deviceId = requireDevice(ids, p.deviceId);
      const hash = needA(await loadSession(uid));
      const from = isoParts(String(p.from ?? ""));
      const to = isoParts(String(p.to ?? ""));
      const raw = await apiGet(hash, "get_history", {
        device_id: deviceId,
        from_date: from.date,
        to_date: to.date,
        from_time: from.time,
        to_time: to.time,
      });
      const rows = scalarRows(raw, 5000);
      const points = rows
        .map((r) => {
          const lat = Number(r.lat ?? r.latitude);
          const lng = Number(r.lng ?? r.lon ?? r.longitude);
          if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
          return {
            lat,
            lng,
            t: String(
              r.time ?? r.timestamp ?? r.date_time ?? r.locate_on ?? "",
            ),
            speed:
              typeof r.speed === "number"
                ? r.speed
                : typeof r.speed === "string"
                  ? Number(r.speed)
                  : null,
          };
        })
        .filter((x) => x !== null);
      return {points};
    }

    case "events": {
      const hash = needA(await loadSession(uid));
      const from = isoParts(String(p.from ?? "")).date;
      const to = isoParts(String(p.to ?? "")).date;
      const params: Record<string, string> = {date_from: from, date_to: to};
      if (p.deviceId) params.device_id = requireDevice(ids, p.deviceId);
      return {events: scalarRows(await apiGet(hash, "get_events", params))};
    }

    case "alerts": {
      const hash = needA(await loadSession(uid));
      return {alerts: scalarRows(await apiGet(hash, "get_alerts"))};
    }

    case "sensors": {
      const deviceId = requireDevice(ids, p.deviceId);
      const hash = needA(await loadSession(uid));
      return {sensors: scalarRows(await apiGet(hash, "get_sensors", {device_id: deviceId}))};
    }

    case "services": {
      const deviceId = requireDevice(ids, p.deviceId);
      const hash = needA(await loadSession(uid));
      return {services: scalarRows(await apiGet(hash, "get_services", {device_id: deviceId}))};
    }

    case "drivers": {
      const hash = needA(await loadSession(uid));
      return {drivers: scalarRows(await apiGet(hash, "get_user_drivers"))};
    }

    case "groups": {
      // Verified: devices_groups returns only pagination (total=0 for this
      // account); real groups come from get_devices ([{id,title,items}]).
      const raw = await loadRawItems(uid);
      return {groups: extractGroups(raw)};
    }

    case "reportTypes": {
      const hash = needA(await loadSession(uid));
      return {types: scalarRows(await apiGet(hash, "get_reports_types"))};
    }

    case "reports": {
      const hash = needA(await loadSession(uid));
      const params: Record<string, string> = {};
      if (p.type) params.type = String(p.type);
      if (p.from) params.date_from = isoParts(String(p.from)).date;
      if (p.to) params.date_to = isoParts(String(p.to)).date;
      return {reports: scalarRows(await apiGet(hash, "get_reports", params))};
    }

    case "generateReport": {
      const hash = needA(await loadSession(uid));
      const body = new URLSearchParams();
      if (p.type) body.set("type", String(p.type));
      if (p.from) body.set("date_from", isoParts(String(p.from)).date);
      if (p.to) body.set("date_to", isoParts(String(p.to)).date);
      if (p.deviceId) body.set("device_id", requireDevice(ids, p.deviceId));
      const res = await apiPost(hash, "generate_report", body);
      return {result: scalarRows(res).slice(0, 5)};
    }

    case "sharingList": {
      const hash = needA(await loadSession(uid));
      return {sharing: scalarRows(await apiGet(hash, "sharing"))};
    }

    case "createShare": {
      const deviceId = requireDevice(ids, p.deviceId);
      const hash = needA(await loadSession(uid));
      const hours = Math.min(24 * 30, Math.max(1, Math.floor(Number(p.hours ?? 24)) || 24));
      const body = new URLSearchParams({device_id: deviceId, hours: String(hours)});
      const res = await apiPost(hash, "sharing", body);
      const rows = scalarRows(res);
      return {result: rows[0] ?? null};
    }

    case "address": {
      const lat = Number(p.lat);
      const lng = Number(p.lng);
      if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
        throw new HttpsError("invalid-argument", "সঠিক coordinate দরকার");
      }
      const res = await fetch(
        `https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${lat}&lon=${lng}&accept-language=bn`,
        {
          headers: {"User-Agent": "NogorCar-App/1.0"},
          signal: AbortSignal.timeout(TIMEOUT_MS),
        },
      );
      if (!res.ok) throw new HttpsError("unavailable", "ঠিকানা পাওয়া যায়নি");
      const json = (await res.json()) as {display_name?: string};
      return {address: json.display_name ?? ""};
    }

    case "point": {
      const q = String(p.q ?? "").trim();
      if (!q) throw new HttpsError("invalid-argument", "ঠিকানা লিখুন");
      const res = await fetch(
        `https://nominatim.openstreetmap.org/search?format=jsonv2&limit=1&q=${encodeURIComponent(q)}`,
        {
          headers: {"User-Agent": "NogorCar-App/1.0"},
          signal: AbortSignal.timeout(TIMEOUT_MS),
        },
      );
      if (!res.ok) throw new HttpsError("unavailable", "স্থান খুঁজে পাওয়া যায়নি");
      const json = (await res.json()) as {lat?: string; lon?: string; display_name?: string}[];
      const first = Array.isArray(json) ? json[0] : undefined;
      if (!first) return {lat: null, lng: null, label: ""};
      return {
        lat: Number(first.lat),
        lng: Number(first.lon),
        label: first.display_name ?? "",
      };
    }

    case "sendCommand": {
      const deviceId = requireDevice(ids, p.deviceId);
      const command = String(p.command ?? "");
      if (command !== "engine_on" && command !== "engine_off") {
        throw new HttpsError("invalid-argument", "অনুমোদিত command নয়");
      }
      // Safety: never command a moving or stale vehicle.
      const raw = await loadRawItems(uid);
      const dev = normalizeItems(raw).find((d) => d.id === deviceId);
      if (dev && dev.speed !== null && dev.speed > 0) {
        throw new HttpsError(
          "failed-precondition",
          "গাড়ি চলছে — ইঞ্জিন command পাঠানো যাবে না",
        );
      }
      if (dev?.lastUpdate) {
        const t = Date.parse(dev.lastUpdate);
        if (!Number.isNaN(t) && Date.now() - t > 10 * 60 * 1000) {
          throw new HttpsError("failed-precondition", "গাড়ির তথ্য পুরনো — command পাঠানো হয়নি");
        }
      }
      const hash = needA(await loadSession(uid));
      const body = new URLSearchParams({device_id: deviceId, command});
      const res = await apiPost(hash, "send_gprs_command", body);
      const rec =
        res && typeof res === "object" ? (res as Record<string, unknown>) : {};
      const confirmed = rec.success === true || rec.status === "success";
      await db()
        .collection("command_logs")
        .add({
          uid,
          deviceId,
          command,
          result: "sent",
          confirmed,
          at: FieldValue.serverTimestamp(),
        });
      return {sent: true, confirmed};
    }

    default:
      throw new HttpsError("invalid-argument", "অজানা GPS action");
  }
});
