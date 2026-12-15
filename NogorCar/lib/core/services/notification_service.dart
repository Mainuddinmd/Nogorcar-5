import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../constants.dart';
import 'auth_service.dart';

/// FCM + local notifications. Push registration happens right after login
/// (prompt step 2 order: unseen popup → permission → pending form).
class NotificationService {
  NotificationService._();

  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  static bool _inited = false;
  static bool _refreshListenerAttached = false;
  static String? _token;

  static String? get token => _token;

  static Future<void> init() async {
    if (_inited) return;
    _inited = true;
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwin = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _local.initialize(
        settings: const InitializationSettings(android: android, iOS: darwin),
      );
      await _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(
            const AndroidNotificationChannel(
              'nogorcar_main',
              'NogorCar',
              description: 'NogorCar সতর্কতা ও রিমাইন্ডার',
              importance: Importance.high,
            ),
          );
    } catch (e) {
      debugPrint('Local notifications init failed: $e');
    }
    try {
      FirebaseMessaging.onMessage.listen((msg) {
        final n = msg.notification;
        if (n != null) {
          showLocal(n.title ?? 'NogorCar', n.body ?? '');
        }
      });
    } catch (e) {
      debugPrint('FCM onMessage setup failed: $e');
    }
  }

  static Future<void> showLocal(String title, String body) async {
    try {
      await _local.show(
        id: DateTime.now().millisecondsSinceEpoch % 100000,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'nogorcar_main',
            'NogorCar',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    } catch (e) {
      debugPrint('showLocal failed: $e');
    }
  }

  /// Ask permission, fetch the FCM token and register it for the signed-in
  /// user. Web needs a VAPID key (--dart-define=FCM_VAPID_KEY=...); without
  /// one the web token call fails soft and in-app notices still work.
  static Future<void> requestPermissionAndRegister() async {
    if (Firebase.apps.isEmpty) return;
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      String? token;
      try {
        token = await messaging.getToken(
          vapidKey: kWebVapidKey.isEmpty ? null : kWebVapidKey,
        );
      } catch (e) {
        debugPrint('FCM token failed (web VAPID?): $e');
      }
      _token = token;
      if (token != null) {
        await AuthService.registerFcmToken(token);
      }
      if (!_refreshListenerAttached) {
        _refreshListenerAttached = true;
        messaging.onTokenRefresh.listen((t) async {
          _token = t;
          await AuthService.registerFcmToken(t);
        });
      }
    } catch (e) {
      debugPrint('Notification permission/register failed: $e');
    }
  }
}
