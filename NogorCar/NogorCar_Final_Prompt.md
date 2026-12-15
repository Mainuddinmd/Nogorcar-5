# NogorCar — সম্পূর্ণ Build Prompt

## ব্যবহার বিধি (Google Antigravity)
পুরো prompt একবারে paste করো। **ধাপ ক্রমানুসারে করবে: ধাপ ০ থেকে ৮। প্রতিটি ধাপ শেষে থামবে, ফলাফল দেখাবে, আমার অনুমোদন পেলে পরেরটি শুরু করবে।**

---

# সাধারণ নিয়ম (সব ধাপে প্রযোজ্য)

## প্রজেক্ট
**NogorCar**: Flutter (Web + iOS + Android) + Firebase। তিনটি সেবা: GPS Tracker Subscription, Auction Sheet Verification, Referral।

## কাজের নিয়ম
- শুরুতে workspace দেখো। আগের code থাকলে নতুন project বানাবে না; পড়ে জানাও কী আছে, কী বদলাতে হবে, আর কী ঝুঁকি আছে (hardcoded password, demo data, খোলা rules)। অনুমতি ছাড়া গঠন ভাঙবে না বা কিছু মুছবে না।
- শুধু বর্তমান ধাপের কাজ করো, সম্পূর্ণ কোড দাও। `TODO`, অর্ধেক function বা "বাকি অংশ একই" লেখা চলবে না।
- ধাপ শেষে `flutter analyze` ও build চালাও, error ঠিক করো, তারপর কী হলো আর কী যাচাই বাকি তা জানাও।
- কোনো API, field বা ব্যবসার নিয়ম অস্পষ্ট হলে **আন্দাজ করবে না, প্রশ্ন করবে**।
- আগের ধাপের কাজ করা feature ভাঙবে না।

## কোনো Demo Data নয়
- কোনো mock, dummy, sample, placeholder বা seed data থাকবে না।
- "সংযুক্ত কোড" অংশটি ভিত্তি হিসেবে ব্যবহার করবে।
- সব তথ্য আসবে Firestore, Storage বা GPS API থেকে। না থাকলে "কোনো তথ্য নেই" বা "শীঘ্রই আসছে"।
- একমাত্র প্রাথমিক setup: admin account এবং খালি config document।
- পরীক্ষা হবে আসল test account দিয়ে। পরীক্ষার record পরে মুছে ফেলবে।

## Tech
- সর্বশেষ stable Flutter ও package (pub.dev থেকে যাচাই করে নাও)।
- State: `provider`। Map: `flutter_map`। HTML renderer ব্যবহার করবে না।
- Cloud Functions (2nd gen, TypeScript), Firestore, Storage, Hosting, FCM।
- নতুন project হলে code feature অনুযায়ী ভাগ করো: `lib/core/`, `lib/features/<name>/`, `functions/src/`।
- Tile provider-এর ব্যবহার-শর্ত মেনে চলবে; tile URL config থেকে আসবে।

## নিরাপত্তা
- **Login:** mobile + password। Callable function server-এ salted bcrypt/argon2 hash যাচাই করে Firebase **custom token** দেবে। Hash থাকবে `secrets/{uid}`-এ, client পড়তে পারবে না।
- ৫ বার ভুল হলে ১০ মিনিট lock (server time)। Lock চলাকালে সঠিক password-ও চলবে না।
- Admin: username `mainuddin`। Password কোড, prompt বা repo-তে থাকবে না; একবারের setup script environment variable থেকে নেবে (কমপক্ষে ১২ অক্ষর)। Role হবে custom claim `admin`।
- Guest পড়তে পারবে শুধু `config/public`। User পড়তে পারবে শুধু নিজের document। Block হওয়া user কিছুই পারবে না।
- Status, মেয়াদ, role ও টাকার field লিখবে শুধু Cloud Functions।
- Password reset, block বা logout-all হলে refresh token revoke করো; function-এ revoked token যাচাই করো।

