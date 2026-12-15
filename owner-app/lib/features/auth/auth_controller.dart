import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/dio_client.dart';
import '../../core/notifications/order_alert_service.dart';
import '../../core/storage/token_storage.dart';
import '../../models/owner_models.dart';

final authControllerProvider = AsyncNotifierProvider<AuthController, OwnerUser?>(
  AuthController.new,
);

class AuthController extends AsyncNotifier<OwnerUser?> {
  @override
  Future<OwnerUser?> build() async {
    ref.listen<int>(sessionExpiredProvider, (_, _) {
      state = const AsyncData(null);
    });

    final storage = ref.read(tokenStorageProvider);
    final access = await storage.readAccessToken();
    if (access == null || access.isEmpty) {
      return null;
    }

    try {
      final resp = await ref.read(dioProvider).get('/auth/me');
      final user = OwnerUser.fromJson(resp.data as Map<String, dynamic>);
      await ref.read(orderAlertServiceProvider).syncFcmTokenWithBackend();
      return user;
    } catch (_) {
      await storage.clearTokens();
      return null;
    }
  }

  Future<void> login({required String email, required String password}) async {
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
      final user = OwnerUser.fromJson(data['user'] as Map<String, dynamic>);
      await ref.read(orderAlertServiceProvider).syncFcmTokenWithBackend();
      return user;
    });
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
