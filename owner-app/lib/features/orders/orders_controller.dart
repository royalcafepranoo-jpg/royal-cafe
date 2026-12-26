import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/config/app_config.dart';
import '../../core/network/dio_client.dart';
import '../../core/notifications/order_alert_service.dart';
import '../../core/storage/token_storage.dart';
import '../../core/utils/formatters.dart';
import '../../models/owner_models.dart';

class OrdersState {
  const OrdersState({
    this.orders = const [],
    this.dashboard = const DashboardSummary(
      todayOrdersCount: 0,
      todaySalesPaise: 0,
      pendingCount: 0,
      preparingCount: 0,
      readyCount: 0,
      completedCount: 0,
      cancelledOrRejectedCount: 0,
    ),
    this.isLoading = false,
    this.isWsConnected = false,
    this.lastSyncedAt,
    this.errorMessage,
  });

  final List<OwnerOrderModel> orders;
  final DashboardSummary dashboard;
  final bool isLoading;
  final bool isWsConnected;
  final DateTime? lastSyncedAt;
  final String? errorMessage;

  OrdersState copyWith({
    List<OwnerOrderModel>? orders,
    DashboardSummary? dashboard,
    bool? isLoading,
    bool? isWsConnected,
    DateTime? lastSyncedAt,
    String? errorMessage,
    bool clearError = false,
  }) {
    return OrdersState(
      orders: orders ?? this.orders,
      dashboard: dashboard ?? this.dashboard,
      isLoading: isLoading ?? this.isLoading,
      isWsConnected: isWsConnected ?? this.isWsConnected,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final ordersControllerProvider = NotifierProvider<OrdersController, OrdersState>(
  OrdersController.new,
);

class OrdersController extends Notifier<OrdersState> {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _wsSub;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Timer? _reconnectTimer;
  Timer? _fallbackPollTimer;
  bool _disposed = false;
  Set<String> _knownOrderIds = <String>{};

  @override
  OrdersState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _closeRealtime();
    });
    return const OrdersState(isLoading: true);
  }

  Future<void> startSync() async {
    await refreshAll(alertOnNewPending: false);
    await _connectWebSocket();
    _connectivitySub ??= Connectivity().onConnectivityChanged.listen((results) {
      final hasNetwork = results.any((r) => r != ConnectivityResult.none);
      if (hasNetwork && !_disposed) {
        refreshAll(alertOnNewPending: true);
        if (!state.isWsConnected) {
          _connectWebSocket();
        }
      }
    });
    _fallbackPollTimer ??= Timer.periodic(const Duration(seconds: 25), (_) {
      if (!_disposed && !state.isWsConnected) {
        refreshAll(alertOnNewPending: true);
      }
    });
  }

  void stopSync() {
    _closeRealtime();
    state = const OrdersState();
  }