## UI
- রং: primary `#0A6CFF`, accent `#FFB800`, danger `#E53935`, success `#16A34A`, background `#F7F9FC`, surface `#FFFFFF`, text `#0F172A`, muted `#64748B`।
- ফন্ট: Noto Sans Bengali + Inter। Card radius 16, button 12, popup 20। Spacing 8/12/16/24/32। হালকা shadow।
- সব device-এ responsive; touch target ≥ 44×44; SafeArea।
- Web-এ Navbar উপরে, mobile-এ নিচে। Browser/system back আগে popup, তারপর panel, তারপর screen বন্ধ করবে (`PopScope`)।
- Loading-এ shimmer, error-এ বাংলা বার্তা + "আবার চেষ্টা"। Double submit বন্ধ।
- Map ও list-এ `RepaintBoundary`; একটি পরিবর্তনে পুরো screen rebuild হবে না।
- সব দাম, নম্বর, popup, notice, reminder ও share message Admin Panel থেকে বদলানো যাবে।

## Data Model
```
config/public      sliderImages, adminText, gpsPrice, gpsBkash, auctionPrice,
                   auctionBkash, whatsapp, gpsTools[{key,label,icon,order,on}],
                   tileUrl, shareMessage, termsUrl, privacyUrl
config/private     reminderText{d7,d3,d1,d0}                      (admin only)
users/{uid}        name, mobile, profession, joinDate, referralCode,
                   referredBy, referredTag, blocked, fcmTokens[]
secrets/{uid}      passwordHash, wrongAttempts, lockUntil          (server only)
mobiles/{mobile}   uid                                             (unique)
txnIds/{txnId}     appId                                           (unique)
applications/{id}  uid, type(gps|auction), carName|chassisNumber, bkashNumber,
                   transactionId, amount, whatsapp, status, rejectReason,
                   deviceId, submittedAt, approvedAt, runAt, expiresAt,
                   refundStatus, refundNote, requestId
gps_credentials/{uid}  username, password          (owner read, admin write)
gps_sessions/{uid}     apiHash বা cookie (encrypted) (server only)
notices, popups, referrals, admin_logs
```

---

# ধাপ ০ — GPS API যাচাই (সবার আগে, app-এর কোড নয়)

GPS source: `https://gps.autofastgps.com` (login-এর পর `/objects`)। এটি GPSWOX-ধরনের platform বলে অনুমান; **যাচাই করো**।

একটি ছোট script লেখো, যা `GPS_USER` ও `GPS_PASS` environment variable থেকে নিয়ে:
1. `POST /api/login` (body: `email`, `password`) call করে `user_api_hash` নেবে।
2. নিচের endpoint-গুলো `?lang=en&user_api_hash=...` দিয়ে পরীক্ষা করবে।

| কাজ | Endpoint | অবস্থা |
|---|---|---|
| গাড়ি ও live position | `GET get_devices` | GPSWOX-ভিত্তিক নথিতে আছে |
| Group | `GET devices_groups` | নথিতে আছে |
| Event | `GET get_events` (date_from, date_to, device_id) | নথিতে আছে |
| History | `GET get_history` (device_id, date_from, time_from, date_to, time_to) | নথিতে আছে |
| Alert | `GET get_alerts` | নথিতে আছে |
| Report | `GET get_reports`, `get_reports_types`, `POST generate_report` | নথিতে আছে |
| Maintenance | `GET get_services` (device_id) | নথিতে আছে |
| Sharing | `GET sharing` | নথিতে আছে |
| Driver | `GET get_user_drivers` | নথিতে আছে |
| Sensor | `GET get_sensors` (device_id) | যাচাই দরকার |
| Command | `GET send_command_data`, `POST send_gprs_command` | যাচাই দরকার |
| Address | geocoder endpoint | খুঁজে বের করতে হবে |
| Share link তৈরি | POST sharing | যাচাই দরকার |

