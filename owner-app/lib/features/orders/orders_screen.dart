import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/visit_badge.dart';
import '../../core/widgets/state_views.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/order_labels.dart';
import '../../models/owner_models.dart';
import 'order_detail_screen.dart';
import 'orders_controller.dart';

/// The order list filters, in chip order. Shared so the counts on the chips
/// always match what each filter shows.
enum OrderFilter {
  newOrders('New', {'PENDING'}),
  preparing('Preparing', {'ACCEPTED', 'PREPARING'}),
  ready('Ready', {'READY', 'OUT_FOR_DELIVERY'}),
  completed('Completed', {'DELIVERED', 'COLLECTED', 'SERVED', 'REJECTED', 'CANCELLED'}),
  all('All', null);

  const OrderFilter(this.label, this.statuses);

  final String label;
  final Set<String>? statuses;

  bool matches(OwnerOrderModel order) => statuses?.contains(order.status) ?? true;
}

class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({
    super.key,
    this.initialFilterIndex = 0,
    this.onOpenOrder,
    this.selectedOrderId,
  });

  final int initialFilterIndex;

  /// When set (tablet layout), opening an order calls this instead of
  /// pushing a new screen.
  final ValueChanged<String>? onOpenOrder;

  /// Highlights this order's card (tablet layout).
  final String? selectedOrderId;

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  late int _filterIndex;
  Timer? _clock;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _filterIndex = widget.initialFilterIndex;
    // Keeps "4 min ago" and the prep countdowns current.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant OrdersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFilterIndex != widget.initialFilterIndex) {
      _filterIndex = widget.initialFilterIndex;
    }
  }

  void _openOrder(OwnerOrderModel order) {
    final onOpen = widget.onOpenOrder;
    if (onOpen != null) {
      onOpen(order.id);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => OrderDetailScreen(orderId: order.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ordersControllerProvider);
    final filter = OrderFilter.values[_filterIndex];
    final filtered = state.orders.where(filter.matches).toList();

    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            itemCount: OrderFilter.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final chipFilter = OrderFilter.values[index];
              final selected = index == _filterIndex;
              final count = state.orders.where(chipFilter.matches).length;
              // "All" and "Completed" grow all day, so a count there is noise.
              final showCount = chipFilter == OrderFilter.newOrders ||
                  chipFilter == OrderFilter.preparing ||
                  chipFilter == OrderFilter.ready;
              return ChoiceChip(
                label: Text(showCount ? '${chipFilter.label} ($count)' : chipFilter.label),
                selected: selected,
                selectedColor: AppColors.ink,
                labelStyle: TextStyle(
                  color: selected ? Colors.white : AppColors.ink,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
                onSelected: (_) => setState(() => _filterIndex = index),
              );
            },
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.read(ordersControllerProvider.notifier).refreshAll(),
            child: state.isLoading && state.orders.isEmpty
                ? const SkeletonList(itemCount: 4, itemHeight: 190)
                : filtered.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 80),
                          Icon(Icons.inbox_outlined, size: 48, color: AppColors.muted),
                          SizedBox(height: 12),
                          Text(
                            'No orders in this view',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final order = filtered[index];
                          return _OrderSummaryCard(
                            key: ValueKey(order.id),
                            order: order,
                            now: _now,
                            selected: order.id == widget.selectedOrderId,
                            onOpen: () => _openOrder(order),
                          );
                        },
                      ),
          ),
        ),
      ],
    );
  }
}

/// The one next step for an order, as shown on its card.
class _NextStep {
  const _NextStep(this.label, this.icon, {this.toStatus, this.color});

  /// Opens the order instead of changing status (needs a dialog there).
  const _NextStep.open(this.label, this.icon)
      : toStatus = null,
        color = null;

  final String label;
  final IconData icon;
  final String? toStatus;
  final Color? color;

  static _NextStep? forOrder(OwnerOrderModel order) {
    return switch (order.status) {
      'PENDING' => const _NextStep.open('Review & Accept', Icons.visibility_outlined),
      'ACCEPTED' => const _NextStep('Start Preparing', Icons.soup_kitchen_outlined,
          toStatus: 'PREPARING'),
      'PREPARING' => const _NextStep('Mark Ready', Icons.check_circle_outline,
          toStatus: 'READY', color: AppColors.success),
      'READY' => switch (order.orderType) {
          'DELIVERY' => const _NextStep.open('Dispatch Rider', Icons.delivery_dining_outlined),
          'TAKEAWAY' => const _NextStep('Mark Collected', Icons.shopping_bag_outlined,
              toStatus: 'COLLECTED', color: AppColors.success),
          _ => const _NextStep('Mark Served', Icons.room_service_outlined,
              toStatus: 'SERVED', color: AppColors.success),
        },
      'OUT_FOR_DELIVERY' => const _NextStep('Mark Delivered', Icons.home_outlined,
          toStatus: 'DELIVERED', color: AppColors.success),
      _ => null,
    };
  }
}

