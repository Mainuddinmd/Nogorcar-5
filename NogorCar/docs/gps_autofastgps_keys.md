# Second-Party Website API Keys — gps.autofastgps.com
**Website:** https://gps.autofastgps.com/objects

এই ফাইলে শুধু `gps.autofastgps.com` সাইটের (second party) API key আর API-এর কাজ রাখা হয়েছে।
আমার নিজের app/web-এর (Supabase, Cloudinary, admin password ইত্যাদি) কী এখানে নেই।

> ⚠️ এই ফাইলে গোপন কী রয়েছে — Git-এ commit/pull করবেন না।

---

## ১. সাইটের API Key / ক্রেডেনশিয়াল

| # | কী | মান | কাজ |
|---|-----|-----|-----|
| 1 | `user_api_hash` | `$2y$10$Iz9tPBEzcMrip51pOJ8PIO38AKxdvDuaHmDMEH5cMccdreTVh2P2u` | সাইটের মূল API key। `/api/login` করলে এটা পাওয়া যায়; সব ডেটা-এন্ডপয়েন্টে `?user_api_hash=<এটা>` হিসেবে দিতে হয়। |
| 2 | লগইন ইউজারনেম | `mainuddin2026` | `/api/login` এ `email` প্যারামিটারে যায় (প্ল্যাটফর্মে নাম `email`, কিন্তু আসলে ইউজারনেম)। |
| 3 | লগইন পাসওয়ার্ড | `mainuddin2026` | `/api/login` এ `password` প্যারামিটারে যায়। |
| 4 | Google Maps API key | `AIzaSyDZnGvf6fZcVBEgt9QjFyFQuRK_gaiNA84` | সাইটের ম্যাপে Google Maps বেস লোড করতে ব্যবহৃত। |
| 5 | Bing Maps key | `o9kmkHefhnQwHCIqSsWW~2a6IssxKGMYr3GaO3p1Jyg~AitOZ9Gu0PSYZig6Ub3aNlvCi5w814YVHhrx70dcscV4XQ-GFhoNK2XO-Mb9DglP` | সাইটের বিকল্প ম্যাপে Bing বেস লোড করতে ব্যবহৃত। |
| 6 | `userChannel` (Pusher channel) | `6b2a66077b45fb1b1624e7bdd0b88ce4` | রিয়েল-টাইম চ্যাট/নোটিফিকেশনের জন্য Pusher চ্যানেল আইডি। |
| 7 | `user_id` | `1604` | সাইটে ইউজারের সংখ্যাবাচক আইডি। |
| 8 | `map_id` | `52` | ডিফল্ট ম্যাপ কনফিগারেশন আইডি। |

> `here_api_key`, `mapbox_access_token`, `maptiler_key`, `tomtom_key` — এগুলো সাইটে খালি (`""`) ছিল, তাই কোনো key নেই।

---

## ২. `/api/login` — লগইন ও API key পাওয়া

- **Endpoint:** `POST https://gps.autofastgps.com/api/login`
- **Body (JSON):** `{"email":"<ইউজারনেম>","password":"<পাসওয়ার্ড>"}`
- **ফলাফল:** `{"status":1, "user_api_hash":"<মূল API key>", "permissions":{...}}`
- **কাজ:** ক্রেডেনশিয়াল দিয়ে লগইন করে `user_api_hash` পাওয়া যায় (এটাই প্রতিটি ডেটা-এন্ডপয়েন্টে ব্যবহার করতে হয়)। `permissions` অংশে কোন কিছু দেখা/সম্পাদনা/মুছতে পারবেন তা বলে দেয়।
- **পরীক্ষিত:** 200 OK।

---

## ৩. ডেটা-এন্ডপয়েন্ট (`/api/<name>?user_api_hash=...`)

সব এন্ডপয়েন্টে `lang=en` ও `user_api_hash=<কী>` কোয়েরি প্যারামিটার দিতে হয়।