3. প্রতিটির HTTP status ও field-এর নাম-ধরন `docs/gps_api.md`-এ লেখো। Password, hash, IMEI, ফোন ও অবস্থান লিখবে না।
4. পরীক্ষায় কোনো command পাঠাবে না, কিছু বদলাবে বা মুছবে না।
5. আসল response থেকে ঠিক করো Move, Idle, Stop, Offline, Inactive, Never connected কোন field দিয়ে চেনা যাবে।

Password ও hash log, screenshot, artifact বা git-এ রাখবে না। **পদ্ধতি B (web session):** `/api/login` না চললে থেমে জানাও। আমি নিশ্চিত করলে যে autofastgps এভাবে ব্যবহারের অনুমতি দিয়েছে, "সংযুক্ত কোড" অনুযায়ী এগোবে:
1. login page থেকে cookie, CSRF `_token` ও form-এর `action` নিয়ে login।
2. `GET /objects/items_json` পরীক্ষা। এই path আমার দেওয়া, যাচাই করা হয়নি।
3. History ও অন্য সেবার path `/objects` page-এর network request দেখে বের করে `docs/gps_api.md`-এ লেখো।
CAPTCHA বা অন্য বাধা থাকলে পাশ কাটাবে না, থেমে জানাবে। নকল data বানাবে না।

**শেষ হওয়ার শর্ত:** আসল account-এ A বা B পদ্ধতিতে login এবং গাড়ির তালিকা সফল। কোনটি ব্যবহার হবে তা লেখা থাকবে।

---

# ধাপ ১ — Foundation ও Guest Home
- Project setup, theme, routing, Firebase config, security rules-এর ভিত্তি।
- Home: Navbar (Logo, "NogorCar", Profile/Login) → Slider → Admin Text → GPS section → Auction section → ভাসমান WhatsApp button।
- `config/public` live listen করো; শেষ config cache করো; offline banner ও pull-to-refresh।
- Slider, text বা WhatsApp খালি হলে সেই অংশ লুকাবে। দাম বা bKash খালি হলে button disabled + "শীঘ্রই আসছে"।

**শেষ হওয়ার শর্ত:** Web ও Android build হয়; খালি database-এ কোনো নকল তথ্য দেখায় না।

# ধাপ ২ — Registration, Login, Profile
- Guest Apply, Verification বা Share চাপলে Registration popup; চাওয়া কাজটি মনে রাখবে, সফল হলে সেটাই খুলবে।
- Field: নাম (≥৩), mobile (`^01\d{9}$`), পেশা (Student/Business/Service/Driver/Other), password (≥৬, eye), Terms ও Privacy checkbox।
- Duplicate mobile server-এ যাচাই (`mobiles/{mobile}`, transaction)। থাকলে login-এর link।
- Login popup: mobile, password, "Password ভুলে গেছেন?" (WhatsApp-এ prefilled message), "Admin Login" button।
- Login-এর পর: না-দেখা popup একবার → notification permission → অপেক্ষমাণ form।
- Profile: My Applications, My Account, Notices, Logout (confirmation), Account Delete। My Account-এ password বদলাতে পুরনোটি লাগবে, mobile বদলাতে duplicate check।

**শেষ হওয়ার শর্ত:** register, login, lock, logout ও rules-এর emulator test পাস।

