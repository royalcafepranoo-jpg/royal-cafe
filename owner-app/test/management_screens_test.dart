import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resturant/core/network/dio_client.dart';
import 'package:resturant/core/theme/app_theme.dart';
import 'package:resturant/features/home/store_status_card.dart';
import 'package:resturant/features/menu/menu_management_screen.dart';
import 'package:resturant/features/reports/reports_screen.dart';

/// Answers requests from a path -> JSON map and records what was sent.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.routes);

  final Map<String, Object> routes;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = routes['${options.method} ${options.path}'] ?? routes[options.path] ?? {};
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Widget _app(_FakeAdapter adapter, Widget home) {
  final dio = Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;
  return ProviderScope(
    overrides: [dioProvider.overrideWithValue(dio)],
    child: MaterialApp(theme: AppTheme.light(), home: home),
  );
}

Map<String, Object?> _dish(String id, String cat, String name, {bool available = true}) => {
      'id': id,
      'category_id': cat,
      'name': name,
      'base_price_paise': 15000,
      'dietary_type': 'VEG',
      'is_available': available,
    };

void main() {
  testWidgets('Menu groups dishes by category, searches, and filters out of stock', (
    tester,
  ) async {
    final adapter = _FakeAdapter({
      '/owner/categories': [
        {'id': 'c2', 'name': 'Drinks', 'sort_order': 2},
        {'id': 'c1', 'name': 'Starters', 'sort_order': 1},
      ],
      '/owner/menu-items': [
        _dish('d1', 'c1', 'Paneer Tikka'),
        _dish('d2', 'c2', 'Masala Chai'),
        _dish('d3', 'c2', 'Cold Coffee', available: false),
      ],
    });
    await tester.pumpWidget(_app(adapter, const MenuManagementScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Starters (1)'), findsOneWidget);
    expect(find.text('Drinks (2)'), findsOneWidget);
    expect(find.text('Out of stock (1)'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Search dishes'), 'chai');
    await tester.pump();
    expect(find.text('Masala Chai'), findsOneWidget);
    expect(find.text('Paneer Tikka'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    await tester.tap(find.text('Out of stock (1)'));
    await tester.pump();
    expect(find.text('Cold Coffee'), findsOneWidget);
    expect(find.text('Masala Chai'), findsNothing);
  });

  testWidgets('Reports ask the server for the chosen date range', (tester) async {
    final adapter = _FakeAdapter({
      '/owner/reports/sales': {
        'total_orders': 3,
        'total_revenue_paise': 90000,
        'daily_sales': const [],
        'monthly_sales': const [],
        'orders_by_type': const [],
        'payment_breakdown': const {},
        'best_selling_items': const [],
      },
    });
    await tester.pumpWidget(_app(adapter, const ReportsScreen()));
    await tester.pumpAndSettle();

    expect(adapter.requests.last.queryParameters['range_days'], 30);
    expect(find.text('Sales per Day'), findsOneWidget);

    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    expect(adapter.requests.last.queryParameters['range_days'], 7);

    await tester.tap(find.text('All time'));
    await tester.pumpAndSettle();
    expect(adapter.requests.last.queryParameters.containsKey('range_days'), isFalse);
    expect(find.text('Sales by Month'), findsOneWidget);
  });

  testWidgets('Store switch asks before pausing and sends the new setting', (tester) async {
    final adapter = _FakeAdapter({
      'GET /owner/restaurant': {'id': 'r1', 'name': 'Royal', 'is_accepting_orders': true},
    });
    await tester.pumpWidget(_app(adapter, const Scaffold(body: StoreStatusCard())));
    await tester.pumpAndSettle();
    expect(find.text('Open · taking new orders'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Stop taking new orders?'), findsOneWidget);
    await tester.tap(find.text('Pause Orders'));
    await tester.pumpAndSettle();

    final patch = adapter.requests.last;
    expect(patch.method, 'PATCH');
    expect(patch.data, {'is_accepting_orders': false});
    expect(find.text('Paused · not taking orders'), findsOneWidget);
  });
}
