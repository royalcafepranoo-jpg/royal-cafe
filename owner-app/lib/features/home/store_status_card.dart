import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/dio_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/state_views.dart';
import '../../models/management_models.dart';

/// Open/closed switch for new customer orders (the restaurant's
/// `is_accepting_orders` setting). Orders already placed are not affected.
class StoreStatusCard extends ConsumerStatefulWidget {
  const StoreStatusCard({super.key});

  @override
  ConsumerState<StoreStatusCard> createState() => _StoreStatusCardState();
}

class _StoreStatusCardState extends ConsumerState<StoreStatusCard> {
  bool? _accepting;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final resp = await ref.read(dioProvider).get('/owner/restaurant');
      if (!mounted) return;
      final cfg = RestaurantConfigModel.fromJson(resp.data as Map<String, dynamic>);
      setState(() => _accepting = cfg.isAcceptingOrders);
    } catch (e) {
      if (mounted) setState(() => _error = extractApiError(e));
    }
  }

  Future<void> _setAccepting(bool value) async {
    if (!value) {
      final confirmed = await showConfirmDialog(
        context,
        title: 'Stop taking new orders?',
        message: 'Customers will not be able to place orders on the website until you '
            'turn this back on. Orders already placed are not affected.',
        confirmLabel: 'Pause Orders',
        destructive: true,
      );
      if (!confirmed) return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(dioProvider).patch('/owner/restaurant', data: {'is_accepting_orders': value});
      if (!mounted) return;
      setState(() => _accepting = value);
      messenger.showSnackBar(
        SnackBar(
          content: Text(value ? 'Open · taking new orders' : 'Paused · not taking new orders'),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accepting = _accepting;

    if (accepting == null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.storefront_outlined),
          title: const Text('Taking new orders'),
          subtitle: Text(_error ?? 'Checking…'),
          trailing: _error != null
              ? IconButton(
                  tooltip: 'Retry',
                  icon: const Icon(Icons.refresh),
                  onPressed: _load,
                )
              : const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
        ),
      );
    }

    return Card(
      color: accepting ? null : const Color(0xFFFEF2F2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        side: BorderSide(color: accepting ? AppColors.border : AppColors.danger),
      ),
      child: SwitchListTile(
        secondary: Icon(
          accepting ? Icons.storefront : Icons.store_mall_directory_outlined,
          color: accepting ? AppColors.success : AppColors.danger,
        ),
        title: Text(
          accepting ? 'Open · taking new orders' : 'Paused · not taking orders',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          accepting
              ? 'Turn off to pause website orders when the kitchen is full or closed'
              : 'Customers cannot order right now. Turn on to reopen.',
        ),
        value: accepting,
        onChanged: _busy ? null : _setAccepting,
      ),
    );
  }
}
