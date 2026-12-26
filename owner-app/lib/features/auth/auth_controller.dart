import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/dio_client.dart';
import '../../core/notifications/order_alert_service.dart';
import '../../core/storage/token_storage.dart';
import '../../models/owner_models.dart';

final authControllerProvider = AsyncNotifierProvider<AuthController, OwnerUser?>(
  AuthController.new,
);

class AuthController extends AsyncNotifier<OwnerUser?> {
  bool _hasSavedSession = false;

  /// Changes on every sign-in and sign-out, so a late profile check from an
  /// earlier session is ignored.
  int _sessionId = 0;

  bool get hasSavedSession => _hasSavedSession;

  @override
  Future<OwnerUser?> build() async {
    final sessionId = ++_sessionId;
    ref.listen<int>(sessionExpiredProvider, (_, _) {
      _endSession();
      state = const AsyncData(null);
    });

    final storage = ref.read(tokenStorageProvider);
    final access = await storage.readAccessToken();
    final refresh = await storage.readRefreshToken();
    final hasTokens = (access != null && access.isNotEmpty) || (refresh != null && refresh.isNotEmpty);
    _hasSavedSession = hasTokens;
    if (!hasTokens) {
      return null;
    }

    // Open straight away with the saved profile and check it in the background.
    final savedUser = _parseProfile(await ref.read(ownerProfileCacheProvider).read());
    if (savedUser != null) {
      unawaited(Future(() => _verifySavedSession(sessionId)));
      return savedUser;
    }

    try {
      final resp = await ref.read(dioProvider).get('/auth/me');
      return _acceptProfile(resp.data as Map<String, dynamic>);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401 || status == 403) {
        _endSession();
        await storage.clearTokens();
        return null;
      }
      // Preserve saved tokens across transient cold-start timeouts / offline launches.
      rethrow;
    } catch (_) {
      _endSession();
      await storage.clearTokens();
      return null;
    }
  }

  OwnerUser? _parseProfile(Map<String, dynamic>? json) {
    if (json == null) return null;
    try {
      return OwnerUser.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  OwnerUser _acceptProfile(Map<String, dynamic> json) {
    final user = OwnerUser.fromJson(json);
    unawaited(ref.read(ownerProfileCacheProvider).save(json));
    unawaited(ref.read(orderAlertServiceProvider).syncFcmTokenWithBackend());
    return user;
  }

  void _endSession() {
    _sessionId++;
    _hasSavedSession = false;
    unawaited(ref.read(ownerProfileCacheProvider).clear());
  }

  Future<void> _verifySavedSession(int sessionId) async {
    if (sessionId != _sessionId) return;
    try {
      final resp = await ref.read(dioProvider).get('/auth/me');
      if (sessionId != _sessionId) return;
      state = AsyncData(_acceptProfile(resp.data as Map<String, dynamic>));
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (sessionId != _sessionId || (status != 401 && status != 403)) return;
      _endSession();
      await ref.read(tokenStorageProvider).clearTokens();
      state = const AsyncData(null);
    } catch (_) {
      // Unreadable reply: keep the saved profile, the orders screen reports errors.
    }
  }

  Future<void> login({required String email, required String password}) async {
    _endSession();
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final resp = await ref.read(plainDioProvider).post(
        '/auth/login',
        data: {'email': email.trim(), 'password': password},
      );
      final data = resp.data as Map<String, dynamic>;
      await ref.read(tokenStorageProvider).saveTokens(
            accessToken: data['access_token'] as String,
            refreshToken: data['refresh_token'] as String,
          );
      _hasSavedSession = true;
      return _acceptProfile(data['user'] as Map<String, dynamic>);
    });
  }

  Future<void> clearLocalSession() async {
    _endSession();
    await ref.read(tokenStorageProvider).clearTokens();
    state = const AsyncData(null);
  }

  Future<String> requestPasswordReset(String email) async {
    final resp = await ref.read(plainDioProvider).post(
      '/auth/password-reset/request',
      data: {'email': email.trim()},
    );
    final data = resp.data as Map<String, dynamic>;
    return data['message'] as String? ?? 'Reset instructions issued.';
  }

  Future<String> confirmPasswordReset({
    required String token,
    required String newPassword,
  }) async {
    final resp = await ref.read(plainDioProvider).post(
      '/auth/password-reset/confirm',
      data: {'token': token.trim(), 'new_password': newPassword},
    );
    final data = resp.data as Map<String, dynamic>;
    return data['message'] as String? ?? 'Password updated.';
  }

  Future<void> logout() async {
    _endSession();
    final alertService = ref.read(orderAlertServiceProvider);
    final fcmToken = alertService.currentFcmToken;
    try {
      await ref.read(dioProvider).post(
            '/auth/logout',
            data: fcmToken != null ? {'fcm_token': fcmToken} : null,
          );
    } catch (_) {
      // Clear local session regardless of network availability
    }
    await ref.read(tokenStorageProvider).clearTokens();
    state = const AsyncData(null);
  }
}