| এন্ডপয়েন্ট | কাজ |
|---|---|
| `get_devices` | সব গাড়ি/ডিভাইসের তালিকা (`[{id,title,items:[device]}]`)। |
| `devices_groups` | গ্রুপ/গোষ্ঠী তালিকা (প্যাগিনেশন সহ)। |
| `get_alerts` | অ্যালার্ট/সতর্কতা তালিকা। |
| `get_reports_types` | রিপোর্টের ধরন (টাইপ) তালিকা (71টি)। |
| `get_reports` | তৈরি রিপোর্টের তালিকা। |
| `sharing` | শেয়ার করা লিংক/শেয়ারিং তালিকা। |
| `get_user_drivers` | ড্রাইভারদের তালিকা। |
| `get_sensors` | সেন্সর/ইনস্ট্রুমেন্ট তালিকা। |
| `get_services` | সার্ভিস/মেন্টেন্যান্স রেকর্ড। |
| `get_events` | ইভেন্ট (জোর/স্পিড/জিওফেন্স ইত্যাদি) তালিকা। |
| `get_history` | গাড়ির ট্র্যাক/হিস্টরি পয়েন্ট (lat/lng/সময়/গতি)। |
| `send_gprs_command` / `send_command_data` | গাড়িতে GPRS কমান্ড (ইঞ্জিন অন/অফ ইত্যাদি) পাঠানো। |
| `generate_report` | নতুন রিপোর্ট তৈরি করা। |

উদাহরণ:
```
GET https://gps.autofastgps.com/api/get_devices?lang=en&user_api_hash=$2y$10$Iz9tPBEzcMrip51pOJ8PIO38AKxdvDuaHmDMEH5cMccdreTVh2P2u
GET https://gps.autofastgps.com/api/get_history?lang=en&user_api_hash=...&device_id=3124&from_date=...&to_date=...
```

---

## ৪. ওয়েব অ্যাপের URL রুট (HTML/JS-এ পাওয়া)

এগুলো নির্দিষ্ট ফাংশন/দৃশ্যের জন্য AJAX রুট:

| রুট | কাজ |
|---|---|
| `/objects/items_json` | ডিভাইস/অবজেক্ট ডেটা JSON (AJAX)। |
| `/objects/items` | ডিভাইস লিস্ট পেজ/আইটেম। |
| `/objects/sidebar` | সাইডবার ডেটা। |
| `/objects/destroy` | ডিভাইস মুছা। |
| `/devices/change_active` | ডিভাইস অ্যাক্টিভ/ইন্যাক্টিভ। |
| `/objects/change_group_status` | গ্রুপ স্ট্যাটাস বদলানো। |
| `/objects/stop_time/` | ডিভাইস স্টপ টাইম সেট। |
| `/devices/follow_map/` | ডিভাইস ম্যাপে ফলো করা। |
| `/send_command/gprs` | GPRS কমান্ড পাঠানো। |
| `/devices/commands` | কমান্ড পেজ। |
| `/address` | ঠিকানা (geocoder)। |
| `/events` | ইভেন্ট পেজ। |
| `/history`, `/history/position`, `/history/positions` | হিস্টরি/পজিশন। |
| `/dashboard`, `/dashboard/block_content` | ড্যাশবোর্ড। |
| `/alerts`, `/pois`, `/route`, `/geofences` | অ্যালার্ট/POI/রুট/জিওফেন্স। |
| `/my_account/change_map` | ম্যাপ পরিবর্তন। |
| `/sms_gateway/clear_queue` | SMS কিউ পরিষ্কার। |
| `/chat/unread/count` | অপ্রদর্শিত চ্যাট গণনা। |
| `/checklists/...` | চেকলিস্ট সংক্রান্ত অপারেশন। |

---

## ৫. কোন জায়গায় কোন কি নামে আছে (কোথায় পাওয়া যায়)