  Future<void> refreshAll({bool alertOnNewPending = true}) async {
    if (_disposed) return;
    state = state.copyWith(isLoading: state.orders.isEmpty, clearError: true);

    try {
      final dio = ref.read(dioProvider);
      final results = await Future.wait([
        dio.get('/owner/orders', queryParameters: {'limit': 100}),
        dio.get('/owner/reports/dashboard'),
      ]);

      if (_disposed) return;
      final rawList = results[0].data as List<dynamic>;
      final fetchedOrders = rawList
          .whereType<Map<String, dynamic>>()
          .map(OwnerOrderModel.fromJson)
          .toList();
      final dash = DashboardSummary.fromJson(results[1].data as Map<String, dynamic>);

      if (alertOnNewPending) {
        for (final order in fetchedOrders) {
          if (order.status == 'PENDING' && !_knownOrderIds.contains(order.id)) {
            await ref.read(orderAlertServiceProvider).triggerNewOrderAlert(
                  orderId: order.id,
                  title: 'New ${order.orderType.replaceAll('_', ' ')} Order #${order.orderNumber}',
                  body: '${order.customerName} placed an order.',
                  orderNumber: order.orderNumber,
                  orderType: order.orderType,
                );
          }
        }
      }
      _knownOrderIds = fetchedOrders.map((o) => o.id).toSet();

      // Auto-dismiss any ringing alert if its order was already acted upon elsewhere.
      final activeQueue = ref.read(incomingOrderAlertQueueProvider);
      if (activeQueue.isNotEmpty) {
        final pendingIds = fetchedOrders
            .where((o) => o.status == 'PENDING')
            .map((o) => o.id)
            .toSet();
        for (final meta in activeQueue) {
          if (meta.orderId != kTestRingOrderId && !pendingIds.contains(meta.orderId)) {
            await ref.read(orderAlertServiceProvider).dismissOrderAlert(meta.orderId);
          }
        }
      }

      state = state.copyWith(
        orders: fetchedOrders,
        dashboard: dash,
        isLoading: false,
        lastSyncedAt: DateTime.now(),
        clearError: true,
      );
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: extractApiError(e),
      );
    }
  }

  Future<void> _connectWebSocket() async {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    await _wsSub?.cancel();
    await _channel?.sink.close();

    final token = await ref.read(tokenStorageProvider).readAccessToken();
    if (token == null || token.isEmpty || _disposed) return;

    try {
      final uri = Uri.parse(AppConfig.ownerOrdersWsUrl(token));
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;

      _wsSub = channel.stream.listen(
        (event) async {
          if (_disposed) return;
          try {
            final msg = jsonDecode(event as String) as Map<String, dynamic>;
            final eventType = msg['event'] as String?;
            if (eventType == 'connected') {
              state = state.copyWith(isWsConnected: true);
              return;
            }
            if (eventType == 'order.created') {
              final data = msg['data'] as Map<String, dynamic>? ?? const {};
              final orderId = data['id']?.toString() ?? '';
              final orderNumber = data['order_number']?.toString() ?? '';
              final rawOrderType = data['order_type']?.toString() ?? '';
              final orderType = rawOrderType.replaceAll('_', ' ');
              await ref.read(orderAlertServiceProvider).triggerNewOrderAlert(
                    orderId: orderId,
                    title: 'New $orderType Order #$orderNumber',
                    body: 'Tap to accept or reject this order.',
                    orderNumber: orderNumber,
                    orderType: rawOrderType,
                  );
              await refreshAll(alertOnNewPending: false);
            } else if (eventType == 'order.updated') {
              await refreshAll(alertOnNewPending: false);
            }
          } catch (_) {
            // Ignore malformed WS frames
          }
        },
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    state = state.copyWith(isWsConnected: false);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), () {
      if (!_disposed) {
        refreshAll(alertOnNewPending: true);
        _connectWebSocket();
      }
    });
  }

  void _closeRealtime() {
    _reconnectTimer?.cancel();
    _fallbackPollTimer?.cancel();
    _connectivitySub?.cancel();
    _connectivitySub = null;
    _wsSub?.cancel();
    _channel?.sink.close();
  }

  Future<OwnerOrderModel> acceptOrder(String orderId, int prepMinutes) async {
    final resp = await ref.read(dioProvider).post(
      '/owner/orders/$orderId/accept',
      data: {'estimated_prep_minutes': prepMinutes},
    );
    final updated = OwnerOrderModel.fromJson(resp.data as Map<String, dynamic>);
    await ref.read(orderAlertServiceProvider).dismissOrderAlert(orderId);
    await refreshAll(alertOnNewPending: false);
    return updated;
  }

  Future<OwnerOrderModel> rejectOrder(String orderId, String reason) async {
    final resp = await ref.read(dioProvider).post(
      '/owner/orders/$orderId/reject',
      data: {'reason': reason.trim()},
    );
    final updated = OwnerOrderModel.fromJson(resp.data as Map<String, dynamic>);
    await ref.read(orderAlertServiceProvider).dismissOrderAlert(orderId);
    await refreshAll(alertOnNewPending: false);
    return updated;
  }

  Future<OwnerOrderModel> transitionStatus(
    String orderId,
    String targetStatus, {
    String? driverName,
    String? driverPhone,
  }) async {
    final resp = await ref.read(dioProvider).post(
      '/owner/orders/$orderId/status',
      data: {
        'status': targetStatus,
        if (driverName != null && driverName.trim().isNotEmpty) 'driver_name': driverName.trim(),
        if (driverPhone != null && driverPhone.trim().isNotEmpty) 'driver_phone': driverPhone.trim(),
      },
    );
    final updated = OwnerOrderModel.fromJson(resp.data as Map<String, dynamic>);
    await refreshAll(alertOnNewPending: false);
    return updated;
  }

  Future<OwnerOrderModel> markCodCollected(String orderId) async {
    final resp = await ref.read(dioProvider).post('/owner/orders/$orderId/cod-collected');
    final updated = OwnerOrderModel.fromJson(resp.data as Map<String, dynamic>);
    await refreshAll(alertOnNewPending: false);
    return updated;
  }
}
