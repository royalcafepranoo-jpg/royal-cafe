import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../storage/token_storage.dart';

BaseOptions _createBaseDioOptions() => BaseOptions(
      baseUrl: AppConfig.normalizedApiBaseUrl,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 65),
      sendTimeout: const Duration(seconds: 30),
      headers: const {'Content-Type': 'application/json'},
    );

final plainDioProvider = Provider<Dio>((ref) {
  final dio = Dio(_createBaseDioOptions());
  dio.interceptors.add(RetryOnTransientInterceptor(dio: dio));
  return dio;
});

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(_createBaseDioOptions());
  dio.interceptors.addAll([
    RetryOnTransientInterceptor(dio: dio),
    AuthQueuedInterceptor(ref: ref),
  ]);
  return dio;
});

/// Retries idempotent (and safe auth) requests across Render's cold-start
/// window (~40s) when the server returns 502/503/504 or drops connections.
class RetryOnTransientInterceptor extends Interceptor {
  RetryOnTransientInterceptor({
    required this.dio,
    Duration? retryDelay,
    List<Duration>? retryDelays,
  }) : retryDelays = retryDelays ??
            (retryDelay != null ? [retryDelay] : _defaultRetryDelays);

  final Dio dio;
  final List<Duration> retryDelays;

  static const List<Duration> _defaultRetryDelays = [
    Duration(seconds: 3),
    Duration(seconds: 5),
    Duration(seconds: 7),
    Duration(seconds: 10),
    Duration(seconds: 12),
  ];
  static const _retryCountKey = '__retryCount';

  bool _isRetryableRequest(RequestOptions options) {
    final method = options.method.toUpperCase();
    if (method == 'GET' || method == 'HEAD' || method == 'OPTIONS') {
      return true;
    }
    return method == 'POST' &&
        (options.path.endsWith('/auth/login') ||
            options.path.endsWith('/auth/refresh') ||
            options.path.endsWith('/auth/fcm-token'));
  }

  bool _isTransientError(DioException err) {
    if (err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.receiveTimeout ||
        err.type == DioExceptionType.connectionError) {
      return true;
    }
    final status = err.response?.statusCode;
    return status == 502 || status == 503 || status == 504;
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    final attempt = (options.extra[_retryCountKey] as int?) ?? 0;
    // Receive timeouts already waited ~65s, so only retry those once.
    final maxAttempts = err.type == DioExceptionType.receiveTimeout ? 1 : retryDelays.length;

    if (attempt < maxAttempts &&
        options.cancelToken?.isCancelled != true &&
        _isRetryableRequest(options) &&
        _isTransientError(err)) {
      options.extra[_retryCountKey] = attempt + 1;
      final delay = retryDelays[attempt];
      if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
      }
      if (options.cancelToken?.isCancelled == true) {
        return super.onError(err, handler);
      }
      try {
        final response = await dio.fetch<dynamic>(options);
        return handler.resolve(response);
      } on DioException catch (retryErr) {
        return super.onError(retryErr, handler);
      }
    }
    super.onError(err, handler);
  }
}

final sessionExpiredProvider = StateProvider<int>((ref) => 0);

class AuthQueuedInterceptor extends QueuedInterceptor {
  AuthQueuedInterceptor({required this.ref});

  final Ref ref;
  bool _isRefreshing = false;
  Completer<bool>? _refreshCompleter;

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    final token = await ref.read(tokenStorageProvider).readAccessToken();
    if (token != null && token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    super.onRequest(options, handler);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    if (err.response?.statusCode == 401 && !err.requestOptions.path.contains('/auth/login')) {
      final refreshed = await _refreshSingleFlight();
      if (refreshed) {
        try {
          final newToken = await ref.read(tokenStorageProvider).readAccessToken();
          final retryOptions = err.requestOptions;
          retryOptions.headers['Authorization'] = 'Bearer $newToken';
          final response = await ref.read(plainDioProvider).fetch(retryOptions);
          return handler.resolve(response);
        } catch (retryErr) {
          if (retryErr is DioException) {
            return super.onError(retryErr, handler);
          }
        }
      } else {
        await ref.read(tokenStorageProvider).clearTokens();
        ref.read(sessionExpiredProvider.notifier).state++;
      }
    }
    super.onError(err, handler);
  }

  Future<bool> _refreshSingleFlight() async {
    if (_isRefreshing) {
      return await _refreshCompleter?.future ?? false;
    }

    _isRefreshing = true;
    _refreshCompleter = Completer<bool>();

    try {
      final storage = ref.read(tokenStorageProvider);
      final refreshToken = await storage.readRefreshToken();
      if (refreshToken == null || refreshToken.isEmpty) {
        _isRefreshing = false;
        _refreshCompleter?.complete(false);
        return false;
      }

      final resp = await ref.read(plainDioProvider).post(
        '/auth/refresh',
        data: {'refresh_token': refreshToken},
      );
      if (resp.statusCode == 200 && resp.data is Map<String, dynamic>) {
        final data = resp.data as Map<String, dynamic>;
        final access = data['access_token'] as String?;
        final refresh = data['refresh_token'] as String?;
        if (access != null && refresh != null) {
          await storage.saveTokens(accessToken: access, refreshToken: refresh);
          _isRefreshing = false;
          _refreshCompleter?.complete(true);
          return true;
        }
      }
      _isRefreshing = false;
      _refreshCompleter?.complete(false);
      return false;
    } catch (_) {
      _isRefreshing = false;
      _refreshCompleter?.complete(false);
      return false;
    }
  }
}
