// Step 0 — GPS API verification script (NogorCar)
// Usage (PowerShell):
//   $env:GPS_USER="..."; $env:GPS_PASS="..."; node scripts/gps_verify.mjs
// It NEVER sends a GPS command and never writes/deletes anything on the GPS server.
// Output: docs/gps_api.md with HTTP status + field names/types only (no values of
// password/hash/IMEI/phone/coordinates are written).
import {writeFileSync, mkdirSync} from "node:fs";
import {dirname, join} from "node:path";
import {fileURLToPath} from "node:url";

const BASE = "https://gps.autofastgps.com";
const user = process.env.GPS_USER;
const pass = process.env.GPS_PASS;

if (!user || !pass) {
  console.error("GPS_USER / GPS_PASS environment variable দরকার।");
  console.error('PowerShell: $env:GPS_USER="..."; $env:GPS_PASS="..."; node scripts/gps_verify.mjs');
  process.exit(1);
}

const SENSITIVE = /imei|hash|password|passwd|phone|mobile|lat|lng|lon|token|cookie|address/i;

function describe(value, depth = 0) {
  if (value === null) return "null";
  if (Array.isArray(value)) {
    if (value.length === 0) return "[]";
    return depth >= 3 ? "[...]" : `[${describe(value[0], depth + 1)}]`;
  }
  if (typeof value === "object") {
    if (depth >= 3) return "{...}";
    const parts = Object.entries(value).map(([k, v]) =>
      SENSITIVE.test(k) ? `${k}: <hidden>` : `${k}: ${describe(v, depth + 1)}`);
    return `{${parts.join(", ")}}`;
  }
  if (typeof value === "string") return `string(len=${value.length})`;
  return typeof value;
}

function findHash(obj) {
  if (!obj || typeof obj !== "object") return null;
  for (const [k, v] of Object.entries(obj)) {
    if (k === "user_api_hash" && typeof v === "string" && v.length > 0) return v;
    if (typeof v === "object") {
      const hit = findHash(v);
      if (hit) return hit;
    }
  }
  return null;
}

function flattenDevices(data) {
  const list = Array.isArray(data) ? data : data?.items ?? data?.data ?? [];
  if (!Array.isArray(list)) return [];
  const out = [];
  for (const it of list) {
    if (it && Array.isArray(it.items) && "title" in it) out.push(...it.items);
    else out.push(it);
  }
  return out;
}

function firstDeviceId(data) {
  const devices = flattenDevices(data);
  if (devices.length > 0) {
    const id = devices[0]?.id ?? devices[0]?.device_id;
    return id == null ? null : String(id);
  }
  return null;
}

const results = []; // {endpoint, method, status, note, schema}
const deviceListRaw = {current: null};

async function testGet(label, path, params = {}) {
  const qs = new URLSearchParams({lang: "en", ...params});
  const url = `${BASE}/api/${path}?${qs}`;
  try {
    const res = await fetch(url, {signal: AbortSignal.timeout(20000)});
    const text = await res.text();
    let json = null;
    try { json = JSON.parse(text); } catch { /* not json */ }
    results.push({
      endpoint: path, status: res.status,
      note: res.ok ? "OK" : `body: ${text.slice(0, 120).replace(/\s+/g, " ")}`,
      schema: json === null ? text.slice(0, 200) : describe(json),
    });
    if (path === "get_devices" && json !== null) deviceListRaw.current = json;
    return json;
  } catch (e) {
    results.push({endpoint: path, status: "ERR", note: String(e).slice(0, 160), schema: ""});
    return null;
  }
}

