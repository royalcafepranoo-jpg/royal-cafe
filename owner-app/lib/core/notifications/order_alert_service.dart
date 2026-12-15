import 'package:audioplayers/audioplayers.dart';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/dio_client.dart';

const String kNewOrderChannelId = 'new_orders_v1';
const String kNewOrderChannelName = 'New Orders';
const String kNewOrderChannelDesc = 'High-priority alerts with distinctive sound for incoming orders.';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Firebase options may be absent during local dev without google-services.json
  }
}

final orderAlertServiceProvider = Provider<OrderAlertService>((ref) {
  return OrderAlertService(ref: ref);
});

class OrderAlertService {
  OrderAlertService({required this.ref});

  final Ref ref;
  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final Set<String> _alertedOrderIds = <String>{};

  bool _initialized = false;
  bool _firebaseReady = false;
  String? _currentFcmToken;

  bool get isFirebaseReady => _firebaseReady;
  String? get currentFcmToken => _currentFcmToken;

  Future<void> initialize({void Function(String? orderId)? onOrderNotificationTap}) async {
    if (_initialized) return;
    _initialized = true;

    if (!kIsWeb) {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);
      await _localNotifications.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (details) {
          onOrderNotificationTap?.call(details.payload);
        },
      );

      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

      if (androidPlugin != null) {
        await androidPlugin.requestNotificationsPermission();
        await androidPlugin.createNotificationChannel(
          AndroidNotificationChannel(
            kNewOrderChannelId,
            kNewOrderChannelName,
            description: kNewOrderChannelDesc,
            importance: Importance.max,
            playSound: true,
            sound: const RawResourceAndroidNotificationSound('order_alert'),
            enableVibration: true,
            vibrationPattern: Int64List.fromList([0, 400, 200, 400]),
          ),
        );
      }
    }

    await _initFirebaseSafely(onOrderNotificationTap: onOrderNotificationTap);
  }

  Future<void> _initFirebaseSafely({void Function(String? orderId)? onOrderNotificationTap}) async {
    try {
      await Firebase.initializeApp();
      _firebaseReady = true;

      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);

      _currentFcmToken = await messaging.getToken();
      if (_currentFcmToken != null) {
        await syncFcmTokenWithBackend(_currentFcmToken!);
      }

      messaging.onTokenRefresh.listen((newToken) {
        _currentFcmToken = newToken;
        syncFcmTokenWithBackend(newToken);
      });

      FirebaseMessaging.onMessage.listen((message) {
        final data = message.data;
        final orderId = data['order_id']?.toString() ?? message.messageId ?? '';
        final orderNumber = data['order_number']?.toString() ?? '';
        final notificationId = data['notification_id']?.toString();
        final title = message.notification?.title ?? 'New Order $orderNumber';
        final body = message.notification?.body ?? 'Tap to review and confirm.';

        triggerNewOrderAlert(
          orderId: orderId,
          title: title,
          body: body,
          notificationId: notificationId,
        );
      });

      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        onOrderNotificationTap?.call(message.data['order_id']?.toString());
      });
    } catch (e) {
      _firebaseReady = false;
      debugPrint('FCM disabled (local dev without Firebase config): $e');
    }
  }

  Future<void> syncFcmTokenWithBackend([String? explicitToken]) async {
    final token = explicitToken ?? _currentFcmToken;
    if (token == null || token.isEmpty) return;
    try {
      await ref.read(dioProvider).post('/auth/fcm-token', data: {'fcm_token': token});
    } catch (_) {
      // Safe to retry on next login/resume
    }
  }

  Future<void> triggerNewOrderAlert({
    required String orderId,
    required String title,
    required String body,
    String? notificationId,
    bool forceReplay = false,
  }) async {
    if (!forceReplay && orderId.isNotEmpty && _alertedOrderIds.contains(orderId)) {
      return;
    }
    if (orderId.isNotEmpty) {
      _alertedOrderIds.add(orderId);
      if (_alertedOrderIds.length > 200) {
        _alertedOrderIds.remove(_alertedOrderIds.first);
      }
    }

    // Play distinctive in-app chime + haptic vibration
    try {
      await HapticFeedback.heavyImpact();
      await _audioPlayer.stop();
      await _audioPlayer.play(AssetSource('sounds/order_alert.wav'));
    } catch (_) {
      // Ignore audio errors in headless widget tests
    }

    if (!kIsWeb) {
      try {
        await _localNotifications.show(
          orderId.hashCode,
          title,
          body,
          NotificationDetails(
            android: AndroidNotificationDetails(
              kNewOrderChannelId,
              kNewOrderChannelName,
              channelDescription: kNewOrderChannelDesc,
              importance: Importance.max,
              priority: Priority.high,
              playSound: true,
              sound: const RawResourceAndroidNotificationSound('order_alert'),
              enableVibration: true,
              vibrationPattern: Int64List.fromList([0, 400, 200, 400]),
            ),
          ),
          payload: orderId,
        );
      } catch (_) {
        // Ignore platform channel absence in unit tests
      }
    }

    if (notificationId != null && notificationId.isNotEmpty) {
      try {
        await ref.read(dioProvider).post('/owner/notifications/$notificationId/ack');
      } on DioException catch (_) {
        // Non-fatal
      }
    }
  }
}
