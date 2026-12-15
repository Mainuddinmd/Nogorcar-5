import 'package:flutter/foundation.dart';

enum AppRoute {
  home,
  myApplications,
  gpsApplyForm,
  auctionForm,
  gpsLiveMap,
  gpsDashboard,
  profile,
  myAccount,
  notices,
  adminLogin,
  adminPanel,
}

/// Work the guest asked for before logging in/ registering.
enum PendingAction { none, gpsApply, auctionApply, goGps }

class AppModel extends ChangeNotifier {
  AppRoute currentRoute = AppRoute.home;

  String? uid;
  Map<String, dynamic>? userData;
  bool isAdmin = false;
  bool authReady = false;

  /// Last known config/public (live from Firestore, cached on disk).
  Map<String, dynamic>? homeConfig;
  String? configError;

  /// Referral captured from the Web-First link (?ref=&tag=).
  String? referralCodeFrom;
  String? referralTag;

  PendingAction pendingAction = PendingAction.none;

  int unreadCount = 0;

  final List<bool Function()> _backHandlers = [];

  bool get isLoggedIn => uid != null;
  String? get userName => userData?['name'] as String?;
  String? get userMobile => userData?['mobile'] as String?;
  String? get referralCode => userData?['referralCode'] as String?;

  void go(AppRoute route) {
    if (currentRoute == route) return;
    currentRoute = route;
    notifyListeners();
  }

  void goHome() => go(AppRoute.home);

  void setSession({
    required String sessionUid,
    required Map<String, dynamic>? data,
    required bool admin,
  }) {
    uid = sessionUid;
    userData = data;
    isAdmin = admin;
    notifyListeners();
  }

  void clearSession() {
    uid = null;
    userData = null;
    isAdmin = false;
    unreadCount = 0;
    pendingAction = PendingAction.none;
    notifyListeners();
  }

  void setAuthReady() {
    authReady = true;
    notifyListeners();
  }

  void setHomeConfig(Map<String, dynamic>? config, {String? error}) {
    homeConfig = config;
    configError = error;
    notifyListeners();
  }

  void setUnread(int count) {
    if (unreadCount == count) return;
    unreadCount = count;
    notifyListeners();
  }

  void setReferralCapture({String? code, String? tag}) {
    referralCodeFrom = code;
    referralTag = tag;
  }

  // ---- Central back handling: panel first, then route to Home. ----
  void pushBackHandler(bool Function() handler) {
    if (!_backHandlers.contains(handler)) _backHandlers.add(handler);
  }

  void popBackHandler(bool Function() handler) {
    _backHandlers.remove(handler);
  }

  /// Returns true when a registered handler consumed the back press.
  bool handleBack() {
    for (var i = _backHandlers.length - 1; i >= 0; i--) {
      if (_backHandlers[i]()) return true;
    }
    return false;
  }
}
