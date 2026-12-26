import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/dio_client.dart';

const String kNewOrderChannelId = 'new_orders_alarm_v2';
const String kNewOrderChannelName = 'New Order Alarm';
const String kNewOrderChannelDesc =
    'Continuous high-priority ring and full-screen alert for incoming orders.';
const String kActionReviewOrder = 'REVIEW_ORDER';
const String kActionSilenceAlert = 'SILENCE_ALERT';
const String kTestRingOrderId = '__test_ring__';

const int _kFlagInsistent = 4; // android.app.Notification.FLAG_INSISTENT
const MethodChannel _alertPlatformChannel = MethodChannel('com.royalcafepranoo/alerts');

class IncomingOrderAlertMeta {
  const IncomingOrderAlertMeta({
    required this.orderId,
    required this.title,
    required this.body,
    required this.receivedAt,
    this.orderNumber = '',
    this.orderType = '',
  });

  final String orderId;
  final String title;
  final String body;
  final DateTime receivedAt;
  final String orderNumber;
  final String orderType;
}

class IncomingOrderAlertQueueNotifier extends Notifier<List<IncomingOrderAlertMeta>> {
  @override
  List<IncomingOrderAlertMeta> build() => const [];

  void enqueue(IncomingOrderAlertMeta meta) {
    if (state.any((item) => item.orderId == meta.orderId)) {
      return;
    }
    state = [...state, meta];
  }

  void remove(String orderId) {
    if (!state.any((item) => item.orderId == orderId)) {
      return;
    }
    state = state.where((item) => item.orderId != orderId).toList();
  }

  void clear() {
    if (state.isEmpty) return;
    state = const [];
  }
}

final incomingOrderAlertQueueProvider =
    NotifierProvider<IncomingOrderAlertQueueNotifier, List<IncomingOrderAlertMeta>>(
  IncomingOrderAlertQueueNotifier.new,
);

AndroidNotificationChannel _buildOrderAlarmChannel() {
  return AndroidNotificationChannel(
    kNewOrderChannelId,
    kNewOrderChannelName,
    description: kNewOrderChannelDesc,
    importance: Importance.max,
    playSound: true,
    sound: const RawResourceAndroidNotificationSound('order_alert'),
    audioAttributesUsage: AudioAttributesUsage.alarm,
    enableVibration: true,
    vibrationPattern: Int64List.fromList([0, 600, 300, 600, 300, 600]),
  );
}

Future<void> _showBackgroundFullScreenAlarm({
  required FlutterLocalNotificationsPlugin plugin,
  required String orderId,
  required String title,
  required String body,
  String? payloadJson,
}) async {
  await plugin.show(
    orderId.hashCode,
    title,
    body,
    NotificationDetails(
      android: AndroidNotificationDetails(
        kNewOrderChannelId,
        kNewOrderChannelName,
        channelDescription: kNewOrderChannelDesc,
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        visibility: NotificationVisibility.public,
        fullScreenIntent: true,
        ongoing: true,
        autoCancel: false,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound('order_alert'),
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 600, 300, 600, 300, 600]),
        additionalFlags: Int32List.fromList(<int>[_kFlagInsistent]),
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction(
            kActionReviewOrder,
            'Accept / Reject',
            showsUserInterface: true,
            cancelNotification: false,
          ),
          AndroidNotificationAction(
            kActionSilenceAlert,
            'Silence',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      ),
    ),
    payload: payloadJson ?? orderId,
  );
}

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Firebase options may be absent during local dev without google-services.json
  }

  final data = message.data;
  final orderId = data['order_id']?.toString() ?? message.messageId ?? '';
  if (orderId.isEmpty) return;

  final orderNumber = data['order_number']?.toString() ?? '';
  final title = data['title']?.toString() ??
      message.notification?.title ??
      (orderNumber.isNotEmpty ? 'New Order #$orderNumber' : 'New Incoming Order');
  final body = data['body']?.toString() ??
      message.notification?.body ??
      'Tap to accept or reject this order.';

  final plugin = FlutterLocalNotificationsPlugin();
  const initSettings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
  );
  await plugin.initialize(initSettings);
  final androidPlugin =
      plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  if (androidPlugin != null) {
    await androidPlugin.createNotificationChannel(_buildOrderAlarmChannel());
  }

  await _showBackgroundFullScreenAlarm(
    plugin: plugin,
    orderId: orderId,
    title: title,
    body: body,
    payloadJson: jsonEncode({
      'order_id': orderId,
      'order_number': orderNumber,
      'order_type': data['order_type']?.toString() ?? '',
      'title': title,
      'body': body,
    }),
  );
}

