import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Kitchen mode: larger text and the screen never sleeps, for a phone or
/// tablet that stays on the counter during service. Saved on the device.
final kitchenModeProvider = NotifierProvider<KitchenModeController, bool>(
  KitchenModeController.new,
);

/// How much bigger text gets in kitchen mode.
const double kKitchenTextScale = 1.2;

class KitchenModeController extends Notifier<bool> {
  static const _key = 'kitchen_mode_enabled';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  bool build() {
    Future.microtask(_restore);
    return false;
  }

  Future<void> _restore() async {
    try {
      final saved = await _storage.read(key: _key);
      if (saved == 'true') await set(true, persist: false);
    } catch (_) {
      // Storage unavailable (tests, web): keep the default.
    }
  }

  Future<void> set(bool enabled, {bool persist = true}) async {
    state = enabled;
    // Not awaited: the bigger text applies right away even if the platform
    // is slow to answer or doesn't support keeping the screen on.
    unawaited(WakelockPlus.toggle(enable: enabled).catchError((Object _) {}));
    if (persist) {
      try {
        await _storage.write(key: _key, value: '$enabled');
      } catch (_) {}
    }
  }
}

/// Wraps the app so kitchen mode scales all text.
class KitchenModeScaler extends ConsumerWidget {
  const KitchenModeScaler({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(kitchenModeProvider)) return child;
    final mq = MediaQuery.of(context);
    final base = mq.textScaler.scale(1);
    return MediaQuery(
      data: mq.copyWith(textScaler: TextScaler.linear(base * kKitchenTextScale)),
      child: child,
    );
  }
}