// ---------- Method A: API login ----------
let method = null;
let apiHash = null;
try {
  const res = await fetch(`${BASE}/api/login`, {
    method: "POST",
    headers: {"Content-Type": "application/json", "Accept": "application/json"},
    body: JSON.stringify({email: user, password: pass}),
    signal: AbortSignal.timeout(20000),
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* ignore */ }
  apiHash = json ? findHash(json) : null;
  results.push({
    endpoint: "POST /api/login", status: res.status,
    note: apiHash ? "user_api_hash পাওয়া গেছে" : `hash মেলেনি; body: ${text.slice(0, 120).replace(/\s+/g, " ")}`,
    schema: json ? describe(json) : text.slice(0, 200),
  });
} catch (e) {
  results.push({endpoint: "POST /api/login", status: "ERR", note: String(e).slice(0, 160), schema: ""});
}

if (apiHash) {
  method = "A (API user_api_hash)";
  const withHash = async (label, path, params = {}) =>
    testGet(label, path, {user_api_hash: apiHash, ...params});

  await withHash("devices", "get_devices");
  await withHash("groups", "devices_groups");
  await withHash("alerts", "get_alerts");
  await withHash("report types", "get_reports_types");
  await withHash("reports", "get_reports");
  await withHash("sharing", "sharing");
  await withHash("drivers", "get_user_drivers");

  const did = firstDeviceId(deviceListRaw.current);
  const now = new Date();
  const weekAgo = new Date(now.getTime() - 7 * 24 * 3600 * 1000);
  const fmtD = (d) => d.toISOString().slice(0, 10);
  if (did) {
    await withHash("sensors", "get_sensors", {device_id: did});
    await withHash("services", "get_services", {device_id: did});
    await withHash("events", "get_events", {device_id: did, date_from: fmtD(weekAgo), date_to: fmtD(now)});
    await withHash("history", "get_history", {
      device_id: did, from_date: fmtD(weekAgo), to_date: fmtD(now),
      from_time: "00:00:00", to_time: "23:59:59",
    });
  } else {
    results.push({endpoint: "get_sensors / get_services / get_events / get_history", status: "-", note: "device_id পাওয়া যায়নি, তাই device-ভিত্তিক endpoint বাদ", schema: ""});
  }
  results.push({endpoint: "send_command_data / send_gprs_command", status: "-", note: "পরীক্ষায় command পাঠানো হয়নি (নিরাপত্তা নিয়ম)", schema: ""});
  results.push({endpoint: "POST generate_report", status: "-", note: "পরীক্ষায় report তৈরি করা হয়নি (কোনো পরিবর্তন নয়)", schema: ""});
  results.push({endpoint: "geocoder (address)", status: "-", note: "আলাদা geocoder endpoint যাচাই বাকি; প্রয়োজনে server-side Nominatim ব্যবহার করা হবে", schema: ""});
} else {
  // ---------- Method B: web session login ----------
  const jar = new Map();
  const callB = async (url, init = {}) => {
    const headers = new Headers(init.headers);
    if (jar.size) headers.set("Cookie", [...jar].map(([k, v]) => `${k}=${v}`).join("; "));
    const res = await fetch(new URL(url, BASE), {...init, headers, redirect: "manual", signal: AbortSignal.timeout(20000)});
    for (const c of res.headers.getSetCookie?.() ?? []) {
      const pair = c.split(";")[0];
      const i = pair.indexOf("=");
      if (i > 0) jar.set(pair.slice(0, i), pair.slice(i + 1));
    }
    return res;
  };
  try {
    const loginPage = await (await callB("/authentication/create")).text();
    if (/captcha/i.test(loginPage)) {
      results.push({endpoint: "B: web login", status: "-", note: "CAPTCHA আছে — পাশ কাটানো হয়নি, থামানো হলো। মালিকের সিদ্ধান্ত দরকার।", schema: ""});
    } else {
      const token = loginPage.match(/name="_token"[^>]*value="([^"]+)"/)?.[1];
      const action = loginPage.match(/<form[^>]*action="([^"]+)"/)?.[1];
      if (!token || !action || new URL(action, BASE).origin !== BASE) {
        results.push({endpoint: "B: web login", status: "-", note: "login page থেকে _token/action মেলেনি — page বদলে গেছে", schema: ""});
      } else {
        await callB(action, {method: "POST", body: new URLSearchParams({_token: token, email: user, password: pass})});
        const res = await callB("/objects/items_json", {headers: {"X-Requested-With": "XMLHttpRequest"}});
        const type = res.headers.get("content-type") ?? "";
        const text = await res.text();
        let json = null;
        try { json = JSON.parse(text); } catch { /* ignore */ }
        if (res.status === 200 && type.includes("json") && json !== null) {
          method = "B (web session cookie)";
          deviceListRaw.current = json;
          results.push({endpoint: "GET /objects/items_json", status: res.status, note: "OK — device তালিকা পাওয়া গেছে", schema: describe(json)});
          results.push({endpoint: "history / events / reports (B path)", status: "-", note: "/objects page-এর network request দেখে path confirm করতে হবে", schema: ""});
          results.push({endpoint: "send_* command", status: "-", note: "পরীক্ষায় command পাঠানো হয়নি (নিরাপত্তা নিয়ম)", schema: ""});
        } else {
          results.push({endpoint: "B: /objects/items_json", status: res.status, note: `B login ব্যর্থ; content-type=${type}`, schema: text.slice(0, 150)});
        }
      }
    }
  } catch (e) {
    results.push({endpoint: "B: web login", status: "ERR", note: String(e).slice(0, 160), schema: ""});
  }
}

