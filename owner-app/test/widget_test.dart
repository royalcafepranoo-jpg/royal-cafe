import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:resturant/core/notifications/order_alert_service.dart';
import 'package:resturant/core/storage/token_storage.dart';
import 'package:resturant/core/theme/app_theme.dart';
import 'package:resturant/core/utils/formatters.dart';
import 'package:resturant/features/auth/login_screen.dart';
import 'package:resturant/features/dashboard/dashboard_screen.dart';
import 'package:resturant/features/orders/incoming_order_screen.dart';
import 'package:resturant/features/orders/order_detail_screen.dart';
import 'package:resturant/features/orders/orders_controller.dart';
import 'package:resturant/features/orders/orders_screen.dart';
import 'package:resturant/models/management_models.dart';
import 'package:resturant/models/owner_models.dart';

class _InMemoryTokenStorage implements TokenStorage {
  String? _access;
  String? _refresh;

  @override
  Future<void> clearTokens() async {
    _access = null;
    _refresh = null;
  }

  @override
  Future<String?> readAccessToken() async => _access;

  @override
  Future<String?> readRefreshToken() async => _refresh;

  @override
  Future<void> saveTokens({required String accessToken, required String refreshToken}) async {
    _access = accessToken;
    _refresh = refreshToken;
  }
}

class _FakeOrdersController extends OrdersController {
  _FakeOrdersController(this._initial);

  final OrdersState _initial;

  @override
  OrdersState build() => _initial;

  @override
  Future<void> refreshAll({bool alertOnNewPending = true}) async {}
}

OwnerOrderModel _sampleOrder() {
  return OwnerOrderModel.fromJson({
    'id': 'ord-1',
    'order_number': 'ORD-20261207-0001-ABCD',
    'order_type': 'DELIVERY',
    'status': 'PENDING',
    'customer_name': 'Aarav Sharma',
    'customer_phone': '+919876543210',
    'table_number': null,
    'delivery_address_snapshot': {
      'address_line1': 'Flat 402, Residency',
      'city': 'Bengaluru',
      'pincode': '560001',
    },
    'subtotal_paise': 36000,
    'tax_paise': 1800,
    'delivery_fee_paise': 4000,
    'discount_paise': 0,
    'total_paise': 41800,
    'payment_method': 'COD',
    'payment_status': 'COD_PENDING',
    'special_instructions': 'Ring bell twice',
    'estimated_prep_minutes': null,
    'rejection_reason': null,
    'created_at': '2026-12-07T10:30:00Z',
    'items': [
      {
        'id': 'item-1',
        'item_name_snapshot': 'Butter Chicken',
        'variant_name_snapshot': 'Full',
        'unit_price_paise': 36000,
        'addons_snapshot': [
          {'name': 'Extra Butter', 'price_paise': 3500},
        ],
        'quantity': 1,
        'line_total_paise': 39500,
        'special_instructions': null,
      },
    ],
    'status_history': const [],
  });
}

