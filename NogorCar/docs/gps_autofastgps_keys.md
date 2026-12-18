# gps.autofastgps.com — API & Configuration Dump (second party)
**Site:** https://gps.autofastgps.com/objects  •  **App version:** 3.7.10  •  **Server:** Apache/2.4.37 (AlmaLinux), PHP/8.2.29
**Verified:** 2026-12-18 (live login + endpoint probes). Nothing hidden/summarized — full raw values and shapes below.

> Contains secrets. Keep private; do not commit/publish.

---

## 1. Login credentials & session

| Field | Value |
|---|---|
| Username (sent as `email`) | `mainuddin2026` |
| Password | `mainuddin2026` |
| Login endpoint | `POST https://gps.autofastgps.com/api/login` |
| Login body | `{"email":"mainuddin2026","password":"mainuddin2026"}` |
| **`user_api_hash`** (live, from /api/login) | `$2y$10$Iz9tPBEzcMrip51pOJ8PIO38AKxdvDuaHmDMEH5cMccdreTVh2P2u` |
| Login result status | `1` (success) |
| Web session route | `GET /authentication/create` (CSRF form) → `POST /authentication/store` (`_token`, `email`, `password`) → cookie session |
| User id (web) | `1604` |
| Device id | `3124` (name `Mainuddin`, IMEI `862041080005094`, traccar_device_id `3125`) |
| Account title / group | `Main uddin` (group id 13, user_id 1604) |

`user_api_hash` is the primary API key: every `/api/<action>` call uses
`?lang=en&user_api_hash=<value>` (value must be URL-encoded when containing `$`).

---

## 2. Map configuration & keys (`app.settings.keys`)

| Key | Value |
|---|---|
| `google_maps_key` | `AIzaSyDZnGvf6fZcVBEgt9QjFyFQuRK_gaiNA84` |
| `bing_maps_key` | `o9kmkHefhnQwHCIqSsWW~2a6IssxKGMYr3GaO3p1Jyg~AitOZ9Gu0PSYZig6Ub3aNlvCi5w814YVHhrx70dcscV4XQ-GFhoNK2XO-Mb9DglP` |
| `here_api_key` | *(empty `""`)* |
| `here_map_id` / `here_map_code` | *(null)* |
| `mapbox_access_token` | *(empty `""`)* |
| `maptiler_key` | *(empty `""`)* |
| `tomtom_key` | *(empty `""`)* |

Other map settings: `map_id=52`, `mapZoom=14`, `mapCenter={lat:19.617,lng:37.216}`,
`availableMaps=["70","53","1","51","4","54","55","52","71","2"]`, `openmaptiles_url=https://router.project-osrm.org/route/v1`.
`googleQueryParam={key: AIzaSyDZnGvf6fZcVBEgt9QjFyFQuRK_gaiNA84, language:"en"}`.

---

## 3. Pusher / realtime configuration

| Field | Value |
|---|---|
| `app.channels.userChannel` | `6b2a66077b45fb1b1624e7bdd0b88ce4` |
| Pusher app key / cluster | **NOT present** in page or JS (`core.js`, `app.js` contain no `pusher`, `cluster`, `wss://`, `socket.io` server usage — only a bundled socket.io-client lib) |
| FCM / APNs config | **NOT present** in page or JS |
| Webhook (push) | **NOT present** (only a widget name `template_webhook`) |

**Live-update mechanism = AJAX polling** (no websocket/pusher):
- `checkFrequency = 5` (s) — dashboard/device status via `/objects/items_json`
- `checkChatFrequency = 5` (s) — chat messages
- `checkChatUnreadFrequency = 60` (s) — `/chat/unread/count`
- `offlineTimeout = 86400` (s = 24h)

---

## 4. User & map metadata

| Field | Value |
|---|---|
| `app.user_id` | `1604` |
| `app.settings.map_id` | `52` |
| `app.version` | `3.7.10` |
| `app.debug` | `false` |
| `app.firstLogin` | `false` |
| `app.object_listview` | `1` |
| `app.lang` | `{key:"uk", iso:"en", iso3:"eng", title:"English(UK)", dir:"ltr", locale:"en_GB"}` |

---

## 5. All API endpoints (`/api/<action>?lang=en&user_api_hash=...`)

Verified live (200 OK) unless noted. Query/body params per endpoint.

### POST /api/login
- Body: `{"email":"<username>","password":"<password>"}`
- Resp: `{status:1, user_api_hash:"...", permissions:{...}}` (permissions per module view/edit/remove).

### GET /api/get_devices
- Query: `lang=en`, `user_api_hash`
- Resp: array of groups: `[{id, title, items:[device...]}]` (id 13, title `Main uddin`, one device 3124).
- Device fields include: id, alarm, name, online, time, timestamp, lat, lng, course, speed, altitude, icon_type, icon_color, power, address, protocol, driver, sensors, services, tail, distance_unit_hour, unit_of_distance, unit_of_altitude, unit_of_capacity, stop_duration, engine_status, detect_engine, engine_hours, total_distance, imei, etc.

