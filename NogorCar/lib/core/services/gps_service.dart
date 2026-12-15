import 'firestore_service.dart';

/// Client for the GPS proxy Edge actions (gpsLogin / gpsObjects /
/// gpsProxy). The client only ever calls these whitelisted actions —
/// provider URLs, credentials and session cookies stay server-side.
class GpsService {
  const GpsService();

  factory GpsService.live() => const GpsService();

  Future<void> login(String email, String password) async {
    await ApiService.callFn('gpsLogin', {
      'email': email,
      'password': password,
    });
  }

  Future<List<Map<String, dynamic>>> fetchDevices() async {
    final data = await ApiService.callFn('gpsObjects');
    final list = (data?['devices'] as List?) ?? const [];
    return list.map((d) => Map<String, dynamic>.from(d as Map)).toList();
  }

  /// gpsProxy dispatcher: {action, params} -> whitelisted provider actions.
  Future<Map<String, dynamic>> proxy(
    String action, [
    Map<String, dynamic> params = const {},
  ]) async {
    final data = await ApiService.callFn('gpsProxy', {
      'action': action,
      'params': params,
    });
    return data ?? {};
  }

  static List<Map<String, dynamic>> rows(dynamic v) {
    if (v is List) {
      return v
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  Future<Map<String, dynamic>> dashboard(String deviceId) =>
      proxy('dashboard', {'deviceId': deviceId});

  Future<Map<String, dynamic>?> deviceInfo(String deviceId) async {
    final r = await proxy('deviceInfo', {'deviceId': deviceId});
    final d = r['device'];
    return d is Map ? Map<String, dynamic>.from(d) : null;
  }

  Future<List<Map<String, dynamic>>> historyPoints(
    String deviceId,
    DateTime from,
    DateTime to,
  ) async {
    final r = await proxy('history', {
      'deviceId': deviceId,
      'from': from.toIso8601String(),
      'to': to.toIso8601String(),
    });
    return rows(r['points']);
  }

  Future<List<Map<String, dynamic>>> events({
    String? deviceId,
    required DateTime from,
    required DateTime to,
  }) async {
    final r = await proxy('events', {
      'deviceId': ?deviceId,
      'from': from.toIso8601String(),
      'to': to.toIso8601String(),
    });
    return rows(r['events']);
  }

  Future<List<Map<String, dynamic>>> alerts() async =>
      rows((await proxy('alerts'))['alerts']);

  Future<List<Map<String, dynamic>>> sensors(String deviceId) async =>
      rows((await proxy('sensors', {'deviceId': deviceId}))['sensors']);

  Future<List<Map<String, dynamic>>> services(String deviceId) async =>
      rows((await proxy('services', {'deviceId': deviceId}))['services']);

  Future<List<Map<String, dynamic>>> drivers() async =>
      rows((await proxy('drivers'))['drivers']);

  Future<List<Map<String, dynamic>>> groups() async =>
      rows((await proxy('groups'))['groups']);

  Future<List<Map<String, dynamic>>> reportTypes() async =>
      rows((await proxy('reportTypes'))['types']);

  Future<List<Map<String, dynamic>>> reports({
    String? type,
    DateTime? from,
    DateTime? to,
  }) async {
    final r = await proxy('reports', {
      'type': ?type,
      if (from != null) 'from': from.toIso8601String(),
      if (to != null) 'to': to.toIso8601String(),
    });
    return rows(r['reports']);
  }

  Future<List<Map<String, dynamic>>> generateReport({
    String? type,
    String? deviceId,
    DateTime? from,
    DateTime? to,
  }) async {
    final r = await proxy('generateReport', {
      'type': ?type,
      'deviceId': ?deviceId,
      if (from != null) 'from': from.toIso8601String(),
      if (to != null) 'to': to.toIso8601String(),
    });
    return rows(r['result']);
  }

  Future<List<Map<String, dynamic>>> sharingList() async =>
      rows((await proxy('sharingList'))['sharing']);

  /// Returns the provider's share result map (may contain the link).
  Future<Map<String, dynamic>?> createShare(String deviceId, int hours) async {
    final r = await proxy('createShare', {
      'deviceId': deviceId,
      'hours': hours,
    });
    final res = r['result'];
    return res is Map ? Map<String, dynamic>.from(res) : null;
  }

  Future<String?> addressOf(double lat, double lng) async {
    final r = await proxy('address', {'lat': lat, 'lng': lng});
    final a = r['address'];
    return a is String && a.isNotEmpty ? a : null;
  }

  Future<Map<String, dynamic>?> pointOf(String query) async {
    final r = await proxy('point', {'q': query});
    return r['lat'] == null ? null : r;
  }

  /// Sends an engine command. Returns {sent, confirmed}.
  Future<Map<String, dynamic>> sendCommand(String deviceId, String command) =>
      proxy('sendCommand', {'deviceId': deviceId, 'command': command});
}

String gpsFnError(Object e) {
  if (e is ApiException) {
    return e.message.isNotEmpty
        ? e.message
        : 'GPS সেবায় সমস্যা হয়েছে, আবার চেষ্টা করুন';
  }
  return 'সংযোগে সমস্যা হয়েছে, আবার চেষ্টা করুন';
}

bool gpsIsUnauthenticated(Object e) =>
    e is ApiException && e.code == 'unauthenticated';
