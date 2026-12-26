import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resturant/core/network/dio_client.dart';
import 'package:resturant/core/notifications/order_alert_service.dart';
import 'package:resturant/core/storage/token_storage.dart';
import 'package:resturant/core/utils/formatters.dart';
import 'package:resturant/features/auth/auth_controller.dart';
import 'package:resturant/main.dart';

class _InMemoryTokenStorage implements TokenStorage {
  _InMemoryTokenStorage([this._access, this._refresh]);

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

class _FakeAlertService extends Fake implements OrderAlertService {
  @override
  Future<void> syncFcmTokenWithBackend([String? explicitToken]) async {}
}

class _FakeProfileCache extends OwnerProfileCache {
  _FakeProfileCache(this.profile);

  Map<String, dynamic>? profile;

  @override
  Future<Map<String, dynamic>?> read() async => profile;

  @override
  Future<void> save(Map<String, dynamic> value) async => profile = value;

  @override
  Future<void> clear() async => profile = null;
}

const _savedProfile = <String, dynamic>{
  'id': 'u1',
  'restaurant_id': 'r1',
  'full_name': 'Saved Name',
  'email': 'owner@example.test',
  'phone': null,
  'role': 'OWNER',
  'is_active': true,
};

class _SequencedAdapter implements HttpClientAdapter {
  _SequencedAdapter(this._handlers);