### GET /api/devices_groups
- Query: `lang=en`, `user_api_hash`
- Resp: `{ "<groupId>": {id, user_id, title, open}, ... , pagination:{total, per_page, current_page, last_page, next_page_url, prev_page_url} }`
- Live: 1 group (id 13 `Main uddin`), total 1.

### GET /api/get_alerts
- Query: `lang=en`, `user_api_hash`
- Resp: `{status:1, items:{alerts: ...}}` (live empty).

### GET /api/get_reports_types
- Query: `lang=en`, `user_api_hash`
- Resp: `{status:1, items:[ {type, name, formats:[html,json,xls,xlsx,pdf,pdf_land], fields:[devices,metas,speed_limit,stops], validation:{...}, parameters:[...]}, ... ]}`
- Live: **71 report types** (e.g. type 1 `General information`, 81 `General information (Shift time)`, 2 `General information (merged)`, ... up to 100).
- `validation` requires: `type` (in list of ids), `date_from` (required|date), `date_to` (required|date|after_or_equal:date_from), optional `metas` (array), `send_to_email` (required_if daily/weekly/monthly, array_max 5).
- `parameters` example (type 81): `shift_start`, `shift_finish` (select, H:i, 15-min options).

### GET /api/get_reports
- Query: `lang=en`, `user_api_hash`, optional `type`, `date_from`, `date_to`, `page`
- Resp: paginated `{items:{reports:{current_page,data,first_page_url,last_page,per_page,total,...}, types:[...]}}` (live total 0).

### POST /api/generate_report
- Query: `lang=en`, `user_api_hash`
- Body (form): `type`, `date_from`, `date_to`, optional `device_id`, `metas`, `fields`, `format`, `send_to_email`
- **Status:** endpoint exists but my probes returned **400 Bad Request** with all param combinations tried (type 1/81/2, with/without device_id, format pdf, metas, fields). Not successfully exercised — likely needs server-specific field set. (Documented, not hidden.)

### GET /api/sharing
- Query: `lang=en`, `user_api_hash`
- Resp: `{data:[...], pagination:{total, per_page, current_page, last_page, next_page_url, prev_page_url}}` (live empty).

### GET /api/get_user_drivers
- Query: `lang=en`, `user_api_hash`, `page`
- Resp: `{items:{drivers:{current_page,data,first_page_url,last_page,per_page,total,...}}, status:1}` (live empty).

### GET /api/get_sensors
- Query: `lang=en`, `user_api_hash`, `device_id`, `page`
- Resp: paginated `{current_page,data,first_page_url,last_page,per_page,total,links,status}` (live empty for device 3124).

### GET /api/get_services
- Query: `lang=en`, `user_api_hash`, `device_id`, `page`
- Resp: paginated (same shape as sensors) (live empty for device 3124).

### GET /api/get_events
- Query: `lang=en`, `user_api_hash`, `date_from`, `date_to`, optional `device_id`, `page`
- Resp: `{status:1, items:{data, path, per_page, next_page_url, prev_page_url}}` (live empty for range).

### GET /api/get_history
- Query: `lang=en`, `user_api_hash`, `device_id`, `from_date`, `to_date`, `from_time` (HH:MM:SS), `to_time` (HH:MM:SS), `page`
- **Note:** `from_time`/`to_time` are required — without them returns **400 Bad Request**.
- Resp: `{items:[...points...], device:{ id, imei, name, ..., icon_colors:{moving,stopped,offline,engine,blocked}, ...}}` (points have lat/lng/time/speed; live empty for the range).
- Example: `/api/get_history?lang=en&user_api_hash=..&device_id=3124&from_date=2026-12-01&to_date=2026-12-18&from_time=00:00:00&to_time=23:59:59&page=1`

### POST /api/send_gprs_command
- Query: `lang=en`, `user_api_hash`
- Body (form): `device_id`, `command` (`engine_on` / `engine_off` / others)
- **Status:** endpoint exists; invalid `command` returned **400** (validated). Not exercised with a real command (would change vehicle state).