final orderAlertServiceProvider = Provider<OrderAlertService>((ref) {
  final service = OrderAlertService(ref: ref);
  ref.onDispose(service.dispose);
  return service;
});

class OrderAlertService {
  OrderAlertService({required this.ref});

  final Ref ref;
  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final Set<String> _alertedOrderIds = <String>{};

  Timer? _vibrationTimer;
  bool _initialized = false;
  bool _firebaseReady = false;
  bool _isRinging = false;
  String? _currentFcmToken;
  void Function(String? orderId)? _onOrderNotificationTap;

  bool get isFirebaseReady => _firebaseReady;
  String? get currentFcmToken => _currentFcmToken;
  bool get isRinging => _isRinging;

  Future<void> initialize({void Function(String? orderId)? onOrderNotificationTap}) async {
    _onOrderNotificationTap = onOrderNotificationTap ?? _onOrderNotificationTap;
    if (_initialized) return;
    _initialized = true;

    if (!kIsWeb) {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);
      await _localNotifications.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
      );

      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

      if (androidPlugin != null) {
        await androidPlugin.requestNotificationsPermission();
        await androidPlugin.createNotificationChannel(_buildOrderAlarmChannel());
      }

      // If app was launched or woken via fullScreenIntent / notification tap
      final launchDetails = await _localNotifications.getNotificationAppLaunchDetails();
      final response = launchDetails?.notificationResponse;
      if ((launchDetails?.didNotificationLaunchApp ?? false) && response != null) {
        _handleNotificationResponse(response);
      }
    }

    await _initFirebaseSafely();
  }

  void _handleNotificationResponse(NotificationResponse details) {
    if (details.actionId == kActionSilenceAlert) {
      stopAllRinging();
      return;
    }

    String orderId = details.payload ?? '';
    String title = 'New Incoming Order';
    String body = 'Review and confirm this order.';
    String orderNumber = '';
    String orderType = '';

    if (orderId.startsWith('{')) {
      try {
        final decoded = jsonDecode(orderId) as Map<String, dynamic>;
        orderId = decoded['order_id']?.toString() ?? '';
        orderNumber = decoded['order_number']?.toString() ?? '';
        orderType = decoded['order_type']?.toString() ?? '';
        title = decoded['title']?.toString() ?? title;
        body = decoded['body']?.toString() ?? body;
      } catch (_) {
        // Keep raw payload as orderId
      }
    }

    if (orderId.isNotEmpty) {
      triggerNewOrderAlert(
        orderId: orderId,
        title: title,
        body: body,
        orderNumber: orderNumber,
        orderType: orderType,
        forceReplay: true,
      );
    }
    _onOrderNotificationTap?.call(orderId.isEmpty ? null : orderId);
  }

  Future<void> _initFirebaseSafely() async {
    try {
      await Firebase.initializeApp();
      _firebaseReady = true;

      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);

      _currentFcmToken = await messaging.getToken();
      if (_currentFcmToken != null) {
        // Not awaited: a sleeping server must not hold up the rest of startup.
        unawaited(syncFcmTokenWithBackend(_currentFcmToken!));
      }

      messaging.onTokenRefresh.listen((newToken) {
        _currentFcmToken = newToken;
        syncFcmTokenWithBackend(newToken);
      });

      FirebaseMessaging.onMessage.listen((message) {
        final data = message.data;
        final orderId = data['order_id']?.toString() ?? message.messageId ?? '';
        final orderNumber = data['order_number']?.toString() ?? '';
        final orderType = data['order_type']?.toString() ?? '';
        final notificationId = data['notification_id']?.toString();
        final title = data['title']?.toString() ??
            message.notification?.title ??
            'New Order $orderNumber';
        final body = data['body']?.toString() ??
            message.notification?.body ??
            'Review and confirm this order.';

        triggerNewOrderAlert(
          orderId: orderId,
          title: title,
          body: body,
          orderNumber: orderNumber,
          orderType: orderType,
          notificationId: notificationId,
        );
      });

      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        final orderId = message.data['order_id']?.toString();
        if (orderId != null && orderId.isNotEmpty) {
          triggerNewOrderAlert(
            orderId: orderId,
            title: message.data['title']?.toString() ?? 'New Incoming Order',
            body: message.data['body']?.toString() ?? 'Review and confirm this order.',
            orderNumber: message.data['order_number']?.toString() ?? '',
            orderType: message.data['order_type']?.toString() ?? '',
            forceReplay: true,
          );
        }
        _onOrderNotificationTap?.call(orderId);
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
    String orderNumber = '',
    String orderType = '',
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

      // Cancel any insistent system notification for this order once the in-app
      // blocking ringer takes over so audio never double-plays.
      if (!kIsWeb) {
        try {
          await _localNotifications.cancel(orderId.hashCode);
        } catch (_) {}
      }

      ref.read(incomingOrderAlertQueueProvider.notifier).enqueue(
            IncomingOrderAlertMeta(
              orderId: orderId,
              title: title,
              body: body,
              orderNumber: orderNumber,
              orderType: orderType,
              receivedAt: DateTime.now(),
            ),
          );
    }

    await _startContinuousRinger();

    if (notificationId != null && notificationId.isNotEmpty) {
      try {
        await ref.read(dioProvider).post('/owner/notifications/$notificationId/ack');
      } on DioException catch (_) {
        // Non-fatal
      }
    }
  }

  Future<void> triggerTestRing() async {
    await triggerNewOrderAlert(
      orderId: kTestRingOrderId,
      title: 'Test Order Alarm · Table 1',
      body: 'Continuous ring will play until you tap Accept, Reject, or Silence.',
      orderNumber: 'ORD-TEST-RING',
      orderType: 'DINE_IN',
      forceReplay: true,
    );
  }

  Future<void> _startContinuousRinger() async {
    if (_isRinging) return;
    _isRinging = true;

    await _setKeepScreenOn(true);

    try {
      await HapticFeedback.heavyImpact();
      _vibrationTimer?.cancel();
      _vibrationTimer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
        HapticFeedback.heavyImpact();
      });

      await _audioPlayer.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: true,
            stayAwake: true,
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.alarm,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          ),
        ),
      );
      await _audioPlayer.setReleaseMode(ReleaseMode.loop);
      await _audioPlayer.stop();
      await _audioPlayer.play(AssetSource('sounds/order_alert.wav'));
    } catch (_) {
      // Ignore audio errors in headless widget tests
    }
  }

  Future<void> dismissOrderAlert(String orderId) async {
    ref.read(incomingOrderAlertQueueProvider.notifier).remove(orderId);
    if (!kIsWeb) {
      try {
        await _localNotifications.cancel(orderId.hashCode);
      } catch (_) {}
    }

    if (ref.read(incomingOrderAlertQueueProvider).isEmpty) {
      await _stopRingerOnly();
    }
  }

  Future<void> stopAllRinging() async {
    ref.read(incomingOrderAlertQueueProvider.notifier).clear();
    if (!kIsWeb) {
      try {
        await _localNotifications.cancelAll();
      } catch (_) {}
    }
    await _stopRingerOnly();
  }

  Future<void> _stopRingerOnly() async {
    _isRinging = false;
    _vibrationTimer?.cancel();
    _vibrationTimer = null;
    await _setKeepScreenOn(false);
    try {
      await _audioPlayer.stop();
    } catch (_) {
      // Ignore audio errors in headless widget tests
    }
  }

  Future<bool> canUseFullScreenIntent() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await _alertPlatformChannel.invokeMethod<bool>('canUseFullScreenIntent') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> openFullScreenIntentSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _alertPlatformChannel.invokeMethod<void>('openFullScreenIntentSettings');
    } catch (_) {}
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await _alertPlatformChannel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
          true;
    } catch (_) {
      return true;
    }
  }

  Future<void> openBatteryOptimizationSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _alertPlatformChannel.invokeMethod<void>('openBatteryOptimizationSettings');
    } catch (_) {}
  }

  Future<void> _setKeepScreenOn(bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _alertPlatformChannel.invokeMethod<void>('setKeepScreenOn', {'enabled': enabled});
    } catch (_) {}
  }

  void dispose() {
    _vibrationTimer?.cancel();
    _audioPlayer.dispose();
  }
}
