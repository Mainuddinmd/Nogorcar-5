import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_model.dart';
import 'core/constants.dart';
import 'core/services/auth_service.dart';
import 'core/services/firestore_service.dart';
import 'core/services/notification_service.dart';
import 'core/theme.dart';
import 'core/widgets.dart';
import 'features/admin/admin_login_screen.dart';
import 'features/admin/admin_panel_screen.dart';
import 'features/applications/apply_forms.dart';
import 'features/applications/my_applications_screen.dart';
import 'features/auth/auth_popups.dart';
import 'features/gps/live_map_screen.dart';
import 'features/home/home_screen.dart';
import 'features/profile/profile_screen.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Backend is Supabase (Auth + Postgres + Edge Functions). Firebase is
  // initialized best-effort only for FCM push; the app runs without it.
  var backendReady = true;
  try {
    await Supabase.initialize(
      url: kSupabaseUrl,
      publishableKey: kSupabasePublishableKey,
    );
  } catch (e) {
    backendReady = false;
    debugPrint('Supabase init failed: $e');
  }

  var firebaseReady = true;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    firebaseReady = false;
    debugPrint('Firebase init failed (push disabled): $e');
  }

  if (firebaseReady) {
    await NotificationService.init();
  }

  // Web-First referral capture: ?ref=<code>&tag=gps|auction
  String? refCode;
  String? refTag;
  if (kIsWeb) {
    final params = Uri.base.queryParameters;
    refCode = params['ref'];
    refTag = params['tag'];
    if (refCode != null && refCode.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('nc_ref_code', refCode);
      if (refTag != null && refTag.isNotEmpty) {
        await prefs.setString('nc_ref_tag', refTag);
      }
    }
  }

  runApp(
    MainApp(backendReady: backendReady, refCode: refCode, refTag: refTag),
  );
}

class MainApp extends StatefulWidget {
  const MainApp({
    super.key,
    required this.backendReady,
    this.refCode,
    this.refTag,
  });

  final bool backendReady;
  final String? refCode;
  final String? refTag;

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends State<MainApp> {
  final AppModel _model = AppModel();
  StreamSubscription<Map<String, dynamic>>? _configSub;
  StreamSubscription<Map<String, dynamic>?>? _userSub;
  StreamSubscription<List<Map<String, dynamic>>>? _noticesSub;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    if (widget.refCode != null && widget.refCode!.isNotEmpty) {
      _model.setReferralCapture(code: widget.refCode, tag: widget.refTag);
    } else {
      _restoreReferralCapture();
    }

    if (!widget.backendReady) {
      _model.setAuthReady();
      return;
    }
    _listenConfig();
    _listenAuth();
  }

  Future<void> _restoreReferralCapture() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = prefs.getString('nc_ref_code');
      if (code != null && code.isNotEmpty) {
        _model.setReferralCapture(
          code: code,
          tag: prefs.getString('nc_ref_tag'),
        );
      }
    } catch (_) {
      // best effort
    }
  }

  void _listenConfig() {
    FirestoreService.loadCachedConfig().then((cached) {
      if (cached != null) _model.setHomeConfig(cached);
    }).catchError((_) {});
    _configSub = FirestoreService.configStream().listen(
      (cfg) {
        _model.setHomeConfig(cfg);
        FirestoreService.cacheConfig(cfg).catchError((_) {});
      },
      onError: (Object e) {
        _model.setHomeConfig(_model.homeConfig, error: '$e');
      },
    );
  }

  void _listenAuth() {
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((
      data,
    ) async {
      await _userSub?.cancel();
      _userSub = null;
      await _noticesSub?.cancel();
      _noticesSub = null;

      final user = data.session?.user;
      if (user == null) {
        _model.clearSession();
        _model.setAuthReady();
        return;
      }

      final uid = user.id;
      final isAdmin = await AuthService.isCurrentAdmin();

      _userSub = FirestoreService.userStream(uid).listen(
        (profile) {
          if (profile != null && profile['blocked'] == true && !isAdmin) {
            // Blocked user: sign out locally (server enforces too).
            AuthService.signOutLocal();
            _model.clearSession();
            _model.setAuthReady();
            return;
          }
          _model.setSession(sessionUid: uid, data: profile, admin: isAdmin);
          _model.setAuthReady();
        },
        onError: (Object _) {
          _model.setSession(sessionUid: uid, data: null, admin: isAdmin);
          _model.setAuthReady();
        },
      );

      _noticesSub = FirestoreService.noticesStream(uid).listen(
        (list) => _model.setUnread(
          FirestoreService.unreadCountOf(list, uid),
        ),
        onError: (Object _) {},
      );
    });
  }

  @override
  void dispose() {
    _configSub?.cancel();
    _userSub?.cancel();
    _noticesSub?.cancel();
    _authSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppModel>.value(
      value: _model,
      child: MaterialApp(
        title: 'NogorCar',
        debugShowCheckedModeBanner: false,
        theme: buildNogorTheme(),
        home: _RootShell(backendReady: widget.backendReady),
      ),
    );
  }
}

