/**
 * Normalizes the GPS provider's raw device list into the stable shape the
 * Flutter app consumes:
 *   {id (string, = deviceId), name, lat, lng, speed, status, lastUpdate, groupId}
 * status is one of: move | idle | stop | offline | inactive | never | unknown
 *
 * Step 0 verified against the live account (2026-12-14, Method A):
 * GET /api/get_devices returns groups: [{id, title, items: [device...]}]
 * (the account's only group is Ungrouped id=0). Device fields:
 *   id, alarm, name, online ("online"/"offline"), time (string),
 *   timestamp (epoch number), lat, lng, course, speed, altitude, ...,
 *   engine_status, total_distance, ...
 * devices_groups returns only pagination (total=0), so groups are taken
 * from get_devices. Method B (/objects/items_json) was never needed —
 * Method A works — but tolerant aliases remain as a fallback.
 */

export type DeviceStatus =
  | "move"
  | "idle"
  | "stop"
  | "offline"
  | "inactive"
  | "never"
  | "unknown";

export interface NormDevice {
  id: string;
  name: string;
  lat: number | null;
  lng: number | null;
  speed: number | null;
  status: DeviceStatus;
  lastUpdate: string | null;
  groupId: string | null;
}

function asRecord(v: unknown): Record<string, unknown> | null {
  return v && typeof v === "object" && !Array.isArray(v)
    ? (v as Record<string, unknown>)
    : null;
}

function pickNum(r: Record<string, unknown>, keys: string[]): number | null {
  for (const k of keys) {
    const v = r[k];
    if (typeof v === "number" && Number.isFinite(v)) return v;
    if (typeof v === "string" && v.trim() !== "") {
      const n = Number(v);
      if (Number.isFinite(n)) return n;
    }
  }
  return null;
}

function pickStr(
  r: Record<string, unknown>,
  keys: string[],
): string | null {
  for (const k of keys) {
    const v = r[k];
    if (typeof v === "string" && v !== "") return v;
    if (typeof v === "number") return String(v);
  }
  return null;
}

function mapStatusText(raw: string): DeviceStatus | null {
  const s = raw.toLowerCase().replace(/[\s-]+/g, "_");
  if (s.includes("never")) return "never";
  if (s.includes("inactive")) return "inactive";
  if (s.includes("offline")) return "offline";
  if (s.includes("move") || s.includes("moving") || s.includes("drive") || s.includes("driving")) return "move";
  if (s.includes("stop")) return "stop";
  if (s.includes("idle")) return "idle";
  return null;
}

function epochToIso(v: unknown): string | null {
  if (typeof v !== "number" || !Number.isFinite(v) || v <= 0) return null;
  const ms = v > 1e12 ? v : v * 1000; // seconds vs milliseconds
  return new Date(ms).toISOString();
}

function normalizeOne(
  item: Record<string, unknown>,
  groupId: string | null,
): NormDevice | null {
  const idRaw = item.id ?? item.device_id ?? item.deviceId;
  if (idRaw === null || idRaw === undefined) return null;
  const id = String(idRaw);
  const lat = pickNum(item, ["lat", "latitude"]);
  const lng = pickNum(item, ["lng", "lon", "longitude", "long"]);
  const speed = pickNum(item, ["speed", "speed_kmh", "speed_kmph"]);
  const name =
    pickStr(item, ["name", "device_name", "title", "label"]) ?? id;
  // Verified: `time` is a string, `timestamp` is epoch seconds/ms.
  const lastUpdate =
    pickStr(item, ["time", "last_update", "locate_on", "lastUpdate"]) ??
    epochToIso(item.timestamp) ??
    pickStr(item, ["timestamp", "updated_at"]);
  const ownGroupId = pickStr(item, ["group_id", "groupId", "group"]);

  let status: DeviceStatus = "unknown";
  const statusText = pickStr(item, [
    "status",
    "state",
    "device_status",
    "online_status",
  ]);
  const mapped = statusText ? mapStatusText(statusText) : null;
  // Verified: `online` is "online" | "offline" (string).
  const onlineRaw = item.online;
  const isOnline =
    onlineRaw === true ||
    onlineRaw === 1 ||
    (typeof onlineRaw === "string" && onlineRaw.toLowerCase() === "online");
  const isOffline =
    onlineRaw === false ||
    onlineRaw === 0 ||
    (typeof onlineRaw === "string" && onlineRaw.toLowerCase() === "offline");

  if (mapped) {
    status = mapped;
  } else if (lat === null || lng === null) {
    status = "never";
  } else if (isOffline) {
    status = "offline";
  } else if (speed !== null && speed > 0) {
    status = "move";
  } else if (speed !== null && speed === 0) {
    const t = lastUpdate ? Date.parse(lastUpdate) : NaN;
    if (!Number.isNaN(t) && Date.now() - t > 30 * 60 * 1000) {
      status = "offline";
    } else {
      status = "idle";
    }
  } else if (isOnline) {
    status = "idle";
  }

  return {
    id,
    name,
    lat,
    lng,
    speed,
    status,
    lastUpdate,
    groupId: groupId ?? ownGroupId,
  };
}

interface FlatEntry {
  rec: Record<string, unknown>;
  groupId: string | null;
}

/** Flatten a raw device-list payload, expanding get_devices groups
 *  ({id, title, items:[device...]}) and remembering each device's group. */
function flatten(raw: unknown): FlatEntry[] {
  const out: FlatEntry[] = [];
  const pushList = (list: unknown[], groupId: string | null): void => {
    for (const it of list) {
      const rec = asRecord(it);
      if (!rec) continue;
      if (Array.isArray(rec.items) && "title" in rec) {
        const gid = rec.id != null ? String(rec.id) : groupId;
        pushList(rec.items, gid);
        continue;
      }
      out.push({rec, groupId});
    }
  };
  if (Array.isArray(raw)) {
    pushList(raw, null);
  } else {
    const rec = asRecord(raw);
    const inner =
      rec?.items ?? rec?.data ?? rec?.devices ?? rec?.objects ?? null;
    if (Array.isArray(inner)) {
      pushList(inner, null);
    } else if (rec) {
      // items_json may be an id-keyed object map.
      pushList(Object.values(rec), null);
    }
  }
  return out;
}

export interface NormGroup {
  id: string;
  title: string;
  count: number;
}

/** Groups as returned by get_devices: [{id, title, items:[...]}]. */
export function extractGroups(raw: unknown): NormGroup[] {
  const arr = Array.isArray(raw) ? raw : [];
  const out: NormGroup[] = [];
  for (const it of arr) {
    const rec = asRecord(it);
    if (!rec || !Array.isArray(rec.items) || !("title" in rec)) continue;
    out.push({
      id: rec.id != null ? String(rec.id) : "",
      title: String(rec.title ?? ""),
      count: rec.items.length,
    });
  }
  return out;
}

export function normalizeItems(raw: unknown): NormDevice[] {
  const out: NormDevice[] = [];
  for (const {rec, groupId} of flatten(raw)) {
    const d = normalizeOne(rec, groupId);
    if (d) out.push(d);
  }
  return out;
}

/** Raw single-device lookup by id from an unnormalized list response. */
export function findRawById(raw: unknown, deviceId: string): Record<string, unknown> | null {
  for (const {rec} of flatten(raw)) {
    const id = rec.id ?? rec.device_id ?? rec.deviceId;
    if (id !== null && id !== undefined && String(id) === deviceId) return rec;
  }
  return null;
}
