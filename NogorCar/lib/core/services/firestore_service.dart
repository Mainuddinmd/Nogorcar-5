import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../constants.dart';

/// Server error returned by the Supabase Edge backend (nogorcar-api).
/// [code] mirrors the old Firebase callable codes (unauthenticated,
/// permission-denied, failed-precondition, ...) so UI messages stay intact.
class ApiException implements Exception {
  const ApiException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'ApiException($code): $message';
}

/// Supabase-backed data layer (formerly FirestoreService/Firebase).
/// Rows are mapped snake_case → camelCase so every screen keeps working
/// with the exact same map keys as the Firestore version. All writes that
/// contain business logic go through the nogorcar-api Edge Function
/// ([callFn]); direct table access is read/stream + read_by/seen_by appends.
class ApiService {
  ApiService._();

  static SupabaseClient get client => Supabase.instance.client;
  static FirebaseFirestore get db => FirebaseFirestore.instance;

  /// Call a nogorcar-api action and return its data map (server writes only).
  static Future<Map<String, dynamic>?> callFn(
    String name, [
    Map<String, dynamic> data = const {},
  ]) async {
    final session = client.auth.currentSession;
    final res = await http.post(
      Uri.parse('$kSupabaseUrl/functions/v1/nogorcar-api'),
      headers: {
        'Content-Type': 'application/json',
        'apikey': kSupabasePublishableKey,
        if (session != null)
          'Authorization': 'Bearer ${session.accessToken}',
      },
      body: jsonEncode({'action': name, 'params': data}),
    );
    Map<String, dynamic> body = {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) body = Map<String, dynamic>.from(decoded);
    } catch (_) {
      // fall through to the generic error below
    }
    if (res.statusCode >= 200 && res.statusCode < 300 && body['ok'] == true) {
      final d = body['data'];
      if (d is Map) return Map<String, dynamic>.from(d);
      return null;
    }
    final err = body['error'];
    if (err is Map) {
      throw ApiException(
        '${err['code'] ?? 'unavailable'}',
        '${err['message'] ?? 'কিছু ভুল হয়েছে, আবার চেষ্টা করুন'}',
      );
    }
    throw ApiException('unavailable', 'সার্ভারে সংযোগ করা যায়নি (${res.statusCode})');
  }

  // -------------------------------------------------------------------------
  // Row mapping (Postgres snake_case → app camelCase)
  // -------------------------------------------------------------------------

  static String _camelKey(String key) {
    final parts = key.split('_');
    if (parts.length == 1) return key;
    final buf = StringBuffer(parts.first);
    for (final p in parts.skip(1)) {
      if (p.isEmpty) continue;
      buf.write(p[0].toUpperCase());
      buf.write(p.substring(1));
    }
    return buf.toString();
  }

  static Map<String, dynamic> mapRow(Map<String, dynamic> row) {
    final out = <String, dynamic>{};
    row.forEach((k, v) {
      out[_camelKey(k)] = v;
    });
    return out;
  }

  /// Legacy helper: mapped row guaranteed to carry an 'id' key.
  static Map<String, dynamic> withId(dynamic row) {
    if (row is Map<String, dynamic>) {
      final mapped = mapRow(row);
      mapped['id'] ??= row['id'] ?? row['uid'];
      return mapped;
    }
    return <String, dynamic>{};
  }

  static DateTime? tsToDate(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    if (v is String) return DateTime.tryParse(v);
    if (v is num) {
      final ms = v > 1e12 ? v.toInt() : (v * 1000).toInt();
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    return null;
  }

  static DateTime _createdAtOf(Map<String, dynamic> m) =>
      tsToDate(m['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);

  static List<Map<String, dynamic>> _sorted(
    List<Map<String, dynamic>> rows,
    String key, {
    bool descending = true,
    String? tieKey,
  }) {
    final list = [...rows];
    list.sort((a, b) {
      final da = tsToDate(a[key]) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final db = tsToDate(b[key]) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final c = descending ? db.compareTo(da) : da.compareTo(db);
      if (c != 0) return c;
      if (tieKey != null) {
        final ta = tsToDate(a[tieKey]) ?? DateTime.fromMillisecondsSinceEpoch(0);
        final tb = tsToDate(b[tieKey]) ?? DateTime.fromMillisecondsSinceEpoch(0);
        return descending ? tb.compareTo(ta) : ta.compareTo(tb);
      }
      return 0;
    });
    return list;
  }

  static Stream<List<Map<String, dynamic>>> _tableStream(
    String table, {
    String primaryKey = 'id',
    Map<String, Object?> filters = const {},
  }) {
    var builder = client.from(table).stream(primaryKey: [primaryKey]);
    for (final e in filters.entries) {
      builder = builder.eq(e.key, e.value as Object);
    }
    return builder.map((rows) => rows.map(mapRow).toList());
  }

  // -------------------------------------------------------------------------
  // config/public: live stream + last-config cache for offline display
  // -------------------------------------------------------------------------

  static Stream<Map<String, dynamic>> configStream() => client
      .from('config_public')
      .stream(primaryKey: ['id'])
      .eq('id', 'public')
      .map((rows) {
        if (rows.isEmpty) return <String, dynamic>{};
        final data = rows.first['data'];
        if (data is Map) return Map<String, dynamic>.from(data);
        return <String, dynamic>{};
      });

  static Stream<Map<String, dynamic>?> privateConfigStream() => client
      .from('config_private')
      .stream(primaryKey: ['id'])
      .eq('id', 'private')
      .map((rows) {
        if (rows.isEmpty) return null;
        final data = rows.first['data'];
        if (data is Map) return Map<String, dynamic>.from(data);
        return <String, dynamic>{};
      });

  /// One-shot fetch of the public config (pull-to-refresh).
  static Future<Map<String, dynamic>> fetchConfig() async {
    final row = await client
        .from('config_public')
        .select('data')
        .eq('id', 'public')
        .maybeSingle();
    final data = row?['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return <String, dynamic>{};
  }

  static const String _cacheKey = 'nc_config_public';

  static const List<String> _cacheableKeys = [
    'sliderImages',
    'adminText',
    'gpsPrice',
    'gpsBkash',
    'auctionPrice',
    'auctionBkash',
    'whatsapp',
    'shareMessage',
    'termsUrl',
    'privacyUrl',
    'tileUrl',
    'gpsTools',
  ];

  static Future<void> cacheConfig(Map<String, dynamic> config) async {
    final keep = <String, dynamic>{};
    for (final k in _cacheableKeys) {
      if (config.containsKey(k)) keep[k] = config[k];
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(keep));
  }

  static Future<Map<String, dynamic>?> loadCachedConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // ignore corrupted cache
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // Applications / credentials / user
  // -------------------------------------------------------------------------

  static Stream<List<Map<String, dynamic>>> myApplicationsStream(String uid) =>
      _tableStream(
        'applications',
        filters: {'uid': uid},
      ).map((rows) => _sorted(rows, 'submittedAt'));

  static Stream<List<Map<String, dynamic>>> activeGpsStream(String uid) =>
      _tableStream(
        'applications',
        filters: {'uid': uid, 'type': 'gps', 'status': 'active'},
      );

  static Stream<List<Map<String, dynamic>>> applicationsByTypeStream(
    String type,
  ) => _tableStream(
    'applications',
    filters: {'type': type},
  ).map((rows) => _sorted(rows, 'submittedAt').take(100).toList());

  static Stream<List<Map<String, dynamic>>> applicationsByStatusStream(
    String status,
  ) => _tableStream(
    'applications',
    filters: {'status': status},
  ).map(
    (rows) => _sorted(rows, 'expiresAt', descending: false)
        .where((a) => a['type'] == 'gps')
        .take(200)
        .toList(),
  );

  static Stream<Map<String, dynamic>?> userStream(String uid) => _tableStream(
    'profiles',
    filters: {'id': uid},
  ).map((rows) => rows.isEmpty ? null : rows.first);

  static Stream<Map<String, dynamic>?> gpsCredentialsStream(String uid) =>
      _tableStream(
        'gps_credentials',
        primaryKey: 'uid',
        filters: {'uid': uid},
      ).map((rows) => rows.isEmpty ? null : rows.first);

  static Stream<List<Map<String, dynamic>>> allReferralsStream() =>
      _tableStream('referrals').map(
        (rows) => _sorted(rows, 'createdAt').take(200).toList(),
      );

  static Stream<List<Map<String, dynamic>>> myReferralsStream(String uid) =>
      _tableStream(
        'referrals',
        filters: {'referrer_uid': uid},
      ).map((rows) => _sorted(rows, 'createdAt'));

  static Stream<List<Map<String, dynamic>>> allUsersStream() =>
      _tableStream('profiles').map(
        (rows) => _sorted(rows, 'joinDate').take(200).toList(),
      );

  static Stream<List<Map<String, dynamic>>> allPopupsStream() =>
      _tableStream('popups').map(
        (rows) => _sorted(rows, 'createdAt').take(20).toList(),
      );

  static Stream<List<Map<String, dynamic>>> allNoticesStream() =>
      _tableStream('notices').map(
        (rows) => _sorted(rows, 'createdAt').take(20).toList(),
      );

  static Future<Map<String, dynamic>?> getDoc(String path) async {
    final slash = path.indexOf('/');
    if (slash < 0) return null;
    final collection = path.substring(0, slash);
    final id = path.substring(slash + 1);
    const tableByCollection = {
      'users': ('profiles', 'id'),
      'gps_credentials': ('gps_credentials', 'uid'),
      'applications': ('applications', 'id'),
      'referrals': ('referrals', 'id'),
      'notices': ('notices', 'id'),
      'popups': ('popups', 'id'),
    };
    final spec = tableByCollection[collection];
    if (spec == null) return null;
    final row = await client
        .from(spec.$1)
        .select()
        .eq(spec.$2, id)
        .maybeSingle();
    if (row == null) return null;
    final mapped = mapRow(row);
    mapped['id'] ??= row['id'] ?? row['uid'];
    return mapped;
  }

  // -------------------------------------------------------------------------
  // Notices (own + broadcast merged) & popups
  // -------------------------------------------------------------------------

  static Stream<List<Map<String, dynamic>>> noticesStream(String uid) {
    late StreamController<List<Map<String, dynamic>>> controller;
    var mine = <Map<String, dynamic>>[];
    var broadcast = <Map<String, dynamic>>[];
    StreamSubscription<List<Map<String, dynamic>>>? subMine;
    StreamSubscription<List<Map<String, dynamic>>>? subBroadcast;

    void emit() {
      final merged = [...mine, ...broadcast];
      final seen = <String>{};
      merged.retainWhere((n) => seen.add('${n['id']}'));
      merged.sort((a, b) => _createdAtOf(b).compareTo(_createdAtOf(a)));
      if (!controller.isClosed) controller.add(merged.take(60).toList());
    }

    controller = StreamController<List<Map<String, dynamic>>>(
      onListen: () {
        subMine = _tableStream(
            'notices',
            filters: {'uid': uid},
          )
            .listen(
          (rows) {
            mine = rows;
            emit();
          },
          onError: (Object e, StackTrace st) {
            if (!controller.isClosed) controller.addError(e, st);
          },
        );
        subBroadcast = _tableStream(
            'notices',
            filters: {'uid': 'broadcast'},
          )
            .listen(
          (rows) {
            broadcast = rows;
            emit();
          },
          onError: (Object e, StackTrace st) {
            if (!controller.isClosed) controller.addError(e, st);
          },
        );
      },
      onCancel: () async {
        await subMine?.cancel();
        await subBroadcast?.cancel();
      },
    );
    return controller.stream;
  }

  static int unreadCountOf(List<Map<String, dynamic>> notices, String uid) {
    return notices.where((n) {
      final readBy = (n['readBy'] as List?) ?? const [];
      return !readBy.contains(uid);
    }).length;
  }

  static Future<void> markNoticeRead(String id, String uid) async {
    final row = await client
        .from('notices')
        .select('read_by')
        .eq('id', id)
        .maybeSingle();
    final current = <String>[
      ...((row?['read_by'] as List?)?.map((e) => '$e') ?? const <String>[]),
    ];
    if (current.contains(uid)) return;
    current.add(uid);
    await client.from('notices').update({'read_by': current}).eq('id', id);
  }

  /// Latest unseen popup targeting everyone or this user (once per version).
  static Future<Map<String, dynamic>?> fetchUnseenPopup(String uid) async {
    final rows = await client
        .from('popups')
        .select()
        .eq('on', true)
        .limit(100);
    Map<String, dynamic>? best;
    var bestVersion = -1;
    for (final row in rows) {
      final d = mapRow(row);
      final target = '${d['target'] ?? 'broadcast'}';
      if (target != 'broadcast' && target != uid) continue;
      final seenBy = (d['seenBy'] as List?) ?? const [];
      if (seenBy.contains(uid)) continue;
      final version = (d['version'] as num?)?.toInt() ?? 1;
      if (version > bestVersion) {
        bestVersion = version;
        best = d;
      }
    }
    return best;
  }

  static Future<void> markPopupSeen(String id, String uid) async {
    final row = await client
        .from('popups')
        .select('seen_by')
        .eq('id', id)
        .maybeSingle();
    final current = <String>[
      ...((row?['seen_by'] as List?)?.map((e) => '$e') ?? const <String>[]),
    ];
    if (current.contains(uid)) return;
    current.add(uid);
    await client.from('popups').update({'seen_by': current}).eq('id', id);
  }

  /// True when the signed-in user has an active GPS subscription.
  static Future<bool> hasActiveGps(String uid) async {
    final rows = await client
        .from('applications')
        .select('id')
        .eq('uid', uid)
        .eq('type', 'gps')
        .eq('status', 'active')
        .limit(1);
    return rows.isNotEmpty;
  }

  // -------------------------------------------------------------------------
  // Cloudinary image upload (admin only): the server signs the request via
  // adminCloudinarySign, the client uploads the bytes directly and keeps
  // the returned secure_url. The API secret never reaches the client.
  // -------------------------------------------------------------------------

  static Future<String> uploadImage(Uint8List bytes, String path) async {
    final folder = path.contains('/')
        ? path.split('/').first
        : 'nogorcar';
    final signed = await callFn('adminCloudinarySign', {'folder': folder});
    if (signed == null) throw Exception('Cloudinary sign failed');
    final cloudName = '${signed['cloudName']}';
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('https://api.cloudinary.com/v1_1/$cloudName/image/upload'),
    )
      ..fields['api_key'] = '${signed['apiKey']}'
      ..fields['timestamp'] = '${signed['timestamp']}'
      ..fields['signature'] = '${signed['signature']}'
      ..fields['folder'] = '${signed['folder']}'
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: 'upload.jpg'),
      );
    final streamed = await request.send();
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200) {
      throw Exception('Cloudinary upload failed (${streamed.statusCode})');
    }
    final secureUrl = (jsonDecode(body) as Map)['secure_url'] as String?;
    if (secureUrl == null) throw Exception('Cloudinary upload failed');
    return secureUrl;
  }
}

/// Legacy name retained so existing screens keep compiling unchanged.
typedef FirestoreService = ApiService;