`https://gps.autofastgps.com/objects` পেজের HTML/JS-এ (`nc_objects2.html` থেকে) এই কীগুলো নিচের নাম/ভ্যারিয়েবলে থাকে। ওই পেজ লোড করে DevTools → Elements/Console-এ খুঁজে পাওয়া যাবে:

| কী | সাইটে থাকার নাম/জায়গা | কোথায় | কাজ বিস্তারিত |
|---|---|---|---|
| `user_api_hash` | `user_api_hash` (প্রতি রিকোয়েস্টের query প্যারামিটার) | `/api/login` এর উত্তর JSON-এ (`user_api_hash` ফিল্ড); তারপর সব `/api/<name>?user_api_hash=...` এ | লগইনের সাথে যুক্ত গোপন হ্যাশ (`$2y$10$...`)। এটা ছাড়া ডেটা-এন্ডপয়েন্ট 401/লগইন চায়। প্রতিবার নতুন সেশনে বা পাসওয়ার্ড বদলালে বদলে যেতে পারে। |
| লগইন ইউজারনেম | লগইন ফর্মের `email` ফিল্ড | `/authentication/create` পেজের লগইন ফর্ম (ফিল্ড নাম `email`, মান ইউজারনেম) | অ্যাকাউন্ট ইডেন্টিফিকেশন। `/api/login` এ `email` হিসেবে যায়। |
| লগইন পাসওয়ার্ড | লগইন ফর্মের `password` ফিল্ড | একই লগইন ফর্ম | `/api/login` এ `password` হিসেবে পাঠানো হয়; সাইটে হ্যাশ হিসেবে থাকে। |
| Google Maps key | `keys.google_maps_key` ও `googleQueryParam.key` | `app.settings.keys.google_maps_key` (পেজ JS অবজেক্ট `app`-এ), ম্যাপ ইনিশিয়ালাইজেশনে | Google Maps JavaScript API-র কী; ম্যাপ বেস/মার্কার/অনুভূমিক ইত্যাদি লোড করতে ব্যবহৃত। |
| Bing Maps key | `keys.bing_maps_key` | `app.settings.keys.bing_maps_key` | বিকল্প ম্যাপ ব্যাকেন্ড হিসেবে ব্যবহৃত (Bing Maps)। |
| `userChannel` | `channels.userChannel` | `app.channels.userChannel` (Pusher চ্যানেল) | রিয়েল-টাইম চ্যাট/নোটিফিকেশনের জন্য Pusher-এ চ্যানেল আইডি; এই ইউজারের গোপন চ্যানেল। |
| `user_id` | `user_id` | পেজের `app.user_id` (মান 1604) | সাইটে ইউজারের সংখ্যাবাচক আইডি; ডেটা ফিল্টারিং/অ্যাসিস্টেন্সে ব্যবহৃত। |
| `map_id` | `settings.map_id` | `app.settings.map_id` (মান 52) | ডিফল্ট ম্যাপ কনফিগারেশন (ম্যাপ টাইপ/অপশন) আইডি; ম্যাপ কনফিগ অ্যাপে লোড করতে ব্যবহৃত। |
| (খালি) | `keys.here_api_key`, `keys.mapbox_access_token`, `keys.maptiler_key`, `keys.tomtom_key` | `app.settings.keys.*` | এগুলোর মান খালি ছিল — কোনো key নেই, ব্যবহারের অনুমতি/কী নেই। |

উপরের `app`-অবজেক্টটা পেজে এই রুপে সেট হয় (সংক্ষিপ্ত):
```js
$.extend(true, app, {
  user_id: 1604,
  channels: { userChannel: "6b2a66077b45fb1b1624e7bdd0b88ce4" },
  settings: {
    map_id: 52,
    keys: {
      google_maps_key: "AIzaSyDZnGvf6fZcVBEgt9QjFyFQuRK_gaiNA84",
      bing_maps_key: "o9kmkHefhnQwHCIqSsWW~2a6IssxKGMYr3GaO3p1Jyg~AitOZ9Gu0PSYZig6Ub3aNlvCi5w814YVHhrx70dcscV4XQ-GFhoNK2XO-Mb9DglP",
      here_api_key: "", mapbox_access_token: "", maptiler_key: "", tomtom_key: ""
    }
  }
});
```

