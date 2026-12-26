import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/settings/kitchen_mode.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/formatters.dart';
import 'core/widgets/state_views.dart';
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
    final hasSavedSession = ref.read(authControllerProvider.notifier).hasSavedSession;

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
        AsyncError(:final error) when hasSavedSession => _StartupReconnectScreen(
            message: extractApiError(error),
            onRetry: () => ref.invalidate(authControllerProvider),
            onSignOut: () => ref.read(authControllerProvider.notifier).clearLocalSession(),
          ),
        _ => const LoginScreen(),
      },
    );
  }
}

class _StartupReconnectScreen extends StatelessWidget {
  const _StartupReconnectScreen({
    required this.message,
    required this.onRetry,
    required this.onSignOut,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ErrorView(message: message, onRetry: onRetry),
            TextButton(
              onPressed: onSignOut,
              child: const Text('Sign in with another account'),
            ),
          ],
        ),
      ),
    );
  }
}
