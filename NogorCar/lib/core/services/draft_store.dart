import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Per-user form drafts (SharedPreferences). Cleared on submit / logout /
/// account delete so another session on the same device never sees them.
class DraftStore {
  DraftStore._();

  static String _key(String uid, String form) => 'draft_${uid}_$form';

  static Future<void> save(
    String uid,
    String form,
    Map<String, String> values,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(uid, form), jsonEncode(values));
  }

  static Future<Map<String, String>> load(String uid, String form) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(uid, form));
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry('$k', '$v'));
      }
    } catch (_) {
      // corrupted draft: ignore
    }
    return {};
  }

  static Future<void> clear(String uid, String form) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(uid, form));
  }

  static Future<void> clearAllForUser(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = 'draft_${uid}_';
    final keys =
        prefs.getKeys().where((k) => k.startsWith(prefix)).toList();
    for (final k in keys) {
      await prefs.remove(k);
    }
  }
}
