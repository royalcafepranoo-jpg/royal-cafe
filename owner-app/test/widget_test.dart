import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:resturant/core/notifications/order_alert_service.dart';
import 'package:resturant/core/settings/kitchen_mode.dart';
import 'package:resturant/core/storage/token_storage.dart';
import 'package:resturant/core/theme/app_theme.dart';
import 'package:resturant/core/utils/formatters.dart';
import 'package:resturant/core/utils/order_labels.dart';
import 'package:resturant/features/auth/login_screen.dart';
import 'package:resturant/features/dashboard/dashboard_screen.dart';
import 'package:resturant/features/orders/incoming_order_screen.dart';
import 'package:resturant/features/orders/order_detail_screen.dart';
import 'package:resturant/features/orders/orders_controller.dart';
import 'package:resturant/features/orders/orders_screen.dart';
import 'package:resturant/features/orders/reject_order_dialog.dart';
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
    expect(find.text('New (1)'), findsOneWidget);
    expect(find.text('Preparing (0)'), findsOneWidget);
    expect(find.text('Cash · not collected yet'), findsOneWidget);
    expect(find.text('Review & Accept'), findsOneWidget);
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

  test('Order labels turn backend codes into readable text', () {
    expect(orderStatusLabel('OUT_FOR_DELIVERY'), 'Out for delivery');
    expect(orderTypeLabel('DINE_IN'), 'Dine-in');
    expect(paymentLabel('COD', 'COD_PENDING'), 'Cash · not collected yet');
    expect(paymentLabel('ONLINE', 'PAID'), 'Paid online');
    expect(orderStatusLabel('SOMETHING_NEW'), 'Something new');
  });

  test('timeAgo and prepMinutesLeft count from the right moment', () {
    final now = DateTime.utc(2026, 12, 15, 12, 0);
    expect(timeAgo(now.subtract(const Duration(seconds: 20)), now), 'Just now');
    expect(timeAgo(now.subtract(const Duration(minutes: 4)), now), '4 min ago');
    expect(timeAgo(now.subtract(const Duration(minutes: 72)), now), '1 hr 12 min ago');

    final base = _sampleOrder();
    final cooking = OwnerOrderModel.fromJson({
      'id': base.id,
      'order_number': base.orderNumber,
      'order_type': 'TAKEAWAY',
      'status': 'PREPARING',
      'customer_name': base.customerName,
      'customer_phone': base.customerPhone,
      'payment_method': 'ONLINE',
      'payment_status': 'PAID',
      'estimated_prep_minutes': 20,
      'created_at': '2026-12-15T11:30:00Z',
      'status_history': [
        {
          'id': 'h1',
          'from_status': 'PENDING',
          'to_status': 'ACCEPTED',
          'note': null,
          'created_at': '2026-12-15T11:45:00Z',
        },
      ],
    });
    // Accepted 11:45 with 20 min prep, so due 12:05.
    expect(prepMinutesLeft(cooking, now), 5);
    expect(prepMinutesLeft(cooking, now.add(const Duration(minutes: 8))), -3);
    expect(prepMinutesLeft(base, now), isNull);
  });

  testWidgets('Reject dialog explains a too-short reason and accepts a preset', (tester) async {
    String? result = 'untouched';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showRejectOrderDialog(context, isPrepaid: true);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.textContaining('prepaid'), findsOneWidget);
    await tester.tap(find.text('Confirm Reject'));
    await tester.pump();
    expect(find.text('Pick a reason above or type at least 3 characters'), findsOneWidget);

    await tester.tap(find.text('Kitchen too busy'));
    await tester.pump();
    await tester.tap(find.text('Confirm Reject'));
    await tester.pumpAndSettle();
    expect(result, 'Kitchen too busy');
  });

  testWidgets('Order detail shows the status timeline', (tester) async {
    final base = _sampleOrder();
    final withHistory = OwnerOrderModel.fromJson({
      'id': base.id,
      'order_number': base.orderNumber,
      'order_type': 'TAKEAWAY',
      'status': 'ACCEPTED',
      'customer_name': base.customerName,
      'customer_phone': base.customerPhone,
      'payment_method': 'ONLINE',
      'payment_status': 'PAID',
      'estimated_prep_minutes': 15,
      'created_at': '2026-12-15T11:30:00Z',
      'status_history': [
        {'id': 'h0', 'from_status': null, 'to_status': 'PENDING', 'note': null,
         'created_at': '2026-12-15T11:30:00Z'},
        {'id': 'h1', 'from_status': 'PENDING', 'to_status': 'ACCEPTED', 'note': 'Prep 15 min',
         'created_at': '2026-12-15T11:32:00Z'},
      ],
    });
    final state = OrdersState(
      orders: [withHistory],
      dashboard: const DashboardSummary(
        todayOrdersCount: 1,
        todaySalesPaise: 0,
        pendingCount: 0,
        preparingCount: 1,
        readyCount: 0,
        completedCount: 0,
        cancelledOrRejectedCount: 0,
      ),
      isLoading: false,
      isWsConnected: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ordersControllerProvider.overrideWith(() => _FakeOrdersController(state)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: OrderDetailScreen(orderId: withHistory.id),
        ),
      ),
    );

    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Order placed'), findsOneWidget);
    expect(find.text('Prep 15 min'), findsOneWidget);
    expect(find.text('Paid online'), findsOneWidget);
  });

  testWidgets('Tablet orders list reports the tapped order instead of navigating', (tester) async {
    final sample = _sampleOrder();
    final state = OrdersState(
      orders: [sample],
      dashboard: const DashboardSummary(
        todayOrdersCount: 1,
        todaySalesPaise: 0,
        pendingCount: 1,
        preparingCount: 0,
        readyCount: 0,
        completedCount: 0,
        cancelledOrRejectedCount: 0,
      ),
      isLoading: false,
      isWsConnected: true,
    );
    String? opened;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [ordersControllerProvider.overrideWith(() => _FakeOrdersController(state))],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: OrdersScreen(onOpenOrder: (id) => opened = id, selectedOrderId: sample.id),
          ),
        ),
      ),
    );
    await tester.tap(find.text(sample.orderNumber));
    await tester.pumpAndSettle();
    expect(opened, sample.id);
    expect(find.byType(OrderDetailScreen), findsNothing);
  });

  testWidgets('Kitchen mode makes text bigger', (tester) async {
    late double scale;
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => KitchenModeScaler(child: child!),
          home: Builder(builder: (context) {
            scale = MediaQuery.textScalerOf(context).scale(10) / 10;
            return const SizedBox();
          }),
        ),
      ),
    );
    expect(scale, 1.0);
    unawaited(container.read(kitchenModeProvider.notifier).set(true, persist: false));
    await tester.pump();
    expect(scale, closeTo(kKitchenTextScale, 0.001));
  });

  testWidgets('Table order without a phone hides the Call button', (tester) async {
    final base = _sampleOrder();
    final noPhone = OwnerOrderModel.fromJson({
      'id': base.id,
      'order_number': base.orderNumber,
      'order_type': 'DINE_IN',
      'status': 'PENDING',
      'customer_name': 'Guest at Table 4',
      'customer_phone': '',
      'table_number': 'Table 4',
      'payment_method': 'COD',
      'payment_status': 'COD_PENDING',
      'created_at': '2026-12-15T11:30:00Z',
    });
    expect(customerLine(noPhone), 'Guest at Table 4');
    final state = OrdersState(
      orders: [noPhone],
      dashboard: const DashboardSummary(
        todayOrdersCount: 1,
        todaySalesPaise: 0,
        pendingCount: 1,
        preparingCount: 0,
        readyCount: 0,
        completedCount: 0,
        cancelledOrRejectedCount: 0,
      ),
      isLoading: false,
      isWsConnected: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [ordersControllerProvider.overrideWith(() => _FakeOrdersController(state))],
        child: MaterialApp(theme: AppTheme.light(), home: OrderDetailScreen(orderId: noPhone.id)),
      ),
    );
    expect(find.text('No phone given (table order)'), findsOneWidget);
    expect(find.text('Call'), findsNothing);
  });

  test('Visit labels read naturally', () {
    expect(visitLabel(null), isNull);
    expect(visitLabel(1), 'New guest');
    expect(visitLabel(2), '2nd visit');
    expect(visitLabel(3), '3rd visit');
    expect(visitLabel(5), 'Regular · 5th visit');
    expect(visitLabel(11), 'Regular · 11th visit');
    expect(visitLabel(22), 'Regular · 22nd visit');
  });

  testWidgets('Order card shows the guest visit badge', (tester) async {
    final base = _sampleOrder();
    final json = {
      'id': base.id,
      'order_number': base.orderNumber,
      'order_type': 'TAKEAWAY',
      'status': 'PENDING',
      'customer_name': base.customerName,
      'customer_phone': base.customerPhone,
      'payment_method': 'COD',
      'payment_status': 'COD_PENDING',
      'created_at': '2026-12-15T11:30:00Z',
      'visit_number': 7,
    };
    final state = OrdersState(
      orders: [OwnerOrderModel.fromJson(json)],
      dashboard: const DashboardSummary(
        todayOrdersCount: 1,
        todaySalesPaise: 0,
        pendingCount: 1,
        preparingCount: 0,
        readyCount: 0,
        completedCount: 0,
        cancelledOrRejectedCount: 0,
      ),
      isLoading: false,
      isWsConnected: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [ordersControllerProvider.overrideWith(() => _FakeOrdersController(state))],
        child: MaterialApp(theme: AppTheme.light(), home: const Scaffold(body: OrdersScreen())),
      ),
    );
    expect(find.text('Regular · 7th visit'), findsOneWidget);

    // VisitBadge keeps a warm golden tint while staying readable on light cards.
    final badgeText = tester.widget<Text>(find.text('Regular · 7th visit'));
    expect(badgeText.style?.color, const Color(0xFF92400E));
  });

  test('RoadCorridorPreviewModel and DeliveryZoneModel parse road-corridor payloads', () {
    final preview = RoadCorridorPreviewModel.fromJson({
      'road_available': true,
      'origin_latitude': 33.0950,
      'origin_longitude': 75.6000,
      'target_latitude': 33.0970,
      'target_longitude': 75.6150,
      'corridor_radius_meters': 100,
      'road_distance_meters': 1650,
      'estimated_travel_minutes': 18,
      'route_coordinates': [
        [75.6000, 33.0950],
        [75.6150, 33.0970],
      ],
      'boundary': {
        'type': 'Polygon',
        'coordinates': [
          [
            [75.599, 33.094],
            [75.616, 33.094],
            [75.616, 33.098],
            [75.599, 33.098],
            [75.599, 33.094],
          ],
        ],
      },
    });
    expect(preview.roadAvailable, isTrue);
    expect(preview.corridorRadiusMeters, 100);
    expect(preview.roadDistanceMeters, 1650);
    expect(preview.routeCoordinates.length, 2);
    expect(preview.boundaryVertices.length, 4);

    final zone = DeliveryZoneModel.fromJson({
      'id': 'zone-road-1',
      'name': 'Malnai Road',
      'zone_type': 'ROAD_CORRIDOR',
      'target_latitude': 33.0970,
      'target_longitude': 75.6150,
      'corridor_radius_meters': 100,
      'road_distance_meters': 1650,
      'route_coordinates': [
        [75.6000, 33.0950],
        [75.6150, 33.0970],
      ],
      'road_available': true,
      'delivery_fee_paise': 3000,
      'min_order_paise': 15000,
      'estimated_delivery_minutes': 18,
      'is_active': true,
      'boundary': {
        'type': 'Polygon',
        'coordinates': [
          [
            [75.599, 33.094],
            [75.616, 33.094],
            [75.616, 33.098],
            [75.599, 33.098],
            [75.599, 33.094],
          ],
        ],
      },
    });
    expect(zone.isRoadCorridor, isTrue);
    expect(zone.roadAvailable, isTrue);
    expect(zone.roadDistanceMeters, 1650);
  });

  testWidgets('Incoming overlay selected prep chip uses readable white label and colors table/customer', (
    tester,
  ) async {
    final base = _sampleOrder();
    final dineIn = OwnerOrderModel.fromJson({
      'id': base.id,
      'order_number': base.orderNumber,
      'order_type': 'DINE_IN',
      'status': 'PENDING',
      'customer_name': 'Priya',
      'customer_phone': '',
      'table_number': 'Table 2',
      'payment_method': 'COD',
      'payment_status': 'COD_PENDING',
      'created_at': '2026-12-15T11:30:00Z',
    });
    final state = OrdersState(orders: [dineIn], isLoading: false, isWsConnected: true);
    final container = ProviderContainer(
      overrides: [ordersControllerProvider.overrideWith(() => _FakeOrdersController(state))],
    );
    addTearDown(container.dispose);

    container.read(incomingOrderAlertQueueProvider.notifier).enqueue(
          IncomingOrderAlertMeta(
            orderId: dineIn.id,
            title: 'New DINE IN Order #${dineIn.orderNumber}',
            body: 'Priya placed an order.',
            orderNumber: dineIn.orderNumber,
            orderType: dineIn.orderType,
            receivedAt: DateTime.now(),
          ),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: const IncomingOrderBlockingOverlay()),
      ),
    );
    await tester.pump();

    expect(find.text('DINE-IN · TABLE 2'), findsOneWidget);
    expect(find.text('Priya'), findsOneWidget);

    final selectedChip = tester.widget<ChoiceChip>(
      find.ancestor(of: find.text('20 mins'), matching: find.byType(ChoiceChip)),
    );
    expect(selectedChip.selected, isTrue);
    expect(selectedChip.labelStyle?.color, Colors.white);
    expect(selectedChip.selectedColor, AppColors.info);
  });

  testWidgets('Delivery order shows route badge, GPS pin, and Open in Google Maps button', (
    tester,
  ) async {
    final base = _sampleOrder();
    final deliveryWithPin = OwnerOrderModel.fromJson({
      'id': base.id,
      'order_number': base.orderNumber,
      'order_type': 'DELIVERY',
      'status': 'PENDING',
      'customer_name': 'Tariq',
      'customer_phone': '+919876543210',
      'delivery_address_snapshot': {
        'address_line1': 'Near Bhalra Morh',
        'delivery_place': 'Bhalra',
        'zone_name': 'Kapra',
        'latitude': 33.0286,
        'longitude': 75.6885,
      },
      'subtotal_paise': 25000,
      'tax_paise': 0,
      'delivery_fee_paise': 3000,
      'discount_paise': 0,
      'total_paise': 28000,
      'payment_method': 'COD',
      'payment_status': 'COD_PENDING',
      'created_at': '2026-12-16T03:00:00Z',
    });

    final state = OrdersState(orders: [deliveryWithPin], isLoading: false, isWsConnected: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [ordersControllerProvider.overrideWith(() => _FakeOrdersController(state))],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: OrderDetailScreen(orderId: deliveryWithPin.id),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Delivery Place: Bhalra'), findsOneWidget);
    expect(find.text('Via Kapra road'), findsOneWidget);
    expect(find.text('GPS: 33.02860, 75.68850'), findsOneWidget);
    expect(find.text('Open in Google Maps'), findsOneWidget);
    expect(find.text('Satellite'), findsOneWidget);
    expect(find.text('Map'), findsOneWidget);
  });
}
