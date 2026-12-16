import 'package:supabase_flutter/supabase_flutter.dart';

import 'draft_store.dart';
import 'firestore_service.dart';
import 'notification_service.dart';

/// Authentication: the Edge backend (nogorcar-api) creates/verifies users
/// (lockout, blocked state, referral capture), then the client establishes
/// the Supabase session itself with signInWithPassword. Mobile users map to
/// a synthetic GoTrue email server-side; email users use their real email.
class AuthService {
  AuthService._();

  static SupabaseClient get _client => Supabase.instance.client;

  static String? get currentUid => _client.auth.currentUser?.id;

  static Future<bool> hasAdminClaim(dynamic user) async {
    if (user == null) return false;
    try {
      final uid = (user as dynamic).id ?? (user as dynamic).uid;
      if (uid == null) return false;
      final res = await _client.from('users').select('role').eq('id', uid).maybeSingle();
      return res?['role'] == 'admin';
    } catch (_) {
      return false;
    }
  }

  static String fnError(Object e) {
    if (e is ApiException) return e.message;
    if (e is AuthException) {
      return e.message.isNotEmpty
          ? e.message
          : 'লগইন ব্যর্থ হয়েছে, আবার চেষ্টা করুন';
    }
    return 'কিছু ভুল হয়েছে, আবার চেষ্টা করুন';
  }

  static Future<String> _signInWithFunction(
    String fnName,
    Map<String, dynamic> data,
    String password,
  ) async {
    final res = await FirestoreService.callFn(fnName, data);
    final authEmail = res?['authEmail'] as String?;
    final uid = res?['uid'] as String?;
    if (authEmail == null || uid == null) {
      throw Exception('লগইন টোকেন পাওয়া যায়নি');
    }
    final authRes = await _client.auth.signInWithPassword(
      email: authEmail,
      password: password,
    );
    final user = authRes.user;
    if (user == null) throw Exception('লগইন ব্যর্থ হয়েছে');
    return user.id;
  }

  static Future<String> register({
    required String name,
    required String mobile,
    required String profession,
    required String password,
    String? referralCodeFrom,
    String? referralTag,
  }) {
    return _signInWithFunction('registerUser', {
      'name': name,
      'mobile': mobile,
      'profession': profession,
      'password': password,
      'termsAccepted': true,
      if (referralCodeFrom != null && referralCodeFrom.isNotEmpty)
        'referralCodeFrom': referralCodeFrom,
      if (referralTag != null && referralTag.isNotEmpty)
        'referralTag': referralTag,
    }, password);
  }

  static Future<String> login({
    required String mobile,
    required String password,
  }) {
    return _signInWithFunction('loginUser', {
      'mobile': mobile,
      'password': password,
    }, password);
  }

  /// Login with either a mobile number or an email address as identity.
  static Future<String> loginWithIdentity(
    String identity,
    String password,
  ) {
    return _signInWithFunction('loginUser', {
      'identity': identity,
      'password': password,
    }, password);
  }

  static Future<String> adminLogin({
    required String username,
    required String password,
  }) {
    return _signInWithFunction('adminLogin', {
      'username': username,
      'password': password,
    }, password);
  }

  static Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    await FirestoreService.callFn('changePassword', {
      'oldPassword': oldPassword,
      'newPassword': newPassword,
    });
  }

  static Future<void> updateProfile(Map<String, dynamic> data) async {
    await FirestoreService.callFn('updateMyProfile', data);
  }

  static Future<void> deleteAccount(String password) async {
    final uid = currentUid;
    await FirestoreService.callFn('deleteMyAccount', {'password': password});
    await _client.auth.signOut();
    if (uid != null) await DraftStore.clearAllForUser(uid);
  }

  static Future<void> _unregisterFcm() async {
    final token = NotificationService.token;
    if (token == null) return;
    try {
      await FirestoreService.callFn('unregisterFcmToken', {'token': token});
    } catch (_) {
      // best effort; server prunes dead tokens on push as well
    }
  }

  /// Local sign-out only (session cleared on this device).
  static Future<void> signOutLocal() async {
    try {
      await _client.auth.signOut();
    } catch (_) {
      // ignore
    }
  }

  /// Logout from all devices: unregister FCM, drop the GPS session
  /// server-side, clear local drafts, then sign out.
  static Future<void> logout() async {
    final uid = currentUid;
    await _unregisterFcm();
    try {
      await FirestoreService.callFn('logoutAll');
    } catch (_) {
      // still sign out locally below
    }
    await _client.auth.signOut();
    if (uid != null) await DraftStore.clearAllForUser(uid);
  }

  static Future<void> registerFcmToken(String token) async {
    try {
      await FirestoreService.callFn('registerFcmToken', {'token': token});
    } catch (_) {
      // best effort
    }
  }

  /// True when the signed-in user's profile has the admin flag.
  static Future<bool> isCurrentAdmin() async {
    final uid = currentUid;
    if (uid == null) return false;
    try {
      final row = await _client
          .from('profiles')
          .select('is_admin')
          .eq('id', uid)
          .maybeSingle();
      return row?['is_admin'] == true;
    } catch (_) {
      return false;
    }
  }
}