# ধাপ ৩ — GPS Apply ও Admin অনুমোদন
- Apply form: উপরে Admin Text, bKash নম্বর, দাম; field: গাড়ির নাম (≥৩), bKash নম্বর, Transaction ID (`^[A-Za-z0-9]{6,20}$`, সাহায্য-লেখা: bKash Payment-এর নিচে পাবেন)।
- Transaction ID GPS ও Auction মিলিয়ে unique। `requestId` (form খুললে একবার তৈরি UUID) দিয়ে retry-তে duplicate বন্ধ।
- অসম্পূর্ণ form-এর draft থাকবে; submit, logout বা delete-এ মুছবে।
- My Applications: নতুনটি আগে; status Pending → Approved → Active → Expired, বা Rejected (কারণ + আবার Apply)। Active-এ বাকি দিন, "Go to GPS", username/password ও Copy।
- Admin Panel: Login; GPS Applications (badge, ২৪ ঘণ্টা+ flag, Approve/Reject); Price ও bKash; WhatsApp, Admin Text, Slider upload; Users (Block, Password Reset)।
- **Run:** Admin আগে autofastgps panel-এ user account ও device তৈরি করবে। NogorCar-এ username ও password দেবে → function login যাচাই করে সেই account-এর device তালিকা দেখাবে → Admin গাড়ির `deviceId` বেছে Run দেবে। App নিজে কোনো GPS username বা password বানাবে না।
- এক user = একটি GPS account; প্রতিটি গাড়ির মেয়াদ আলাদা।
- মেয়াদ: Run-এর দিন = দিন ১; ৩০তম দিনের 23:59:59 (Asia/Dhaka) পর্যন্ত। আগে renew করলে `expiresAt + ৩০ দিন`; পরে করলে আজ থেকে নতুন ৩০ দিন। Grace নেই।
- সব admin কাজ `admin_logs`-এ।

**শেষ হওয়ার শর্ত:** আসল test account দিয়ে Apply → Approve → Run সফল।

# ধাপ ৪ — Go to GPS: Login ও Live Map (সবচেয়ে গুরুত্বপূর্ণ)
`docs/gps_api.md` অনুসরণ করো।

**Login flow**
- "Go to GPS" শুধু অন্তত একটি active গাড়ি থাকলে দেখাবে।
- প্রথমবার GPS username/password-এর login screen। `gpsLogin` function ধাপ ০-তে সফল পদ্ধতিতে (A বা B) login করবে।
- `user_api_hash` (A) বা session cookie (B) server-এ encrypted থাকবে (key Secret Manager-এ), client-এ কখনো যাবে না। GPS password বা hash log হবে না।
- Username অবশ্যই ওই user-কে দেওয়া account হতে হবে। ৫ ভুলে ১০ মিনিট lock।
- পরের বার আবার password লাগবে না। Hash অচল হলে login screen ফিরবে।

**Proxy**
- Client শুধু callable function call করবে; অনুমোদিত action-এর নির্দিষ্ট তালিকা, ইচ্ছামতো URL নয়।
- প্রতি request-এ যাচাই: block নয়, মেয়াদ আছে, চাওয়া `deviceId` এই user-এর active তালিকায় আছে। Response থেকে অন্য device বাদ দেবে (event ও report সহ)।

**Screen**
- Login screen ও সব GPS screen NogorCar-এর নিজস্ব design-এ। WebView বা iframe ব্যবহার করবে না।
- শুধু NogorCar Navbar ও আমাদের widget। autofastgps-এর কোনো webpage, iframe, menu, sidebar বা navbar দেখাবে না।
- সব active গাড়ি একসাথে marker হিসেবে। Move সবুজ, Idle হলুদ, Stop কমলা, Offline ধূসর, Inactive লাল, Never connected কালো।
- ডান-মাঝখানে উল্লম্ব ১৩টি tool slot: All, Move, Idle, Stop, Offline, Inactive, Never connected, Objects, Events, History, Ungrouped, এবং আরও ২টি। নাম, icon, ক্রম ও on/off Admin Panel থেকে। ২টি slot-এ কী কাজ হবে তা config-এর নির্দিষ্ট action তালিকা থেকে বাছা যাবে (Reports, Maintenance, Sharing, Command)। ছোট screen-এ toolbar scroll হবে।
- গাড়ি চাপলে: নাম, গতি, শেষ update, status, অবস্থান, address।
- প্রতি ১৫ সেকেন্ডে refresh; background বা hidden tab-এ বন্ধ, ফিরলে চালু। আগের request শেষ না হলে নতুনটি নয়। Refresh-এ map-এর zoom ও অবস্থান বদলাবে না।
- সংযোগ গেলে শেষ অবস্থান সময়সহ "পুরনো তথ্য" হিসেবে দেখাবে।