class _OrderSummaryCard extends ConsumerStatefulWidget {
  const _OrderSummaryCard({
    super.key,
    required this.order,
    required this.now,
    required this.onOpen,
    this.selected = false,
  });

  final OwnerOrderModel order;
  final DateTime now;
  final bool selected;
  final VoidCallback onOpen;

  @override
  ConsumerState<_OrderSummaryCard> createState() => _OrderSummaryCardState();
}

class _OrderSummaryCardState extends ConsumerState<_OrderSummaryCard> {
  bool _busy = false;

  Future<void> _runStep(_NextStep step) async {
    final toStatus = step.toStatus;
    if (toStatus == null) {
      widget.onOpen();
      return;
    }
    final order = widget.order;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(ordersControllerProvider.notifier).transitionStatus(order.id, toStatus);
      HapticFeedback.mediumImpact();
      messenger.showSnackBar(
        SnackBar(
          content: Text('${order.orderNumber} · ${orderStatusLabel(toStatus)}'),
          backgroundColor: AppColors.success,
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
    final order = widget.order;
    final locationLine = switch (order.orderType) {
      'DINE_IN' => orderChannelLabel(order),
      'DELIVERY' => order.formattedDeliveryAddress,
      _ => 'Counter pickup',
    };
    final step = _NextStep.forOrder(order);

    return Card(
      shape: widget.selected
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radius),
              side: const BorderSide(color: AppColors.accent, width: 2),
            )
          : null,
      child: InkWell(
        onTap: widget.onOpen,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      order.orderNumber,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  _StatusBadge(status: order.status),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _Pill(label: orderTypeLabel(order.orderType), icon: _orderTypeIcon(order.orderType)),
                  _Pill(label: paymentLabel(order.paymentMethod, order.paymentStatus)),
                  if (order.visitNumber != null) VisitBadge(visitNumber: order.visitNumber),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                customerLine(order),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                locationLine,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AppColors.muted),
              ),
              const SizedBox(height: 10),
              Text(
                order.items.map((i) => '${i.quantity}× ${i.itemNameSnapshot}').join(', '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AppColors.ink),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _TimingLine(order: order, now: widget.now)),
                  Text(
                    formatInr(order.totalPaise),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              if (step != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      backgroundColor: step.color,
                    ),
                    onPressed: _busy ? null : () => _runStep(step),
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Icon(step.icon, size: 20),
                    label: Text(step.label),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

IconData _orderTypeIcon(String orderType) => switch (orderType) {
      'DINE_IN' => Icons.table_restaurant_outlined,
      'DELIVERY' => Icons.delivery_dining_outlined,
      _ => Icons.shopping_bag_outlined,
    };

/// "4 min ago · 7:42 PM" plus, while cooking, a prep countdown that turns
/// amber near the promised time and red once it is late. New orders turn
/// amber after 5 minutes waiting and red after 10.
class _TimingLine extends StatelessWidget {
  const _TimingLine({required this.order, required this.now});

  final OwnerOrderModel order;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final age = timeAgo(order.createdAt, now);
    final minsLeft = prepMinutesLeft(order, now);

    if (minsLeft != null) {
      final (Color color, String text) = minsLeft < 0
          ? (AppColors.danger, '${-minsLeft} min late')
          : minsLeft <= 3
              ? (AppColors.accentDark, '$minsLeft min left')
              : (AppColors.info, '$minsLeft min left');
      return Row(
        children: [
          Icon(minsLeft < 0 ? Icons.timer_off_outlined : Icons.timer_outlined, size: 16, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              '$text · placed $age',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
            ),
          ),
        ],
      );
    }

    final waitingMins = now.difference(order.createdAt).inMinutes;
    final isPending = order.status == 'PENDING';
    final color = !isPending
        ? AppColors.muted
        : waitingMins >= 10
            ? AppColors.danger
            : waitingMins >= 5
                ? AppColors.accentDark
                : AppColors.muted;
    return Text(
      isPending ? 'Waiting · $age' : age,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        color: color,
        fontWeight: color == AppColors.muted ? FontWeight.w500 : FontWeight.w700,
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    switch (status) {
      case 'PENDING':
        bg = const Color(0xFFFEF3C7);
        fg = AppColors.accentDark;
      case 'ACCEPTED':
      case 'PREPARING':
        bg = const Color(0xFFDBEAFE);
        fg = AppColors.info;
      case 'READY':
      case 'OUT_FOR_DELIVERY':
      case 'DELIVERED':
      case 'COLLECTED':
      case 'SERVED':
        bg = const Color(0xFFDCFCE7);
        fg = AppColors.success;
      default:
        bg = const Color(0xFFFEE2E2);
        fg = AppColors.danger;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
        orderStatusLabel(status),
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: AppColors.ink),
            const SizedBox(width: 4),
          ],
          Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
