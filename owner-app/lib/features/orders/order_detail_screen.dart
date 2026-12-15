import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/owner_models.dart';
import 'orders_controller.dart';

class OrderDetailScreen extends ConsumerStatefulWidget {
  const OrderDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends ConsumerState<OrderDetailScreen> {
  bool _busy = false;

  OwnerOrderModel? _findOrder(List<OwnerOrderModel> orders) {
    for (final order in orders) {
      if (order.id == widget.orderId) return order;
    }
    return null;
  }

  Future<void> _runAction(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showAcceptDialog(OwnerOrderModel order) async {
    int selectedMinutes = 20;
    final confirmed = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Accept Order'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Select estimated preparation time for ${order.orderNumber}:'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [10, 15, 20, 30, 45].map((mins) {
                  return ChoiceChip(
                    label: Text('$mins mins'),
                    selected: selectedMinutes == mins,
                    onSelected: (_) => setDialogState(() => selectedMinutes = mins),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, selectedMinutes),
              child: const Text('Accept Order'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != null) {
      await _runAction(() => ref.read(ordersControllerProvider.notifier).acceptOrder(order.id, confirmed));
    }
  }

  Future<void> _showRejectDialog(OwnerOrderModel order) async {
    final reasonController = TextEditingController();
    final isPrepaid = order.paymentStatus == 'PAID';

    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject Order'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isPrepaid) ...[
              const Text(
                'Note: This order is prepaid. Rejecting it will automatically initiate a refund record.',
                style: TextStyle(fontSize: 12, color: AppColors.danger, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: reasonController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Rejection Reason *',
                hintText: 'E.g. Item out of stock / Kitchen closed',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () {
              if (reasonController.text.trim().length >= 3) {
                Navigator.pop(ctx, reasonController.text.trim());
              }
            },
            child: const Text('Confirm Reject'),
          ),
        ],
      ),
    );
    reasonController.dispose();
    if (reason != null) {
      await _runAction(() => ref.read(ordersControllerProvider.notifier).rejectOrder(order.id, reason));
    }
  }

  Future<void> _showDispatchDialog(OwnerOrderModel order) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Dispatch Delivery'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Rider Name (optional)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Rider Phone (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mark Out for Delivery')),
        ],
      ),
    );
    final driverName = nameCtrl.text;
    final driverPhone = phoneCtrl.text;
    nameCtrl.dispose();
    phoneCtrl.dispose();

    if (ok == true) {
      await _runAction(
        () => ref.read(ordersControllerProvider.notifier).transitionStatus(
              order.id,
              'OUT_FOR_DELIVERY',
              driverName: driverName,
              driverPhone: driverPhone,
            ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(ordersControllerProvider).orders;
    final order = _findOrder(orders);

    if (order == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Order Detail')),
        body: const Center(child: Text('Order not found in current list.')),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(order.orderNumber)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        order.status.replaceAll('_', ' '),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accentDark,
                        ),
                      ),
                      Text(
                        order.orderType.replaceAll('_', ' '),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(formatOrderTime(order.createdAt),
                      style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  if (order.estimatedPrepMinutes != null) ...[
                    const SizedBox(height: 4),
                    Text('Prep time: ${order.estimatedPrepMinutes} mins',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  ],
                  if (order.rejectionReason != null) ...[
                    const SizedBox(height: 8),
                    Text('Rejection reason: ${order.rejectionReason}',
                        style: const TextStyle(color: AppColors.danger, fontSize: 13)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Customer & Table/Delivery Info
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Customer & Destination',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(order.customerName,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          Text(order.customerPhone,
                              style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                        ],
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final uri = Uri(scheme: 'tel', path: order.customerPhone);
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(uri);
                          }
                        },
                        icon: const Icon(Icons.call_outlined, size: 16),
                        label: const Text('Call'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (order.orderType == 'DINE_IN')
                    Text('Table: ${order.tableNumber ?? 'Unknown'}',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  if (order.orderType == 'DELIVERY')
                    Text(order.formattedDeliveryAddress, style: const TextStyle(fontSize: 14)),
                  if (order.specialInstructions != null && order.specialInstructions!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('Order Note: ${order.specialInstructions}',
                        style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Items & Totals
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Order Items',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      Text('${order.paymentMethod} · ${order.paymentStatus.replaceAll('_', ' ')}',
                          style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    ],
                  ),
                  const Divider(height: 20),
                  ...order.items.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${item.quantity} × ${item.itemNameSnapshot}'
                                  '${item.variantNameSnapshot != null ? ' (${item.variantNameSnapshot})' : ''}',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                                ),
                                if (item.addons.isNotEmpty)
                                  Text(
                                    'Add-ons: ${item.addons.map((a) => a.name).join(', ')}',
                                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
                                  ),
                                if (item.specialInstructions != null &&
                                    item.specialInstructions!.isNotEmpty)
                                  Text(
                                    'Note: ${item.specialInstructions}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontStyle: FontStyle.italic,
                                      color: AppColors.muted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            formatInr(item.lineTotalPaise),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(),
                  _TotalRow('Subtotal', order.subtotalPaise),
                  if (order.taxPaise > 0) _TotalRow('Taxes', order.taxPaise),
                  if (order.deliveryFeePaise > 0) _TotalRow('Delivery Fee', order.deliveryFeePaise),
                  const SizedBox(height: 6),
                  _TotalRow('Total', order.totalPaise, bold: true),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Lifecycle Action Buttons
          ..._buildActions(order),

          if (order.paymentMethod == 'COD' &&
              order.paymentStatus == 'COD_PENDING' &&
              order.status != 'REJECTED' &&
              order.status != 'CANCELLED') ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _runAction(
                        () => ref.read(ordersControllerProvider.notifier).markCodCollected(order.id),
                      ),
              icon: const Icon(Icons.payments_outlined),
              label: const Text('Mark Cash on Delivery Collected'),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildActions(OwnerOrderModel order) {
    final notifier = ref.read(ordersControllerProvider.notifier);

    if (order.status == 'PENDING') {
      return [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: const BorderSide(color: AppColors.danger),
                ),
                onPressed: _busy ? null : () => _showRejectDialog(order),
                child: const Text('Reject'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.success),
                onPressed: _busy ? null : () => _showAcceptDialog(order),
                child: const Text('Accept Order'),
              ),
            ),
          ],
        ),
      ];
    }

    if (order.status == 'ACCEPTED') {
      return [
        FilledButton(
          onPressed: _busy ? null : () => _runAction(() => notifier.transitionStatus(order.id, 'PREPARING')),
          child: const Text('Mark Preparing'),
        ),
      ];
    }

    if (order.status == 'PREPARING') {
      return [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.success),
          onPressed: _busy ? null : () => _runAction(() => notifier.transitionStatus(order.id, 'READY')),
          child: const Text('Mark Ready'),
        ),
      ];
    }

    if (order.status == 'READY') {
      if (order.orderType == 'DELIVERY') {
        return [
          FilledButton(
            onPressed: _busy ? null : () => _showDispatchDialog(order),
            child: const Text('Mark Out for Delivery'),
          ),
        ];
      }
      if (order.orderType == 'TAKEAWAY') {
        return [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.success),
            onPressed: _busy ? null : () => _runAction(() => notifier.transitionStatus(order.id, 'COLLECTED')),
            child: const Text('Mark Collected'),
          ),
        ];
      }
      return [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.success),
          onPressed: _busy ? null : () => _runAction(() => notifier.transitionStatus(order.id, 'SERVED')),
          child: const Text('Mark Served'),
        ),
      ];
    }

    if (order.status == 'OUT_FOR_DELIVERY') {
      return [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.success),
          onPressed: _busy ? null : () => _runAction(() => notifier.transitionStatus(order.id, 'DELIVERED')),
          child: const Text('Mark Delivered'),
        ),
      ];
    }

    return const [];
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow(this.label, this.paise, {this.bold = false});

  final String label;
  final int paise;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: bold ? 16 : 13,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
      color: AppColors.ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(formatInr(paise), style: style),
        ],
      ),
    );
  }
}