**শেষ হওয়ার শর্ত:** আসল test account দিয়ে login থেকে map পর্যন্ত চালিয়ে screenshot দাও (ব্যক্তিগত তথ্য ঢেকে); autofastgps-এর সাথে অবস্থান মিলে যায়; এক user অন্যের গাড়ি আনতে পারে না (test করে দেখাও)।

# ধাপ ৫ — Dashboard ও অন্য GPS সেবা
- শুধু ধাপ ০-তে সফল endpoint ব্যবহার করবে। History button-এর `onHistory` এখানে সত্যিকারের history screen-এ যুক্ত করবে। যে data API দেয় না, সেই অংশ দেখাবে না।
- Dashboard: distance, engine hours, fuel, ignition, mileage, idle time, max speed (device, sensor ও history data থেকে; fuel শুধু sensor থাকলে)।
- History: তারিখ বাছাই, route playback, trip ও stop।
- Events/Alerts, Sensors, Maintenance, Driver, Address, Reports (দৈনিক/সাপ্তাহিক/মাসিক), Sharing link (মেয়াদসহ)।
- Mobile-এ GPS অংশে নিচের navigation: Live Map, Dashboard, Profile।
- **Engine command:** account-এ অনুমতি থাকলে তবেই। Password আবার চাইবে, confirmation নেবে, গতি ০ ও data টাটকা না হলে engine বন্ধ করবে না। ফলাফল নিশ্চিত না হলে "পাঠানো হয়েছে" লিখবে, "সফল" নয়। সব command log হবে।
- Back: panel → Live Map → Home। "Home-এ যান" দিলে session থাকবে; Logout দিলে সব device থেকে বের হবে ও `gps_sessions` মুছবে।

**শেষ হওয়ার শর্ত:** প্রতিটি screen আসল data দিয়ে যাচাই করা।

# ধাপ ৬ — Auction Sheet ও Referral
**Auction**
- Field: chassis (`^[A-Za-z0-9]{6,}$`), bKash নম্বর, Transaction ID, WhatsApp নম্বর (যেখানে sheet যাবে)।
- Pending → Paid → Processing → Done / Not Found, বা Rejected (কারণসহ)।
- Done: "WhatsApp-এ পাঠানো হয়েছে" (Admin হাতে পাঠাবে)। Not Found: কারণ + Refund Status (Pending/Refunded/সমন্বয়) + note।
- Admin Auction tab।

**Referral**
- Link: `https://nogorcar.web.app/?ref=<code>&tag=gps|auction` (Web-First); share sheet বা Copy Link।
- শুধু নতুন user; নিজের code বাদ; এক user একবার। Application submit-এ count, Approve-এ confirmed (GPS: Approved, Auction: Paid), Reject-এ rejected।
- Admin Referral tab: referrer, referred, tag, তারিখ, count, "পুরস্কার দেওয়া হয়েছে" + তারিখ।

**শেষ হওয়ার শর্ত:** দুই flow শুরু থেকে শেষ পর্যন্ত পরীক্ষিত।

# ধাপ ৭ — Notice, Push, Reminder, বাকি Admin
- Status বদলালে notice + push। Permission না থাকলেও notice ও unread badge থাকবে।
- Popup: সবার বা নির্দিষ্ট user-এর; প্রতি version একবার। নতুন version দিলে আবার।
- প্রতিদিন 00:05 (Asia/Dhaka) মেয়াদোত্তীর্ণ গাড়ি Expired; সকাল 10:00-এ ৭, ৩, ১ দিনের reminder ও বন্ধের বার্তা। একই reminder দুবার নয়।
- Admin: GPS Members (৭ দিনের লাল তালিকা, renewal Run), Popup/Notice/Reminder editor, GPS Tools config।
- **মেয়াদ শেষ বা block হলে** Admin তালিকায় "autofastgps panel-এ device/account বন্ধ করুন" কাজ দেখাবে; না হলে user সরাসরি ওই সাইটে ঢুকতে পারবে।
- Renewal-এর button user-side-এ নেই; Admin যোগাযোগ করবে।
- Account Delete: সতর্কবার্তা (GPS বন্ধ, টাকা ফেরত নেই); password আবার চাইবে; user-এর profile, credential, session, token মুছবে; application, payment ও referral record থাকবে (Privacy Policy-তে উল্লেখ থাকবে)।

