import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../storage/token_storage.dart';

final plainDioProvider = Provider<Dio>((ref) {
  return Dio(
    BaseOptions(
      baseUrl: AppConfig.normalizedApiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {'Content-Type': 'application/json'},
    ),
  );
});

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: AppConfig.normalizedApiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {'Content-Type': 'application/json'},
    ),
  );
  dio.interceptors.add(AuthQueuedInterceptor(ref: ref));
  return dio;
});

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