> নোট: `user_api_hash` ও কুকিজ সেশন পেজের স্থির HTML-এ নেই; লগইনের পর রিপোজিটরি/AJAX রেসপন্সে গিয়ে পাওয়া যায়। বাকি কী (`google_maps_key`, `bing_maps_key`, `userChannel`, `user_id`, `map_id`) স্থির `app`-অবজেক্টে থাকে।

---

## ৬. Base URL

সাইটের মূল Base URL:

```
https://gps.autofastgps.com
```

- পুরো অ্যাপের রুট/আস্তানা: `app.urls.asset` = `https://gps.autofastgps.com/`
- সমস্ত এপিআই/রুট এই Base URL-এর নিচে: `/api/login`, `/api/<name>`, `/objects/items_json`, `/address` ইত্যাদি।
- ফাইল/সাবপাথ উদাহরণ: `https://gps.autofastgps.com/streetview.jpg` (Street View ছবি)।

---

## ৭. লাইভ নোটিফিকেশন প্রটোকল

সাইটের ক্যাপচার করা HTML/JS-এ Pusher/websocket (`ws://` বা `wss://`) **নেই**; লাইভ আপডেট **AJAX polling** দিয়ে হয় (নির্দিষ্ট সময়ে সার্ভার থেকে নতুন ডেটা আনা):

| সেটিং | মান | কাজ |
|---|---|---|
| `checkFrequency` | `5` (সেকেন্ড) | মূল ড্যাশবোর্ড/ডিভাইস অবস্থা পর্যালোচনা; `/objects/items_json` (ও `/objects/items`) বারবার AJAX করে লাইভ ডেটা আপডেট করে। |
| `checkChatFrequency` | `5` (সেকেন্ড) | চ্যাটের নতুন মেসেজ পর্যালোচনা (প্রতি ৫ সেকেন্ড)। |
| `checkChatUnreadFrequency` | `60` (সেকেন্ড) | অপ্রদর্শিত চ্যাট/মেসেজ গণনা আপডেট (`/chat/unread/count`)। |
| `offlineTimeout` | `86400` (সেকেন্ড) | ইউজার অফলাইন/স্লিপের সময়সীমা (২৪ ঘণ্টা)। |

- **Polling রুট:** `app.urls.check` = `https://gps.autofastgps.com/objects/items_json` (লাইভ অবজেক্ট/ডিভাইস স্ট্যাটাস), `app.urls.chatUnreadMsgTotalCount` = `https://gps.autofastgps.com/chat/unread/count`।
- **রেট নিয়ন্ত্রণ:** পেজে `checkFrequency` / `checkChatFrequency` / `checkChatUnreadFrequency` ভ্যালু বদলে polling রেট বাড়াই/কমাও যায়।
- **সত্যিকারিন রিয়েল-টাইম (websocket/Pusher) পাওয়া যায়নি:** ক্যাপচার করা পেজে কোনো `pusher`, `websocket`, `sockjs`, `ws://`, `wss://` স্ক্রিপ্ট/রুট ছিল না — তাই লাইভ নোটিফিকেশন এই polling-ই।

---

## ৮. নোট

- `user_api_hash` হ্যাশ (`$2y$...`) দিয়ে ডেটা-এন্ডপয়েন্ট ডাকা যায়; সাইটে লগইন সেশন/কুকিজও আলাদা (Method B)।
- পাসওয়ার্ড/হ্যাশ পরিবর্তন হলে এই ফাইল আপডেট করুন।
- এই কীগুলো শেয়ার করবেন না; চাইলে সাইটে rotate করুন।