**শেষ হওয়ার শর্ত:** মেয়াদ ও renewal-এর সময়-ভিত্তিক test পাস।

# ধাপ ৮ — চূড়ান্ত পরীক্ষা ও Release
- Web (Chrome, Safari, Edge, Firefox), Android, iOS-এ সব flow।
- Rules test: অন্যের data পড়া বা লেখা যায় না। Repo ও build-এ কোনো secret নেই।
- কোথাও demo data, `TODO` বা অকেজো button নেই।
- App Store ও Play Store-এর payment ও account deletion নীতি যাচাই করে ঝুঁকি জানাও।
- বাংলায় setup, deploy ও Admin ব্যবহার-নির্দেশিকা দাও।

---

# সংযুক্ত কোড (ধাপ ৪-এর ভিত্তি, পদ্ধতি B)

আমার আগের `GpsService` ও `CustomDashboard` কোডের সংশোধিত রূপ। আসল account-এ এখনো চালিয়ে দেখা হয়নি।

- Login ও data আনা Cloud Function-এ, কারণ Flutter Web থেকে সরাসরি call CORS-এ আটকাবে এবং browser cookie পড়তে দেয় না।
- `src/normalize.ts` ধাপ ০-এর আসল response দেখে লিখবে। `id` হবে string (`deviceId`-র সমান); `status` হবে `move|idle|stop|offline|inactive|never|unknown`। অনুমান করে field-এর নাম বসাবে না।
- `GPS_SESSION_KEY` Secret Manager-এ রাখবে (32 byte, base64)।
- পদ্ধতি A সফল হলে শুধু server-এর `webLogin` ও `items` বদলাবে; Flutter কোড একই থাকবে।
- Project-এর গঠন অনুযায়ী file-এ বসাবে। `functions/src/index.ts`-এ `initializeApp()` ও export যোগ করবে।
- `CustomDashboard` ধাপ ৪-এর map screen-এর তালিকা অংশ; map ও উল্লম্ব tool bar ধাপ ৪ অনুযায়ী যোগ করবে, রং ও shimmer সাধারণ UI নিয়মে।