class _RootShell extends StatelessWidget {
  const _RootShell({required this.backendReady});

  final bool backendReady;

  String _navKeyFor(AppRoute route) {
    switch (route) {
      case AppRoute.home:
      case AppRoute.gpsApplyForm:
      case AppRoute.auctionForm:
        return 'home';
      case AppRoute.gpsLiveMap:
      case AppRoute.gpsDashboard:
        return 'gps';
      case AppRoute.myApplications:
        return 'applications';
      case AppRoute.adminPanel:
      case AppRoute.adminLogin:
        return 'admin';
      case AppRoute.profile:
      case AppRoute.myAccount:
      case AppRoute.notices:
        return 'profile';
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();

    if (!backendReady) {
      return const Scaffold(
        body: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'সার্ভার কনফিগার করা হয়নি',
          subtitle: 'Supabase সেটআপ সম্পন্ন করে অ্যাপটি আবার শুরু করুন।',
        ),
      );
    }

    if (!model.authReady) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    Widget body;
    switch (model.currentRoute) {
      case AppRoute.home:
        body = const HomeScreen();
      case AppRoute.myApplications:
        body = const MyApplicationsScreen();
      case AppRoute.gpsApplyForm:
        body = const GpsApplyFormScreen();
      case AppRoute.auctionForm:
        body = const AuctionFormScreen();
      case AppRoute.gpsLiveMap:
        body = const LiveMapScreen();
      case AppRoute.gpsDashboard:
        body = const LiveMapScreen(initialView: 'dashboard');
      case AppRoute.profile:
        body = const ProfileMenuScreen();
      case AppRoute.myAccount:
        body = const MyAccountScreen();
      case AppRoute.notices:
        body = const NoticesScreen();
      case AppRoute.adminLogin:
        body = const AdminLoginScreen();
      case AppRoute.adminPanel:
        body = const AdminPanelScreen();
    }

    Future<void> openGps() async {
      if (!model.isLoggedIn) {
        model.pendingAction = PendingAction.goGps;
        await showRegistrationPopup(context, model: model);
      } else {
        model.go(AppRoute.gpsLiveMap);
      }
    }

    Future<void> openProfile() async {
      if (!model.isLoggedIn) {
        await showLoginPopup(context, model: model);
        if (model.isLoggedIn) model.go(AppRoute.profile);
      } else {
        model.go(AppRoute.profile);
      }
    }

    void handleNav(String key) {
      switch (key) {
        case 'home':
          model.go(AppRoute.home);
        case 'gps':
          openGps();
        case 'applications':
          model.go(AppRoute.myApplications);
        case 'admin':
          model.go(AppRoute.adminPanel);
        case 'profile':
          openProfile();
      }
    }

    final isMobile = MediaQuery.sizeOf(context).width < 600;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (model.handleBack()) return;
        if (model.currentRoute != AppRoute.home) {
          model.go(AppRoute.home);
          return;
        }
        SystemNavigator.pop();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              if (!isMobile)
                NogorTopBar(
                  isLoggedIn: model.isLoggedIn,
                  isAdmin: model.isAdmin,
                  unreadCount: model.unreadCount,
                  onHome: () => model.go(AppRoute.home),
                  onProfile: openProfile,
                  onGps: openGps,
                  onApplications: () => model.go(AppRoute.myApplications),
                  onAdmin: () => model.go(AppRoute.adminPanel),
                ),
              Expanded(child: body),
              if (isMobile)
                NogorBottomNav(
                  current: _navKeyFor(model.currentRoute),
                  isLoggedIn: model.isLoggedIn,
                  isAdmin: model.isAdmin,
                  unreadCount: model.unreadCount,
                  onTap: handleNav,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