### Other /api/ actions (client-whitelisted, per app service)
- `deviceInfo`, `dashboard` (summary fields), `groups`, `reportTypes`, `reports`, `sharingList`, `createShare`, `address`, `point`, `events`, `alerts`, `sensors`, `services`, `drivers`, `history`.
- `address` / `point` use Nominatim (OpenStreetMap) server-side (not the site's own key).

---

## 6. Web / AJAX routes (from HTML + JS `app.urls`)

Base: `https://gps.autofastgps.com`

| Route | Method | Purpose |
|---|---|---|
| `/objects/items_json` | GET | Live object/device data (polling `checkFrequency`) |
| `/objects/items` | GET | Device list page/data |
| `/objects/sidebar` | GET | Sidebar data |
| `/objects/destroy` | POST | Delete device |
| `/devices/change_active` | POST | Toggle device active |
| `/objects/change_group_status` | POST | Toggle group status |
| `/objects/stop_time/` | POST | Set device stop time |
| `/devices/follow_map/` | POST | Follow device on map |
| `/send_command/gprs` | POST | Send GPRS command |
| `/send_command/create` | — | Send-command modal endpoint |
| `/devices/commands` | GET | Commands page |
| `/address` | GET | Reverse geocode: `?lat&lon` (returns address) |
| `/address/search` | POST (`q`, `_token`) | Forward geocode: address → lat/lng |
| `/events` | GET | Events page |
| `/events/do_destroy` | POST | Delete event |
| `/history` | GET | History page |
| `/history/export` | GET | Export history |
| `/history/position` | GET | Single position |
| `/history/positions` | GET | Positions |
| `/history/delete_positions` | POST | Delete positions |
| `/dashboard` | GET | Dashboard |
| `/dashboard/block_content` | GET | Dashboard block content |
| `/alerts` | GET | Alerts page |
| `/alerts/edit`, `/alerts/destroy`, `/alerts/change_active` | — | Alert CRUD |
| `/alerts/custom_events`, `/alerts/commands` | GET | Alert events/commands |
| `/pois`, `/pois/sidebar`, `/pois/create`, `/pois/edit`, `/pois/destroy`, `/pois/change_active` | — | POIs CRUD |
| `/route`, `/routes/sidebar`, `/route/create`, `/route/edit`, `/route/destroy`, `/route/change_active` | — | Routes CRUD |
| `/geofences`, `/geofences/sidebar`, `/geofences/create`, `/geofences/edit`, `/geofences/destroy`, `/geofences/change_active` | — | Geofences CRUD |
| `/geofences_groups/change_status`, `/route_groups/change_status`, `/pois_groups/change_status` | POST | Group status |
| `/my_account/change_map` | POST | Change map |
| `/my_account_settings/change_map_settings` | POST | Map settings |
| `/sms_gateway/clear_queue` | GET | Clear SMS queue |
| `/chat/unread/count` | GET | Unread chat count |
| `/checklists/...` (`update_row_status`, `update_row_outcome`, `upload_file`, `sign_checklist`, `get_row`) | — | Checklist operations |
| `/device_media/images`, `/device_media/image`, `/device_media/delete`, `/device_media/upload` | — | Device media |
| `/devices_config/getApnData/` | GET | APN config |
| `/import/get_fields` | GET | Import fields |
| `/device/widgets/location/`, `/cameras/`, `/image/`, `/fuel_graph/`, `/gprs_command/`, `/recent_events/`, `/template_webhook/` | GET | Device widgets |
| `/lock_status/status/`, `/lock_status/history/`, `/lock_status/unlock/` | — | Lock status |
| `/devices_config/getApnData/` | GET | APN data |

---

## 7. Deep-dive findings

### 7.1 Pusher & push notifications
- **No Pusher app key/cluster** anywhere in the page or JS. Only a `userChannel` id is present; no Pusher SDK or subscription.
- **No FCM / APNs / push webhook** in the web app JS. Push (if any) is server-side, not configured in the client.
- Live updates are **AJAX polling** only (`checkFrequency`/`checkChatFrequency`/`checkChatUnreadFrequency`), not websocket.

### 7.2 Reverse geocoding
- `GET /address?lat=<lat>&lon=<lon>` → reverse geocoding (lat/lon → address).
- `POST /address/search` with `q` (+ CSRF `_token`) → forward geocoding (address → lat/lng). The app calls these via AJAX with the session; direct unauthenticated hits return the SPA shell/401.
- (The API proxy also uses OpenStreetMap Nominatim for `address`/`point`.)

### 7.3 Rate limit & CORS
- CORS: `Access-Control-Allow-Origin: *` on API responses (permissive).
- No `RateLimit-*`/`X-RateLimit-*` headers observed; no explicit quota/rate-limit code in the client JS. (Server-side limits unknown — not observable from client.)
- Server: `Apache/2.4.37`, `PHP/8.2.29`; API returns `application/json`, `Cache-Control: no-cache, private`.

---

## 8. Raw JSON examples

Login:
```json
{"status":1,"user_api_hash":"$2y$10$Iz9tPBEzcMrip51pOJ8PIO38AKxdvDuaHmDMEH5cMccdreTVh2P2u"}
```

get_devices (abridged shape):
```json
[{"id":13,"title":"Main uddin","items":[{"id":3124,"name":"Mainuddin ","online":"offline","imei":"862041080005094","speed":0,"lat":0,"lng":0}]}]
```

devices_groups:
```json
{"0":{"id":13,"user_id":1604,"title":"Main uddin","open":false},"pagination":{"total":1,"per_page":10,"current_page":1,"last_page":1}}
```

get_alerts:
```json
{"status":1,"items":{"alerts":""}}
```

get_reports_types (item shape):
```json
{"type":1,"name":"General information","formats":["html","json","xls","xlsx","pdf","pdf_land"],"fields":["devices","metas","speed_limit","stops"],"validation":{...},"parameters":[]}
```

get_history (with times):
```json
{"items":[],"device":{"id":3124,"imei":"862041080005094","name":"Mainuddin ","icon_colors":{"moving":"green","stopped":"yellow","offline":"red","engine":"yellow","blocked":"black"}}}
```