## `functions/src/gps.ts`
```ts
import {onCall, HttpsError, CallableRequest} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";
import {getFirestore, Timestamp} from "firebase-admin/firestore";
import {createCipheriv, createDecipheriv, randomBytes} from "node:crypto";
import {normalizeItems} from "./normalize"; // ধাপ ০-এর আসল response দেখে লিখবে

const BASE = "https://gps.autofastgps.com";
const KEY = defineSecret("GPS_SESSION_KEY"); // 32 byte, base64
const opts = {secrets: [KEY]};
type Jar = Map<string, string>;

async function call(jar: Jar, url: string, init: RequestInit = {}) {
  const headers = new Headers(init.headers);
  headers.set("Cookie", [...jar].map(([k, v]) => `${k}=${v}`).join("; "));
  const res = await fetch(new URL(url, BASE), {
    ...init, headers, redirect: "manual", signal: AbortSignal.timeout(15000),
  });
  for (const c of res.headers.getSetCookie()) {
    const pair = c.split(";")[0];
    const i = pair.indexOf("=");
    jar.set(pair.slice(0, i), pair.slice(i + 1));
  }
  return res;
}

async function items(jar: Jar): Promise<unknown> {
  const res = await call(jar, "/objects/items_json",
    {headers: {"X-Requested-With": "XMLHttpRequest"}});
  const type = res.headers.get("content-type") ?? "";
  if (res.status !== 200 || !type.includes("json")) {
    throw new HttpsError("unauthenticated", "GPS-এ আবার লগইন করুন");
  }
  return res.json();
}

async function webLogin(email: string, password: string): Promise<Jar> {
  const jar: Jar = new Map();
  const html = await (await call(jar, "/authentication/create")).text();
  const token = html.match(/name="_token"[^>]*value="([^"]+)"/)?.[1];
  const action = html.match(/<form[^>]*action="([^"]+)"/)?.[1];
  if (!token || !action || new URL(action, BASE).origin !== BASE) {
    throw new HttpsError("unavailable", "GPS লগইন পেজ বদলে গেছে");
  }
  await call(jar, action, {
    method: "POST",
    body: new URLSearchParams({_token: token, email, password}),
  });
  await items(jar); // status 200 নয়, data পাওয়া গেলেই login সফল
  return jar;
}

function seal(text: string): string {
  const iv = randomBytes(12);
  const c = createCipheriv("aes-256-gcm", Buffer.from(KEY.value(), "base64"), iv);
  const data = Buffer.concat([c.update(text, "utf8"), c.final()]);
  return Buffer.concat([iv, c.getAuthTag(), data]).toString("base64");
}

function open(sealed: string): string {
  const b = Buffer.from(sealed, "base64");
  const d = createDecipheriv("aes-256-gcm",
    Buffer.from(KEY.value(), "base64"), b.subarray(0, 12));
  d.setAuthTag(b.subarray(12, 28));
  return Buffer.concat([d.update(b.subarray(28)), d.final()]).toString("utf8");
}

/** login, block ও মেয়াদ যাচাই করে user-এর active deviceId দেয় */
async function access(req: CallableRequest) {
  const uid = req.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "লগইন করুন");
  const db = getFirestore();
  const user = await db.doc(`users/${uid}`).get();
  if (!user.exists || user.get("blocked")) {
    throw new HttpsError("permission-denied", "Admin-এর সাথে যোগাযোগ করুন");
  }
  const apps = await db.collection("applications").where("uid", "==", uid)
    .where("type", "==", "gps").where("status", "==", "active")
    .where("expiresAt", ">", Timestamp.now()).get();
  if (apps.empty) {
    throw new HttpsError("permission-denied", "GPS-এর মেয়াদ শেষ");
  }
  return {uid, db, ids: new Set(apps.docs.map((a) => String(a.get("deviceId"))))};
}

export const gpsLogin = onCall(opts, async (req) => {
  const {uid, db} = await access(req);
  const email = String(req.data?.email ?? "").trim();
  const password = String(req.data?.password ?? "");
  const assigned = (await db.doc(`gps_credentials/${uid}`).get()).get("username");
  const lockRef = db.doc(`secrets/${uid}`);

  // চেষ্টা আগে গোনা হয়, যাতে একসাথে অনেক request lock এড়াতে না পারে
  await db.runTransaction(async (t) => {
    const s = await t.get(lockRef);
    const until = s.get("gpsLockUntil") as Timestamp | undefined;
    if (until && until.toMillis() > Date.now()) {
      throw new HttpsError("resource-exhausted", "১০ মিনিট পরে চেষ্টা করুন");
    }
    const n = (s.get("gpsAttempts") ?? 0) + 1;
    t.set(lockRef, {
      gpsAttempts: n >= 5 ? 0 : n,
      gpsLockUntil: n >= 5 ? Timestamp.fromMillis(Date.now() + 600000) : null,
    }, {merge: true});
  });

  if (!assigned || email !== assigned) {
    throw new HttpsError("permission-denied", "Username বা Password ভুল");
  }
  const jar = await webLogin(email, password);
  await lockRef.set({gpsAttempts: 0, gpsLockUntil: null}, {merge: true});
  await db.doc(`gps_sessions/${uid}`)
    .set({cookie: seal(JSON.stringify([...jar]))});
  return {ok: true};
});

export const gpsObjects = onCall(opts, async (req) => {
  const {uid, db, ids} = await access(req);
  const ref = db.doc(`gps_sessions/${uid}`);
  const saved = (await ref.get()).get("cookie");
  if (!saved) throw new HttpsError("unauthenticated", "GPS-এ লগইন করুন");
  const jar: Jar = new Map(JSON.parse(open(saved)));
  const raw = await items(jar);
  await ref.set({cookie: seal(JSON.stringify([...jar]))});
  return {devices: normalizeItems(raw).filter((d) => ids.has(d.id))};
});
```

