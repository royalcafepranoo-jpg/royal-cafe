import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/owner_models.dart';
import 'order_detail_screen.dart';
import 'orders_controller.dart';

class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key, this.initialFilterIndex = 0});

  final int initialFilterIndex;

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  late int _filterIndex;

  static const _filters = ['New', 'Preparing', 'Ready', 'Completed', 'All'];

  @override
  void initState() {
    super.initState();
    _filterIndex = widget.initialFilterIndex;
  }

  @override
  void didUpdateWidget(covariant OrdersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFilterIndex != widget.initialFilterIndex) {
      _filterIndex = widget.initialFilterIndex;
    }
  }

  List<OwnerOrderModel> _applyFilter(List<OwnerOrderModel> orders) {
    return switch (_filterIndex) {
      0 => orders.where((o) => o.status == 'PENDING').toList(),
      1 => orders.where((o) => o.status == 'ACCEPTED' || o.status == 'PREPARING').toList(),
      2 => orders.where((o) => o.status == 'READY' || o.status == 'OUT_FOR_DELIVERY').toList(),
      3 => orders
          .where((o) =>
              o.status == 'DELIVERED' ||
              o.status == 'COLLECTED' ||
              o.status == 'SERVED' ||
              o.status == 'REJECTED' ||
              o.status == 'CANCELLED')
          .toList(),
      _ => orders,
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ordersControllerProvider);
    final filtered = _applyFilter(state.orders);

    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            itemCount: _filters.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final selected = index == _filterIndex;
              return ChoiceChip(
                label: Text(_filters[index]),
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
                ? const Center(child: CircularProgressIndicator())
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
                            order: order,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => OrderDetailScreen(orderId: order.id),
                                ),
                              );
                            },
                          );
                        },
                      ),
          ),
        ),
      ],
    );
  }
}

class _OrderSummaryCard extends StatelessWidget {
  const _OrderSummaryCard({required this.order, required this.onTap});

  final OwnerOrderModel order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final locationLine = switch (order.orderType) {
      'DINE_IN' => order.tableNumber ?? 'Dine-In Table',
      'DELIVERY' => order.formattedDeliveryAddress,
      _ => 'Takeaway Counter Pickup',
    };

    return Card(
      child: InkWell(
        onTap: onTap,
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
                  _Pill(label: order.orderType.replaceAll('_', ' ')),
                  _Pill(label: '${order.paymentMethod} · ${order.paymentStatus.replaceAll('_', ' ')}'),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '${order.customerName} · ${order.customerPhone}',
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
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    formatOrderTime(order.createdAt),
                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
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
            ],
          ),
        ),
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
        status.replaceAll('_', ' '),
        style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}
