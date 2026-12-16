/// Shared constants and formats for NogorCar.
library;

final RegExp mobileRe = RegExp(r'^01\d{9}$');
final RegExp txnRe = RegExp(r'^[A-Za-z0-9]{6,20}$');
final RegExp chassisRe = RegExp(r'^[A-Za-z0-9]{6,}$');

const List<String> kProfessions = [
  'Student',
  'Business',
  'Service',
  'Driver',
  'Other',
];

const String kReferralBaseUrl = 'https://nogorcar.web.app/';

/// Web Push VAPID key, supplied at build time:
///   flutter run --dart-define=FCM_VAPID_KEY=....
/// (Firebase console → Project settings → Cloud Messaging → Web Push certificates)
const String kWebVapidKey = String.fromEnvironment('FCM_VAPID_KEY');
const String kSupabaseUrl = String.fromEnvironment('SUPABASE_URL');
const String kSupabasePublishableKey = String.fromEnvironment('SUPABASE_ANON_KEY');

const String kFunctionsRegion = 'us-central1';

/// Fallback tile URL when config/public.tileUrl is empty.
const String kDefaultTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

const Map<String, String> kStatusBn = {
  'pending': 'Pending',
  'paid': 'Paid',
  'processing': 'Processing',
  'approved': 'Approved',
  'active': 'Active',
  'expired': 'Expired',
  'rejected': 'Rejected',
  'done': 'Done',
  'notfound': 'Not Found',
  'confirmed': 'Confirmed',
};

const List<String> kBnMonths = [
  'জানুয়ারি',
  'ফেব্রুয়ারি',
  'মার্চ',
  'এপ্রিল',
  'মে',
  'জুন',
  'জুলাই',
  'আগস্ট',
  'সেপ্টেম্বর',
  'অক্টোবর',
  'নভেম্বর',
  'ডিসেম্বর',
];

String fmtDateBn(DateTime d) => '${d.day} ${kBnMonths[d.month - 1]} ${d.year}';

String fmtDateTimeBn(DateTime d) {
  final h = d.hour.toString().padLeft(2, '0');
  final m = d.minute.toString().padLeft(2, '0');
  return '${fmtDateBn(d)}, $h:$m';
}

/// Whole Dhaka-calendar days from today until [target] (target_date - today_date).
int dhakaDaysUntil(DateTime target) {
  final nowDhaka = DateTime.now().add(const Duration(hours: 6));
  final tDhaka = target.add(const Duration(hours: 6));
  final today = DateTime(nowDhaka.year, nowDhaka.month, nowDhaka.day);
  final day = DateTime(tDhaka.year, tDhaka.month, tDhaka.day);
  return day.difference(today).inDays;
}

String fmtTaka(dynamic v) {
  if (v == null) return '—';
  final n = v is num ? v : num.tryParse('$v');
  if (n == null) return '৳$v';
  return '৳${n.toInt()}';
}