  final List<Future<ResponseBody> Function(RequestOptions)> _handlers;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final idx = calls < _handlers.length ? calls : _handlers.length - 1;
    calls++;
    return _handlers[idx](options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('extractApiError', () {
    test('formats backend JSON error message', () {
      final err = DioException(
        requestOptions: RequestOptions(path: '/auth/login'),
        response: Response(
          requestOptions: RequestOptions(path: '/auth/login'),
          statusCode: 401,
          data: {
            'error': {'message': 'Invalid email or password.'},
          },
        ),
        type: DioExceptionType.badResponse,
      );
      expect(extractApiError(err), 'Invalid email or password.');
    });

    test('distinguishes cold-start timeouts from connectionError and 503 HTML', () {
      final timeoutErr = DioException(
        requestOptions: RequestOptions(path: '/owner/orders'),
        type: DioExceptionType.receiveTimeout,
      );
      expect(extractApiError(timeoutErr), contains('waking up'));

      final connErr = DioException(
        requestOptions: RequestOptions(path: '/owner/orders'),
        type: DioExceptionType.connectionError,
      );
      expect(extractApiError(connErr), contains('internet connection'));

      final waking503 = DioException(
        requestOptions: RequestOptions(path: '/owner/orders'),
        response: Response(
          requestOptions: RequestOptions(path: '/owner/orders'),
          statusCode: 503,
          data: '<html>Service Unavailable</html>',
        ),
        type: DioExceptionType.badResponse,
      );
      expect(extractApiError(waking503), contains('HTTP 503'));
    });
  });

  group('RetryOnTransientInterceptor', () {
    test('retries GET once on 503 and resolves when second attempt succeeds', () async {
      final adapter = _SequencedAdapter([
        (_) async => ResponseBody.fromString('Service waking', 503),
        (_) async => ResponseBody.fromString(
              jsonEncode({'ok': true}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            ),
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))
        ..httpClientAdapter = adapter;
      dio.interceptors.add(RetryOnTransientInterceptor(dio: dio, retryDelay: Duration.zero));

      final resp = await dio.get<Map<String, dynamic>>('/owner/restaurant');
      expect(resp.statusCode, 200);
      expect(resp.data?['ok'], true);
      expect(adapter.calls, 2);
    });

    test('retries POST /auth/login once on connectionTimeout', () async {
      final adapter = _SequencedAdapter([
        (opts) async => throw DioException(
              requestOptions: opts,
              type: DioExceptionType.connectionTimeout,
            ),
        (_) async => ResponseBody.fromString(
              jsonEncode({'access_token': 'abc'}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            ),
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))
        ..httpClientAdapter = adapter;
      dio.interceptors.add(RetryOnTransientInterceptor(dio: dio, retryDelay: Duration.zero));

      final resp = await dio.post<Map<String, dynamic>>('/auth/login');
      expect(resp.statusCode, 200);
      expect(resp.data?['access_token'], 'abc');
      expect(adapter.calls, 2);
    });

    test('does not retry non-idempotent POST endpoints', () async {
      final adapter = _SequencedAdapter([
        (_) async => ResponseBody.fromString('Service Unavailable', 503),
        (_) async => ResponseBody.fromString('{}', 200),
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))
        ..httpClientAdapter = adapter;
      dio.interceptors.add(RetryOnTransientInterceptor(dio: dio, retryDelay: Duration.zero));

      await expectLater(
        dio.post<dynamic>('/owner/orders/123/accept'),
        throwsA(isA<DioException>()),
      );
      expect(adapter.calls, 1);
    });

    test('retries GET across multiple 502 wake-up responses before succeeding', () async {
      final adapter = _SequencedAdapter([
        (_) async => ResponseBody.fromString('Bad Gateway', 502),
        (_) async => ResponseBody.fromString('Bad Gateway', 502),
        (_) async => ResponseBody.fromString('Bad Gateway', 502),
        (_) async => ResponseBody.fromString(
              jsonEncode({'ok': true}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            ),
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;
      dio.interceptors.add(
        RetryOnTransientInterceptor(
          dio: dio,
          retryDelays: const [Duration.zero, Duration.zero, Duration.zero, Duration.zero],
        ),
      );

      final resp = await dio.get<Map<String, dynamic>>('/owner/orders');
      expect(resp.statusCode, 200);
      expect(resp.data?['ok'], true);
      expect(adapter.calls, 4);
    });
  });

  group('AuthController session restore', () {
    test('preserves tokens on transient 503/timeout instead of logging owner out', () async {
      final storage = _InMemoryTokenStorage('acc-1', 'ref-1');
      final adapter = _SequencedAdapter([
        (_) async => ResponseBody.fromString('Starting up', 503),
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          tokenStorageProvider.overrideWithValue(storage),
          dioProvider.overrideWithValue(dio),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(authControllerProvider.future),
        throwsA(isA<DioException>()),
      );
      expect(await storage.readAccessToken(), 'acc-1');
      expect(await storage.readRefreshToken(), 'ref-1');
    });

    test('clears tokens when server rejects with 401', () async {
      final storage = _InMemoryTokenStorage('acc-1', 'ref-1');
      final adapter = _SequencedAdapter([
        (_) async => ResponseBody.fromString('Unauthorized', 401),
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          tokenStorageProvider.overrideWithValue(storage),
          dioProvider.overrideWithValue(dio),
        ],
      );
      addTearDown(container.dispose);

      final user = await container.read(authControllerProvider.future);
      expect(user, isNull);
      expect(await storage.readAccessToken(), isNull);
      expect(await storage.readRefreshToken(), isNull);
    });

    test('opens with the saved profile while the server is still waking', () async {
      final reply = Completer<ResponseBody>();
      final cache = _FakeProfileCache(_savedProfile);
      final adapter = _SequencedAdapter([(_) => reply.future]);
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          tokenStorageProvider.overrideWithValue(_InMemoryTokenStorage('acc-1', 'ref-1')),
          ownerProfileCacheProvider.overrideWithValue(cache),
          orderAlertServiceProvider.overrideWithValue(_FakeAlertService()),
          dioProvider.overrideWithValue(dio),
        ],
      );
      addTearDown(container.dispose);

      final user = await container.read(authControllerProvider.future);
      expect(user?.fullName, 'Saved Name');

      reply.complete(ResponseBody.fromString(
        jsonEncode({..._savedProfile, 'full_name': 'New Name'}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(container.read(authControllerProvider).value?.fullName, 'New Name');
      expect(cache.profile?['full_name'], 'New Name');
    });

    test('signs out when the server rejects a session opened from the saved profile', () async {
      final storage = _InMemoryTokenStorage('acc-1', 'ref-1');
      final cache = _FakeProfileCache(_savedProfile);
      final adapter = _SequencedAdapter([
        (_) async => ResponseBody.fromString('Unauthorized', 401),
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          tokenStorageProvider.overrideWithValue(storage),
          ownerProfileCacheProvider.overrideWithValue(cache),
          orderAlertServiceProvider.overrideWithValue(_FakeAlertService()),
          dioProvider.overrideWithValue(dio),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authControllerProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(container.read(authControllerProvider).value, isNull);
      expect(await storage.readAccessToken(), isNull);
      expect(cache.profile, isNull);
    });

    testWidgets('OwnerApp shows Retry and preserves tokens when startup /auth/me fails with 503', (tester) async {
      final storage = _InMemoryTokenStorage('acc-1', 'ref-1');
      final adapter = _SequencedAdapter([
        (_) async => ResponseBody.fromString('Starting up', 503),
      ]);
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = adapter;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tokenStorageProvider.overrideWithValue(storage),
            ownerProfileCacheProvider.overrideWithValue(_FakeProfileCache(null)),
            dioProvider.overrideWithValue(dio),
            plainDioProvider.overrideWithValue(dio),
          ],
          child: const OwnerApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Sign in with another account'), findsOneWidget);
      expect(await storage.readAccessToken(), 'acc-1');
      expect(await storage.readRefreshToken(), 'ref-1');
    });
  });
}
