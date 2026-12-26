import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notifications/order_alert_service.dart';
import '../../core/settings/kitchen_mode.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_controller.dart';
import '../dashboard/dashboard_screen.dart';
import '../delivery/delivery_zones_screen.dart';
import '../menu/menu_management_screen.dart';
import '../orders/incoming_order_screen.dart';
import '../orders/orders_controller.dart';
import '../orders/order_detail_screen.dart';
import '../orders/orders_screen.dart';
import '../reports/reports_screen.dart';
import '../tables/tables_qr_screen.dart';
import 'store_status_card.dart';

class OwnerShell extends ConsumerStatefulWidget {
  const OwnerShell({super.key});

  @override
  ConsumerState<OwnerShell> createState() => _OwnerShellState();
}

class _OwnerShellState extends ConsumerState<OwnerShell> with WidgetsBindingObserver {
  int _tabIndex = 0;
  int _ordersFilterIndex = 0;
  bool _canFullScreenIntent = true;
  bool _ignoringBattery = true;
  String? _wideSelectedOrderId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() async {
      final alertService = ref.read(orderAlertServiceProvider);
      await alertService.initialize(
        onOrderNotificationTap: (_) {
          if (mounted) {
            setState(() {
              _tabIndex = 1;
              _ordersFilterIndex = 0;
            });
          }
        },
      );
      unawaited(alertService.syncFcmTokenWithBackend());
      await _refreshPermissionFlags();
      await ref.read(ordersControllerProvider.notifier).startSync();
    });
  }

  Future<void> _refreshPermissionFlags() async {
    final alertService = ref.read(orderAlertServiceProvider);
    final fullScreen = await alertService.canUseFullScreenIntent();
    final battery = await alertService.isIgnoringBatteryOptimizations();
    if (!mounted) return;
    setState(() {
      _canFullScreenIntent = fullScreen;
      _ignoringBattery = battery;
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
      _refreshPermissionFlags();
      ref.read(ordersControllerProvider.notifier).refreshAll(alertOnNewPending: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ordersState = ref.watch(ordersControllerProvider);
    final incomingAlerts = ref.watch(incomingOrderAlertQueueProvider);
    final user = ref.watch(authControllerProvider).valueOrNull;
    final pendingCount = ordersState.dashboard.pendingCount;
    final kitchenMode = ref.watch(kitchenModeProvider);
    // Tablets and landscape: side rail, and orders list beside the open order.
    final isWide = MediaQuery.sizeOf(context).width >= 840;

    final title = switch (_tabIndex) {
      0 => 'Dashboard',
      1 => 'Orders',
      _ => 'Manage',
    };

    final Widget tabBody = IndexedStack(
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
          if (isWide)
            Row(
              children: [
                SizedBox(
                  width: 420,
                  child: OrdersScreen(
                    initialFilterIndex: _ordersFilterIndex,
                    selectedOrderId: _wideSelectedOrderId,
                    onOpenOrder: (id) => setState(() => _wideSelectedOrderId = id),
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: _wideSelectedOrderId == null
                      ? const Center(
                          child: Text(
                            'Select an order to see it here',
                            style: TextStyle(color: AppColors.muted),
                          ),
                        )
                      : OrderDetailScreen(
                          key: ValueKey(_wideSelectedOrderId),
                          orderId: _wideSelectedOrderId!,
                        ),
                ),
              ],
            )
          else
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
              const StoreStatusCard(),
              const SizedBox(height: 16),
              Card(
                child: SwitchListTile(
                  secondary: const Icon(Icons.soup_kitchen_outlined),
                  title: const Text('Kitchen mode', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Bigger text, and the screen stays on during service'),
                  value: kitchenMode,
                  onChanged: (v) => ref.read(kitchenModeProvider.notifier).set(v),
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
              const SizedBox(height: 16),
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
                      child: Text(
                        'Order Alarm & Lock-Screen Alerts',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ),
                    ListTile(
                      leading: Icon(
                        _canFullScreenIntent
                            ? Icons.notifications_active
                            : Icons.notification_important_outlined,
                        color: _canFullScreenIntent ? AppColors.success : AppColors.danger,
                      ),
                      title: const Text('Full-Screen Lock-Screen Alerts'),
                      subtitle: Text(
                        _canFullScreenIntent
                            ? 'Enabled · New orders wake & block screen over lock screen'
                            : 'Tap to allow full-screen order alerts when phone is locked',
                      ),
                      trailing: _canFullScreenIntent
                          ? const Icon(Icons.check_circle, color: AppColors.success)
                          : const Icon(Icons.open_in_new),
                      onTap: () => ref
                          .read(orderAlertServiceProvider)
                          .openFullScreenIntentSettings(),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(
                        _ignoringBattery ? Icons.battery_saver : Icons.battery_alert_outlined,
                        color: _ignoringBattery ? AppColors.success : AppColors.accent,
                      ),
                      title: const Text('Unrestricted Background Battery'),
                      subtitle: Text(
                        _ignoringBattery
                            ? 'Enabled · Instant wake even when screen is off'
                            : 'Tap to set Royal Cafe to Unrestricted battery usage',
                      ),
                      trailing: _ignoringBattery
                          ? const Icon(Icons.check_circle, color: AppColors.success)
                          : const Icon(Icons.open_in_new),
                      onTap: () => ref
                          .read(orderAlertServiceProvider)
                          .openBatteryOptimizationSettings(),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.ring_volume, color: AppColors.accent),
                      title: const Text('Test Continuous Order Ring'),
                      subtitle: const Text(
                        'Preview full-screen blocking Accept / Reject screen & alarm',
                      ),
                      trailing: const Icon(Icons.play_arrow),
                      onTap: () => ref.read(orderAlertServiceProvider).triggerTestRing(),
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
      );

    final shellScaffold = Scaffold(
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
      body: isWide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _tabIndex,
                  onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
                  labelType: NavigationRailLabelType.all,
                  backgroundColor: Colors.white,
                  indicatorColor: AppColors.goldSoft,
                  selectedIconTheme: const IconThemeData(color: AppColors.accent),
                  destinations: [
                    const NavigationRailDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      selectedIcon: Icon(Icons.dashboard),
                      label: Text('Dashboard'),
                    ),
                    NavigationRailDestination(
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
                      label: const Text('Orders'),
                    ),
                    const NavigationRailDestination(
                      icon: Icon(Icons.tune_outlined),
                      selectedIcon: Icon(Icons.tune),
                      label: Text('Manage'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: tabBody),
              ],
            )
          : tabBody,
      bottomNavigationBar: isWide ? null : NavigationBar(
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

    if (incomingAlerts.isEmpty) {
      return shellScaffold;
    }

    return Stack(
      children: [
        shellScaffold,
        const Positioned.fill(child: IncomingOrderBlockingOverlay()),
      ],
    );
  }
}