// ---------- status field candidates ----------
let statusNotes = [];
{
  const raw = deviceListRaw.current;
  const list = flattenDevices(raw);
  if (Array.isArray(list) && list.length > 0 && list[0] && typeof list[0] === "object") {
    const keys = Object.keys(list[0]);
    const statusKeys = keys.filter((k) => /status|state|moving|online/i.test(k));
    statusNotes = statusKeys.map((k) => {
      const vals = [...new Set(list.slice(0, 50).map((d) => String(d[k] ?? "").slice(0, 24)))];
      return `- \`${k}\`: distinct values (first 50 devices) = ${vals.join(", ") || "(খালি)"}`;
    });
    if (statusNotes.length === 0) statusNotes = ["- status-জাতীয় field পাওয়া যায়নি; speed + সময় দিয়ে derive করতে হবে (step 0-এর আসল response দিয়ে normalize.ts ঠিক হবে)।"];
  } else {
    statusNotes = ["- device তালিকা পাওয়া যায়নি — status যাচাই বাকি।"];
  }
}

const md = [
  "# GPS API Verification (Step 0)",
  "",
  `- তারিখ: ${new Date().toISOString()}`,
  `- সফল পদ্ধতি: ${method ?? "এখনো কোনোটিই নয় — উপরের ফলাফল দেখুন"}`,
  "- কোনো command পাঠানো হয়নি, কিছু বদলানো/মোছা হয়নি।",
  "- Password, hash, IMEI, ফোন, lat/lng value এখানে লেখা হয়নি (শুধু field নাম ও ধরন)।",
  "",
  "## Endpoint ফলাফল",
  "| Endpoint | HTTP status | Note |",
  "|---|---|---|",
  ...results.map((r) => `| ${r.endpoint} | ${r.status} | ${String(r.note).replace(/\|/g, "\\|")} |`),
  "",
  "## Move / Idle / Stop / Offline / Inactive / Never connected — সম্ভাব্য ভিত্তি",
  ...statusNotes,
  "",
  "## Response shape (field নাম ও ধরন)",
  ...results.map((r) => `### ${r.endpoint}\n\`\`\`\n${r.schema || "(নেই)"}\n\`\`\``),
  "",
].join("\n");

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
mkdirSync(join(root, "docs"), {recursive: true});
writeFileSync(join(root, "docs", "gps_api.md"), md, "utf8");

console.log(`Method: ${method ?? "none"}`);
for (const r of results) console.log(`- ${r.endpoint}: ${r.status} ${r.note}`);
console.log("Wrote docs/gps_api.md");
