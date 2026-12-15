// GPS proxy — Supabase Edge port of functions/src/gps.ts.
// Step 0 verified against the live account (2026-12-14): Method A works —
// POST /api/login {email,password} -> user_api_hash; data endpoints live
// under /api/<name>?user_api_hash=... Method B (web session) is kept only
// as a fallback and is NOT verified. send_gprs_command / generate_report /
// create-share have never been exercised (see docs/gps_api.md).

import {admin, ApiError, Ctx, env, requireAuth} from "./util.ts";
import {extractGroups, findRawById, normalizeItems, NormDevice} from "./normalize.ts";
import {LOCK_MINUTES, MAX_WRONG_ATTEMPTS} from "./util.ts";

const BASE = "https://gps.autofastgps.com";
const TIMEOUT_MS = 15000;
type Jar = Map<string, string>;
type Data = Record<string, unknown>;

// ---------------------------------------------------------------------------
// AES-256-GCM seal/open (WebCrypto port; layout iv || tag || ciphertext).
// ---------------------------------------------------------------------------

function b64ToBytes(b64: string): Uint8Array {
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

function bytesToB64(bytes: Uint8Array): string {
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}

async function gpsKey(): Promise<CryptoKey> {
  const raw = env("GPS_SESSION_KEY");
  if (!raw) throw new ApiError("failed-precondition", "GPS_SESSION_KEY সেট করা হয়নি");
  return crypto.subtle.importKey("raw", b64ToBytes(raw).buffer as ArrayBuffer, "AES-GCM", false, [
    "encrypt",
    "decrypt",
  ]);
}

async function seal(text: string): Promise<string> {
  const key = await gpsKey();
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = new Uint8Array(
    await crypto.subtle.encrypt({name: "AES-GCM", iv}, key, new TextEncoder().encode(text)),
  );
  // WebCrypto appends the 16-byte tag at the end; split it out to match
  // the Node layout iv || tag || ciphertext.
  const tag = ct.subarray(ct.length - 16);
  const body = ct.subarray(0, ct.length - 16);
  const all = new Uint8Array(12 + 16 + body.length);
  all.set(iv, 0);
  all.set(tag, 12);
  all.set(body, 28);
  return bytesToB64(all);
}

async function open(sealed: string): Promise<string> {
  const key = await gpsKey();
  const b = b64ToBytes(sealed);
  const iv = b.subarray(0, 12);
  const tag = b.subarray(12, 28);
  const body = b.subarray(28);
  const ct = new Uint8Array(body.length + 16);
  ct.set(body, 0);
  ct.set(tag, body.length);
  const pt = await crypto.subtle.decrypt({name: "AES-GCM", iv}, key, ct);
  return new TextDecoder().decode(pt);
}

// ---------------------------------------------------------------------------
// Provider calls
// ---------------------------------------------------------------------------

async function call(jar: Jar, url: string, init: RequestInit = {}): Promise<Response> {
  const headers = new Headers(init.headers);
  headers.set("Cookie", [...jar].map(([k, v]) => `${k}=${v}`).join("; "));
  const res = await fetch(new URL(url, BASE), {
    ...init,
    headers,
    redirect: "manual",
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  const anyHeaders = res.headers as Headers & {getSetCookie?: () => string[]};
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
    throw new ApiError("unauthenticated", "GPS-এ আবার লগইন করুন");
  }
  return res.json();
}

async function webLogin(email: string, password: string): Promise<Jar> {
  const jar: Jar = new Map();
  const html = await (await call(jar, "/authentication/create")).text();
  if (/captcha/i.test(html)) {
    throw new ApiError("failed-precondition", "GPS লগইন পেজে CAPTCHA আছে — Admin-এর সাথে যোগাযোগ করুন");
  }
  const token = html.match(/name="_token"[^>]*value="([^"]+)"/)?.[1];
  const action = html.match(/<form[^>]*action="([^"]+)"/)?.[1];
  if (!token || !action || new URL(action, BASE).origin !== BASE) {
    throw new ApiError("unavailable", "GPS লগইন পেজ বদলে গেছে");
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
  const rec = obj as Record<string, unknown>;
  if (typeof rec.user_api_hash === "string" && rec.user_api_hash.length > 0) {
    return rec.user_api_hash;
  }
  for (const v of Object.values(rec)) {
    if (typeof v === "object" && v !== null) {
      const hit = findApiHash(v);
      if (hit) return hit;
    }
  }
  return null;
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
    throw new ApiError("unavailable", `GPS সেবা উত্তর দিচ্ছে না (${path})`);
  }
  return res.json().catch(() => {
    throw new ApiError("unavailable", `GPS সেবা থেকে সঠিক তথ্য পাওয়া যায়নি (${path})`);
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
    throw new ApiError("unavailable", `GPS সেবা উত্তর দিচ্ছে না (${path})`);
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

// ---------------------------------------------------------------------------
// Access + session storage
// ---------------------------------------------------------------------------

/** Verify subscription validity; return active device ids. */
async function access(ctx: Ctx) {
  const uid = await requireAuth(ctx);
  const store = admin();
  const {data: user} = await store.from("profiles").select("blocked").eq("id", uid).maybeSingle();
  if (!user || (user as {blocked?: boolean}).blocked) {
    throw new ApiError("permission-denied", "Admin-এর সাথে যোগাযোগ করুন");
  }
  const {data: apps} = await store
    .from("applications")
    .select("device_id")
    .eq("uid", uid)
    .eq("type", "gps")
    .eq("status", "active")
    .gt("expires_at", new Date().toISOString());
  if (!apps || apps.length === 0) {
    throw new ApiError("permission-denied", "GPS-এর মেয়াদ শেষ");
  }
  return {
    uid,
    ids: new Set((apps as {device_id: string | null}[]).map((a) => String(a.device_id ?? ""))),
  };
}

async function loadSession(uid: string): Promise<Session> {
  const {data: snap} = await admin().from("gps_sessions").select("*").eq("uid", uid).maybeSingle();
  if (!snap) throw new ApiError("unauthenticated", "GPS-এ আবার লগইন করুন");
  const row = snap as Record<string, unknown>;
  if (row.kind === "A" && typeof row.api_hash_sealed === "string") {
    return {kind: "A", apiHash: await open(row.api_hash_sealed)};
  }
  if (row.kind === "B" && typeof row.cookie_sealed === "string") {
    const arr = JSON.parse(await open(row.cookie_sealed)) as [string, string][];
    return {kind: "B", jar: new Map(arr)};
  }
  throw new ApiError("unauthenticated", "GPS-এ আবার লগইন করুন");
}

async function saveSessionB(uid: string, jar: Jar): Promise<void> {
  await admin().from("gps_sessions").upsert({
    uid,
    kind: "B",
    api_hash_sealed: null,
    cookie_sealed: await seal(JSON.stringify([...jar])),
    updated_at: new Date().toISOString(),
  });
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
    throw new ApiError("permission-denied", "এই গাড়িটি আপনার সাবস্ক্রিপশনে নেই");
  }
  return id;
}

function isoParts(iso: string): {date: string; time: string} {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) {
    throw new ApiError("invalid-argument", "সঠিক তারিখ/সময় দিন");
  }
  return {date: d.toISOString().slice(0, 10), time: d.toISOString().slice(11, 19)};
}

// ---------------------------------------------------------------------------
// Actions
// ---------------------------------------------------------------------------

export async function gpsLogin(ctx: Ctx, d: Data) {
  const {uid} = await access(ctx);
  const email = String(d.email ?? "").trim();
  const password = String(d.password ?? "");
  const store = admin();
  const {data: credRow} = await store.from("gps_credentials").select("username").eq("uid", uid).maybeSingle();
  const assigned = (credRow as {username?: string} | null)?.username;

  // Attempts are counted first so parallel requests cannot bypass the lock.
  const {data: guardRow} = await store.from("gps_guards").select("*").eq("uid", uid).maybeSingle();
  const guard = (guardRow as {attempts?: number; lock_until?: string | null} | null) ?? {};
  if (guard.lock_until && new Date(guard.lock_until).getTime() > Date.now()) {
    throw new ApiError("resource-exhausted", "১০ মিনিট পরে চেষ্টা করুন");
  }
  const n = (guard.attempts ?? 0) + 1;
  await store.from("gps_guards").upsert({
    uid,
    attempts: n >= MAX_WRONG_ATTEMPTS ? 0 : n,
    lock_until: n >= MAX_WRONG_ATTEMPTS
      ? new Date(Date.now() + LOCK_MINUTES * 60_000).toISOString()
      : null,
  });

  if (!assigned || email !== assigned) {
    throw new ApiError("permission-denied", "Username বা Password ভুল");
  }

  let session: Session;
  try {
    session = await tryLogin(email, password);
  } catch (e) {
    if (e instanceof ApiError && e.code === "failed-precondition") throw e;
    throw new ApiError("failed-precondition", "Username বা Password ভুল");
  }

  await store.from("gps_guards").upsert({uid, attempts: 0, lock_until: null});
  if (session.kind === "A") {
    await store.from("gps_sessions").upsert({
      uid,
      kind: "A",
      api_hash_sealed: await seal(session.apiHash),
      cookie_sealed: null,
      updated_at: new Date().toISOString(),
    });
  } else {
    await store.from("gps_sessions").upsert({
      uid,
      kind: "B",
      cookie_sealed: await seal(JSON.stringify([...session.jar])),
      api_hash_sealed: null,
      updated_at: new Date().toISOString(),
    });
  }
  return {ok: true};
}

export async function gpsObjects(ctx: Ctx) {
  const {uid, ids} = await access(ctx);
  const raw = await loadRawItems(uid);
  return {devices: normalizeItems(raw).filter((d) => ids.has(d.id))};
}

/**
 * Whitelisted GPS proxy actions. The client can never request arbitrary URLs;
 * every action re-checks subscription + device ownership server-side.
 * Method-A-only actions return failed-precondition on web-session (B) login.
 */
export async function gpsProxy(ctx: Ctx, d: Data) {
  const {uid, ids} = await access(ctx);
  const action = String(d.action ?? "");
  const p = (d.params ?? {}) as Record<string, unknown>;

  const needA = (s: Session): string => {
    if (s.kind !== "A") {
      throw new ApiError(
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
        throw new ApiError("invalid-argument", "সঠিক coordinate দরকার");
      }
      const res = await fetch(
        `https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${lat}&lon=${lng}&accept-language=bn`,
        {
          headers: {"User-Agent": "NogorCar-App/1.0"},
          signal: AbortSignal.timeout(TIMEOUT_MS),
        },
      );
      if (!res.ok) throw new ApiError("unavailable", "ঠিকানা পাওয়া যায়নি");
      const json = (await res.json()) as {display_name?: string};
      return {address: json.display_name ?? ""};
    }

    case "point": {
      const q = String(p.q ?? "").trim();
      if (!q) throw new ApiError("invalid-argument", "ঠিকানা লিখুন");
      const res = await fetch(
        `https://nominatim.openstreetmap.org/search?format=jsonv2&limit=1&q=${encodeURIComponent(q)}`,
        {
          headers: {"User-Agent": "NogorCar-App/1.0"},
          signal: AbortSignal.timeout(TIMEOUT_MS),
        },
      );
      if (!res.ok) throw new ApiError("unavailable", "স্থান খুঁজে পাওয়া যায়নি");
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
        throw new ApiError("invalid-argument", "অনুমোদিত command নয়");
      }
      // Safety: never command a moving or stale vehicle.
      const raw = await loadRawItems(uid);
      const dev = normalizeItems(raw).find((d) => d.id === deviceId);
      if (dev && dev.speed !== null && dev.speed > 0) {
        throw new ApiError(
          "failed-precondition",
          "গাড়ি চলছে — ইঞ্জিন command পাঠানো যাবে না",
        );
      }
      if (dev?.lastUpdate) {
        const t = Date.parse(dev.lastUpdate);
        if (!Number.isNaN(t) && Date.now() - t > 10 * 60 * 1000) {
          throw new ApiError("failed-precondition", "গাড়ির তথ্য পুরনো — command পাঠানো হয়নি");
        }
      }
      const hash = needA(await loadSession(uid));
      const body = new URLSearchParams({device_id: deviceId, command});
      const res = await apiPost(hash, "send_gprs_command", body);
      const rec =
        res && typeof res === "object" ? (res as Record<string, unknown>) : {};
      const confirmed = rec.success === true || rec.status === "success";
      await admin().from("command_logs").insert({
        uid,
        device_id: deviceId,
        command,
        result: "sent",
        confirmed,
      });
      return {sent: true, confirmed};
    }

    default:
      throw new ApiError("invalid-argument", "অজানা GPS action");
  }
}
