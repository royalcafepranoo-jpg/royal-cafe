import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notifications/order_alert_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../orders/orders_controller.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key, required this.onJumpToOrdersTab});

  final void Function(int orderFilterIndex) onJumpToOrdersTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(ordersControllerProvider);
    final dash = state.dashboard;

    return RefreshIndicator(
      onRefresh: () => ref.read(ordersControllerProvider.notifier).refreshAll(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Live Connection & Sync Status Strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 10,
                  color: state.isWsConnected ? AppColors.success : AppColors.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    state.isWsConnected
                        ? 'Live order stream connected'
                        : 'Polling active (reconnecting live stream...)',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    ref.read(orderAlertServiceProvider).triggerNewOrderAlert(
                          orderId: 'test-alert',
                          title: 'Test Order Alert',
                          body: 'Sound and vibration alert check succeeded.',
                          forceReplay: true,
                        );
                  },
                  icon: const Icon(Icons.notifications_active_outlined, size: 16),
                  label: const Text('Test Alert', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),

          if (dash.pendingCount > 0) ...[
            const SizedBox(height: 14),
            InkWell(
              onTap: () => onJumpToOrdersTab(0),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.notification_important_outlined, color: Colors.white, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${dash.pendingCount} ${dash.pendingCount == 1 ? 'order' : 'orders'} awaiting confirmation',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Tap to review and accept or reject now',
                            style: TextStyle(color: Color(0xFFFEF3C7), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios, color: Colors.white, size: 16),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MetricCard(
                  label: "Today's Orders",
                  value: '${dash.todayOrdersCount}',
                  icon: Icons.receipt_long_outlined,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MetricCard(
                  label: "Today's Sales",
                  value: formatInr(dash.todaySalesPaise),
                  icon: Icons.payments_outlined,
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          const Text(
            'Order Queue Overview',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
          const SizedBox(height: 10),

          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.55,
            children: [
              _QueueTile(
                title: 'New Orders',
                count: dash.pendingCount,
                color: AppColors.accent,
                onTap: () => onJumpToOrdersTab(0),
              ),
              _QueueTile(
                title: 'Preparing',
                count: dash.preparingCount,
                color: AppColors.info,
                onTap: () => onJumpToOrdersTab(1),
              ),
              _QueueTile(
                title: 'Ready / Dispatch',
                count: dash.readyCount,
                color: AppColors.success,
                onTap: () => onJumpToOrdersTab(2),
              ),
              _QueueTile(
                title: 'Completed',
                count: dash.completedCount,
                color: AppColors.muted,
                onTap: () => onJumpToOrdersTab(3),
              ),
            ],
          ),

          if (state.lastSyncedAt != null) ...[
            const SizedBox(height: 16),
            Text(
              'Last synced: ${formatOrderTime(state.lastSyncedAt!)}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.label, required this.value, required this.icon});

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.accent, size: 22),
            const SizedBox(height: 10),
            Text(
              value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          ],
        ),
      ),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    required this.title,
    required this.count,
    required this.color,
    required this.onTap,
  });

  final String title;
  final int count;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: color,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Icon(Icons.arrow_forward, size: 18, color: color),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
