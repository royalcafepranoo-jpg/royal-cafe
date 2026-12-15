import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/settings/kitchen_mode.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/home/owner_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: OwnerApp()));
}

class OwnerApp extends ConsumerWidget {
  const OwnerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);

    return MaterialApp(
      title: 'Royal Cafe and Restaurant',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      builder: (context, child) => KitchenModeScaler(child: child ?? const SizedBox.shrink()),
      home: switch (authState) {
        AsyncData(:final value) when value != null => const OwnerShell(),
        AsyncLoading() when !authState.hasValue => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
        _ => const LoginScreen(),
      },
    );
  }
}
