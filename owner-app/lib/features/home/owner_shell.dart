import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notifications/order_alert_service.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_controller.dart';
import '../dashboard/dashboard_screen.dart';
import '../delivery/delivery_zones_screen.dart';
import '../menu/menu_management_screen.dart';
import '../orders/orders_controller.dart';
import '../orders/orders_screen.dart';
import '../reports/reports_screen.dart';
import '../tables/tables_qr_screen.dart';

class OwnerShell extends ConsumerStatefulWidget {
  const OwnerShell({super.key});

  @override
  ConsumerState<OwnerShell> createState() => _OwnerShellState();
}

class _OwnerShellState extends ConsumerState<OwnerShell> with WidgetsBindingObserver {
  int _tabIndex = 0;
  int _ordersFilterIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() async {
      await ref.read(orderAlertServiceProvider).initialize(
        onOrderNotificationTap: (_) {
          if (mounted) {
            setState(() {
              _tabIndex = 1;
              _ordersFilterIndex = 0;
            });
          }
        },
      );
      await ref.read(ordersControllerProvider.notifier).startSync();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(ordersControllerProvider.notifier).refreshAll(alertOnNewPending: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ordersState = ref.watch(ordersControllerProvider);
    final user = ref.watch(authControllerProvider).valueOrNull;
    final pendingCount = ordersState.dashboard.pendingCount;

    final title = switch (_tabIndex) {
      0 => 'Dashboard',
      1 => 'Orders',
      _ => 'Manage',
    };

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.gold, width: 1.5),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset('assets/images/royal_logo.jpg', fit: BoxFit.cover),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'ROYAL CAFE AND RESTAURANT',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: AppColors.accent,
                    ),
                  ),
                  Text(title, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Sync Orders',
            onPressed: () => ref.read(ordersControllerProvider.notifier).refreshAll(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          DashboardScreen(
            onJumpToOrdersTab: (filterIdx) {
              setState(() {
                _ordersFilterIndex = filterIdx;
                _tabIndex = 1;
              });
            },
          ),
          OrdersScreen(initialFilterIndex: _ordersFilterIndex),
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (user != null)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: AppColors.ink,
                      child: Icon(Icons.person_outline, color: Colors.white),
                    ),
                    title: Text(user.fullName, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('${user.email} · ${user.role}'),
                  ),
                ),
              const SizedBox(height: 16),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.restaurant_menu),
                      title: const Text('Menu Management'),
                      subtitle: const Text('Categories, dishes, photos, variants, availability'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const MenuManagementScreen()),
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.qr_code_2),
                      title: const Text('Tables & QR Codes'),
                      subtitle: const Text('Create tables, enable/disable, download QR cards'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const TablesQrScreen()),
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.map_outlined),
                      title: const Text('Delivery Polygon Zones'),
                      subtitle: const Text('Draw delivery map boundaries, fees & delivery orders'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const DeliveryZonesScreen()),
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.bar_chart),
                      title: const Text('Sales & Item Reports'),
                      subtitle: const Text('Daily/monthly sales, payment breakdown & top sellers'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const ReportsScreen()),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: const BorderSide(color: AppColors.danger),
                ),
                onPressed: () async {
                  ref.read(ordersControllerProvider.notifier).stopSync();
                  await ref.read(authControllerProvider.notifier).logout();
                },
                icon: const Icon(Icons.logout),
                label: const Text('Sign Out'),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: pendingCount > 0,
              label: Text('$pendingCount'),
              child: const Icon(Icons.receipt_long_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: pendingCount > 0,
              label: Text('$pendingCount'),
              child: const Icon(Icons.receipt_long),
            ),
            label: 'Orders',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune),
            label: 'Manage',
          ),
        ],
      ),
    );
  }
}
