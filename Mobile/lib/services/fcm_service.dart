import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';
import 'notification.dart';
import 'preference.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();

  final title = message.notification?.title ??
      message.data['title'] ??
      'MBS Notification';
  final body = message.notification?.body ?? message.data['body'] ?? '';
  final payload = message.data['payload'] ?? message.data['url'] ?? '';

  if (title.isNotEmpty || body.isNotEmpty) {
    await NotificationService.display(
      title: title,
      body: body,
      payload: payload,
      notifType: message.data['type'],
      priority: message.data['priority'],
    );
  }
}

class FCMService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;

  static Future<void> init() async {
    try {
      await Firebase.initializeApp();
      debugPrint('[FCM] Firebase initialized successfully');

      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      // Do not show a permission prompt on app startup. Android permission is
      // requested only after the user explicitly enables notifications.
      await updateToken();

      // Listen for token refreshes
      _messaging.onTokenRefresh.listen((newToken) {
        PreferenceService.setFcmToken(newToken);
        if (PreferenceService.getAuth() != null) {
          ApiService().updateFcmToken(newToken);
        }
      });

      // Foreground message handler
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        final title = message.notification?.title ??
            message.data['title'] ??
            'MBS Notification';
        final body = message.notification?.body ?? message.data['body'] ?? '';
        final payload = message.data['payload'] ?? message.data['url'] ?? '';

        NotificationService.display(
          title: title,
          body: body,
          payload: payload,
          notifType: message.data['type'],
          priority: message.data['priority'],
        );
      });

      // User tapped notification from background
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        final payload = message.data['payload'] ?? message.data['url'] ?? '';
        if (payload.isNotEmpty) {
          NotificationService.navigateToUrl(payload);
        } else {
          NotificationService.navigateToNotifPage();
        }
      });

      // Check if app was opened from terminated state via notification
      final initialMessage = await _messaging.getInitialMessage();
      if (initialMessage != null) {
        final payload =
            initialMessage.data['payload'] ?? initialMessage.data['url'] ?? '';
        if (payload.isNotEmpty) {
          NotificationService.navigateToUrl(payload);
        }
      }

      // Sinkronkan langganan topik Firebase Slope Stability Radar sesuai hak akses user
      final nik = (PreferenceService.getProfile()?.noNik ??
              PreferenceService.getOfflineNik() ??
              '')
          .trim();
      if (nik.isNotEmpty) {
        final cachedMenus = PreferenceService.getCachedMenuAccess(nik);
        if (cachedMenus != null) {
          await syncSlopeStabilitySubscription(cachedMenus);
        }
      }
    } catch (e, stack) {
      debugPrint('[FCM] Initialization error: $e\n$stack');
    }
  }

  static Future<String?> updateToken() async {
    try {
      String? token = await _messaging.getToken();
      if (token != null) {
        await PreferenceService.setFcmToken(token);
        if (PreferenceService.getAuth() != null) {
          ApiService().updateFcmToken(token);
        }
      }
      return token;
    } catch (e) {
      debugPrint('[FCM] Failed to get token: $e');
      return null;
    }
  }

  static String? get savedToken => PreferenceService.getFcmToken();

  /// Call only from a clear user action, for example the notification setting.
  static Future<bool> requestPermissionFromUser() async {
    final settings = await _messaging.requestPermission(
      alert: true,
      announcement: false,
      badge: true,
      carPlay: false,
      criticalAlert: false,
      provisional: false,
      sound: true,
    );
    final granted =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
    if (granted) await updateToken();
    return granted;
  }

  /// Subscribe/unsubscribe topic Firebase 'slope_stability_radar' berdasarkan hak akses menu
  /// dan picu pengingat 24 jam sekali untuk user pemilik menu Slope Stability Radar.
  static Future<void> syncSlopeStabilitySubscription(
      Iterable<String> allowedMenus) async {
    try {
      final upper = allowedMenus.map((e) => e.trim().toUpperCase()).toSet();
      final hasAccess =
          upper.contains('XMINE_SLOPE_RADAR') || upper.contains('XMINE_ALL');
      if (hasAccess) {
        await _messaging.subscribeToTopic('slope_stability_radar');

        final nik = (PreferenceService.getProfile()?.noNik ??
                PreferenceService.getOfflineNik() ??
                '')
            .trim();
        final prefs = PreferenceService.prefs;
        if (nik.isNotEmpty && prefs != null) {
          final key = 'slope_radar_last_24h_notif_$nik';
          final lastMs = prefs.getInt(key) ?? 0;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastMs >= const Duration(hours: 24).inMilliseconds) {
            await prefs.setInt(key, nowMs);
            await NotificationService.display(
              title: 'Pengingat 24 Jam Slope Stability Radar',
              body:
                  'Pantau kondisi lereng & extensometer Display 5 secara berkala.',
              payload: '/slope-stability',
              notifType: 'slope_stability_24h',
            );
          }
        }
      } else {
        await _messaging.unsubscribeFromTopic('slope_stability_radar');
      }
    } catch (e) {
      debugPrint('[FCM] syncSlopeStabilitySubscription error: $e');
    }
  }
}