## `gps_service.dart`
```dart
import 'package:cloud_functions/cloud_functions.dart';

class GpsService {
  GpsService(this._functions);
  final FirebaseFunctions _functions;

  Future<void> login(String email, String password) async {
    await _functions
        .httpsCallable('gpsLogin')
        .call({'email': email, 'password': password});
  }

  Future<List<Map<String, dynamic>>> fetchDevices() async {
    final result = await _functions.httpsCallable('gpsObjects').call();
    final list = (result.data as Map)['devices'] as List;
    return list.map((d) => Map<String, dynamic>.from(d as Map)).toList();
  }
}
```

## `custom_dashboard.dart`
```dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'gps_service.dart';

class CustomDashboard extends StatefulWidget {
  const CustomDashboard(
      {super.key, required this.service, required this.onHistory});
  final GpsService service;
  final void Function(String deviceId) onHistory;

  @override
  State<CustomDashboard> createState() => _CustomDashboardState();
}

class _CustomDashboardState extends State<CustomDashboard>
    with WidgetsBindingObserver {
  static const _filters = {
    'all': ('All', Color(0xFF0A6CFF)),
    'move': ('Move', Color(0xFF16A34A)),
    'idle': ('Idle', Color(0xFFFFB800)),
    'stop': ('Stop', Colors.orange),
    'offline': ('Offline', Colors.grey),
    'inactive': ('Inactive', Color(0xFFE53935)),
    'never': ('Never connected', Colors.black),
  };

  List<Map<String, dynamic>>? _devices;
  String _filter = 'all';
  String? _error;
  bool _busy = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  void _start() {
    _timer?.cancel();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    state == AppLifecycleState.resumed ? _start() : _timer?.cancel();
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    try {
      final devices = await widget.service.fetchDevices();
      if (mounted) {
        setState(() {
          _devices = devices;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'সংযোগ নেই, আবার চেষ্টা করুন');
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  List<Map<String, dynamic>> _matching(String key) => (_devices ?? [])
      .where((d) => key == 'all' || d['status'] == key)
      .toList();

  @override
  Widget build(BuildContext context) {
    final devices = _devices;
    if (devices == null) {
      return Center(
        child: _error == null
            ? const CircularProgressIndicator()
            : TextButton(onPressed: _load, child: Text(_error!)),
      );
    }
    final shown = _matching(_filter);
    return Column(
      children: [
        if (_error != null) Text('$_error (পুরনো তথ্য দেখানো হচ্ছে)'),
        Wrap(
          spacing: 8,
          children: [
            for (final f in _filters.entries)
              ChoiceChip(
                avatar: CircleAvatar(backgroundColor: f.value.$2),
                label: Text('${f.value.$1} ${_matching(f.key).length}'),
                selected: _filter == f.key,
                onSelected: (_) => setState(() => _filter = f.key),
              ),
          ],
        ),
        Expanded(
          child: shown.isEmpty
              ? const Center(child: Text('কোনো তথ্য নেই'))
              : ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final d = shown[i];
                    return ListTile(
                      leading: const Icon(Icons.directions_car),
                      title: Text('${d['name']}'),
                      subtitle: Text(d['speed'] == null
                          ? '${d['status']}'
                          : '${d['status']} | ${d['speed']} kph'),
                      trailing: IconButton(
                        icon: const Icon(Icons.history),
                        onPressed: () => widget.onHistory('${d['id']}'),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
```