void main() {
  test('formatInr and OwnerOrderModel parse sample payload cleanly', () {
    expect(formatInr(41800), '₹418');
    expect(formatInr(12550), '₹125.50');

    final order = _sampleOrder();
    expect(order.formattedDeliveryAddress, 'Flat 402, Residency, Bengaluru, 560001');
    expect(order.items.single.addons.single.name, 'Extra Butter');
  });

  testWidgets('LoginScreen validates empty inputs before submitting', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStorageProvider.overrideWithValue(_InMemoryTokenStorage()),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const LoginScreen()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('ROYAL CAFE AND RESTAURANT'), findsOneWidget);
    expect(find.text('Owner Sign In'), findsOneWidget);
    await tester.tap(find.text('Sign In'));
    await tester.pump();
    expect(find.text('Enter a valid email address'), findsOneWidget);
  });

  testWidgets('Dashboard, Orders, and OrderDetail render pending order and Accept/Reject actions', (
    tester,
  ) async {
    final sample = _sampleOrder();
    final fakeState = OrdersState(
      orders: [sample],
      dashboard: const DashboardSummary(
        todayOrdersCount: 5,
        todaySalesPaise: 185000,
        pendingCount: 1,
        preparingCount: 2,
        readyCount: 1,
        completedCount: 1,
        cancelledOrRejectedCount: 0,
      ),
      isLoading: false,
      isWsConnected: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ordersControllerProvider.overrideWith(() => _FakeOrdersController(fakeState)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: DashboardScreen(onJumpToOrdersTab: (_) {}),
          ),
        ),
      ),
    );

    expect(find.text("Today's Orders"), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('₹1,850'), findsOneWidget);
    expect(find.text('1 order awaiting confirmation'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ordersControllerProvider.overrideWith(() => _FakeOrdersController(fakeState)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: OrdersScreen()),
        ),
      ),
    );

    expect(find.text('ORD-20261207-0001-ABCD'), findsOneWidget);
    await tester.tap(find.text('ORD-20261207-0001-ABCD'));
    await tester.pumpAndSettle();

    expect(find.byType(OrderDetailScreen), findsOneWidget);
    expect(find.text('Accept Order'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Mark Cash on Delivery Collected'), 200);
    expect(find.text('Mark Cash on Delivery Collected'), findsOneWidget);
  });

  test('DeliveryZoneModel parses and serializes closed GeoJSON rings cleanly', () {
    final zone = DeliveryZoneModel.fromJson({
      'id': 'zone-1',
      'name': 'Central Indiranagar',
      'delivery_fee_paise': 3500,
      'min_order_paise': 20000,
      'estimated_delivery_minutes': 30,
      'is_active': true,
      'boundary': {
        'type': 'Polygon',
        'coordinates': [
          [
            [77.63, 12.97],
            [77.65, 12.97],
            [77.65, 12.99],
            [77.63, 12.97],
          ],
        ],
      },
    });

    expect(zone.vertices.length, 3);
    expect(zone.vertices.first.latitude, 12.97);
    expect(zone.vertices.first.longitude, 77.63);

    final encoded = DeliveryZoneModel.toGeoJsonPolygon(const [
      LatLng(12.97, 77.63),
      LatLng(12.97, 77.65),
      LatLng(12.99, 77.65),
    ]);
    final ring = (encoded['coordinates'] as List).first as List;
    expect(encoded['type'], 'Polygon');
    expect(ring.length, 4);
    expect(ring.first, [77.63, 12.97]);
    expect(ring.last, [77.63, 12.97]);
  });

  test('SalesReportModel parses daily, monthly, payment, and best-seller summaries', () {
    final report = SalesReportModel.fromJson({
      'total_orders': 12,
      'total_revenue_paise': 540000,
      'daily_sales': [
        {'date': '2026-12-08', 'order_count': 4, 'revenue_paise': 180000},
      ],
      'monthly_sales': [
        {'month': '2026-12', 'order_count': 12, 'revenue_paise': 540000},
      ],
      'orders_by_type': [
        {'order_type': 'DELIVERY', 'order_count': 7, 'revenue_paise': 320000},
      ],
      'payment_breakdown': {
        'online_paid_count': 8,
        'online_paid_paise': 380000,
        'online_pending_or_failed_count': 1,
        'refunded_or_pending_count': 0,
        'refunded_paise': 0,
        'cod_collected_count': 3,
        'cod_collected_paise': 140000,
        'cod_pending_count': 1,
        'cod_pending_paise': 20000,
      },
      'best_selling_items': [
        {'item_name': 'Butter Chicken', 'quantity_sold': 9, 'revenue_paise': 324000},
      ],
    });

    expect(report.totalOrders, 12);
    expect(report.dailySales.single.label, '2026-12-08');
    expect(report.monthlySales.single.label, '2026-12');
    expect(report.ordersByType.single.label, 'DELIVERY');
    expect(report.paymentBreakdown.onlinePaidPaise, 380000);
    expect(report.paymentBreakdown.codPendingPaise, 20000);
    expect(report.bestSellingItems.single.itemName, 'Butter Chicken');
  });

  testWidgets('IncomingOrderBlockingOverlay shows order details and silences on tap', (
    tester,
  ) async {
    final sample = _sampleOrder();
    final fakeState = OrdersState(orders: [sample], isLoading: false, isWsConnected: true);
    final container = ProviderContainer(
      overrides: [
        ordersControllerProvider.overrideWith(() => _FakeOrdersController(fakeState)),
      ],
    );
    addTearDown(container.dispose);

    container.read(incomingOrderAlertQueueProvider.notifier).enqueue(
          IncomingOrderAlertMeta(
            orderId: sample.id,
            title: 'New DELIVERY Order #${sample.orderNumber}',
            body: '${sample.customerName} placed an order.',
            orderNumber: sample.orderNumber,
            orderType: sample.orderType,
            receivedAt: DateTime.now(),
          ),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const IncomingOrderBlockingOverlay(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('INCOMING ORDER · RINGING'), findsOneWidget);
    expect(find.text('ORD-20261207-0001-ABCD'), findsOneWidget);
    expect(find.text('ACCEPT (20 MIN)'), findsOneWidget);
    expect(find.text('REJECT'), findsOneWidget);

    await tester.tap(find.text('Silence Ring & Review Later'));
    await tester.pump();
    expect(container.read(incomingOrderAlertQueueProvider), isEmpty);
  });
}
