import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/dio_client.dart';
import '../../core/notifications/order_alert_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/owner_models.dart';
import 'orders_controller.dart';

/// Full-screen blocking incoming order dialog that rings continuously until
/// the owner accepts, rejects, or explicitly silences the alert.
class IncomingOrderBlockingOverlay extends ConsumerStatefulWidget {
  const IncomingOrderBlockingOverlay({super.key});

  @override
  ConsumerState<IncomingOrderBlockingOverlay> createState() =>
      _IncomingOrderBlockingOverlayState();
}

class _IncomingOrderBlockingOverlayState extends ConsumerState<IncomingOrderBlockingOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  Timer? _clockTimer;
  int _selectedPrepMinutes = 20;
  bool _busy = false;
  OwnerOrderModel? _fetchedFallbackOrder;
  String? _fetchingOrderId;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _pulseCtrl.dispose();
    super.dispose();
  }

  OwnerOrderModel? _resolveOrder(IncomingOrderAlertMeta meta, List<OwnerOrderModel> orders) {
    if (meta.orderId == kTestRingOrderId) {
      return OwnerOrderModel(
        id: kTestRingOrderId,
        orderNumber: 'ORD-TEST-RING',
        orderType: 'DINE_IN',
        status: 'PENDING',
        customerName: 'Table 1 Guest (Test)',
        customerPhone: '+91 98765 43210',
        tableNumber: 'Table 1',
        deliveryAddressSnapshot: null,
        subtotalPaise: 26000,
        taxPaise: 1300,
        deliveryFeePaise: 0,
        discountPaise: 0,
        totalPaise: 27300,
        paymentMethod: 'COD',
        paymentStatus: 'COD_PENDING',
        specialInstructions: 'Extra oregano on pizza please.',
        estimatedPrepMinutes: null,
        rejectionReason: null,
        createdAt: meta.receivedAt,
        items: const [
          OrderItemModel(
            id: 'test-item-1',
            itemNameSnapshot: 'Margherita',
            variantNameSnapshot: 'Medium',
            unitPricePaise: 26000,
            addons: [],
            quantity: 1,
            lineTotalPaise: 26000,
            specialInstructions: null,
          ),
        ],
        statusHistory: const [],
      );
    }

    for (final o in orders) {
      if (o.id == meta.orderId) return o;
    }
    if (_fetchedFallbackOrder?.id == meta.orderId) {
      return _fetchedFallbackOrder;
    }

    if (_fetchingOrderId != meta.orderId) {
      _fetchingOrderId = meta.orderId;
      Future.microtask(() async {
        try {
          final resp = await ref.read(dioProvider).get('/owner/orders/${meta.orderId}');
          if (!mounted) return;
          setState(() {
            _fetchedFallbackOrder =
                OwnerOrderModel.fromJson(resp.data as Map<String, dynamic>);
          });
        } catch (_) {
          // Ignore if offline; ordersController refresh will populate it
        }
      });
    }
    return null;
  }

  Future<void> _acceptOrder(IncomingOrderAlertMeta meta) async {
    setState(() => _busy = true);
    try {
      if (meta.orderId == kTestRingOrderId) {
        await ref.read(orderAlertServiceProvider).dismissOrderAlert(meta.orderId);
      } else {
        await ref
            .read(ordersControllerProvider.notifier)
            .acceptOrder(meta.orderId, _selectedPrepMinutes);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              meta.orderId == kTestRingOrderId
                  ? 'Test order accepted · Ringer stopped'
                  : 'Order accepted ($_selectedPrepMinutes mins)',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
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

  Future<void> _rejectOrder(IncomingOrderAlertMeta meta, OwnerOrderModel? order) async {
    final reasonController = TextEditingController();
    final isPrepaid = order?.paymentStatus == 'PAID';

    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject Incoming Order'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isPrepaid) ...[
              const Text(
                'Note: This order is prepaid. Rejecting it automatically triggers a refund.',
                style: TextStyle(fontSize: 12, color: AppColors.danger, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                'Item out of stock',
                'Kitchen too busy',
                'Closing soon',
                'Delivery unavailable',
              ]
                  .map(
                    (preset) => ActionChip(
                      label: Text(preset),
                      onPressed: () => reasonController.text = preset,
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Rejection Reason *',
                hintText: 'Tap a quick reason above or type custom reason',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Back')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () {
              final text = reasonController.text.trim();
              if (text.length >= 3) {
                Navigator.pop(ctx, text);
              }
            },
            child: const Text('Confirm Reject'),
          ),
        ],
      ),
    );
    reasonController.dispose();

    if (reason == null) return;
    setState(() => _busy = true);
    try {
      if (meta.orderId == kTestRingOrderId) {
        await ref.read(orderAlertServiceProvider).dismissOrderAlert(meta.orderId);
      } else {
        await ref.read(ordersControllerProvider.notifier).rejectOrder(meta.orderId, reason);
      }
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

  String _elapsedString(DateTime receivedAt) {
    final diff = _now.difference(receivedAt);
    final secs = diff.inSeconds < 0 ? 0 : diff.inSeconds;
    final mins = (secs ~/ 60).toString().padLeft(2, '0');
    final rem = (secs % 60).toString().padLeft(2, '0');
    return '$mins:$rem';
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(incomingOrderAlertQueueProvider);
    if (queue.isEmpty) return const SizedBox.shrink();

    final meta = queue.first;
    final orders = ref.watch(ordersControllerProvider).orders;
    final order = _resolveOrder(meta, orders);
    final elapsed = _elapsedString(meta.receivedAt);

    final orderTitle = order?.orderNumber ??
        (meta.orderNumber.isNotEmpty ? meta.orderNumber : meta.title);
    final channelLabel = order != null
        ? switch (order.orderType) {
            'DINE_IN' =>
              order.tableNumber != null ? 'DINE IN · ${order.tableNumber}' : 'DINE IN',
            'DELIVERY' => 'HOME DELIVERY',
            _ => 'TAKEAWAY',
          }
        : meta.orderType.replaceAll('_', ' ');

    return PopScope(
      canPop: false,
      child: Material(
        color: AppColors.ink,
        child: SafeArea(
          child: Column(
            children: [
              AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (context, _) {
                  final tint = Color.lerp(
                    const Color(0xFF9E2A2B),
                    const Color(0xFFC9422C),
                    _pulseCtrl.value,
                  )!;
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                    decoration: BoxDecoration(
                      color: tint,
                      border: const Border(bottom: BorderSide(color: AppColors.gold, width: 2)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.notifications_active, color: Colors.white, size: 28),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'INCOMING ORDER · RINGING',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.1,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                'Elapsed $elapsed · Respond to stop alarm',
                                style: const TextStyle(color: Colors.white70, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        if (queue.length > 1)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.black26,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '1 of ${queue.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
              Expanded(
                child: Container(
                  width: double.infinity,
                  color: AppColors.surface,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      orderTitle,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                  ),
                                  if (channelLabel.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: AppColors.gold.withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        channelLabel,
                                        style: const TextStyle(
                                          color: AppColors.accent,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (order != null) ...[
                                Text(
                                  '${order.customerName} · ${order.customerPhone}',
                                  style: const TextStyle(
                                      fontSize: 15, fontWeight: FontWeight.w600),
                                ),
                                if (order.orderType == 'DELIVERY') ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    order.formattedDeliveryAddress,
                                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Text(
                                      formatInr(order.totalPaise),
                                      style: const TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Chip(
                                      label: Text('${order.paymentMethod} · ${order.paymentStatus}'),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ],
                                ),
                              ] else ...[
                                Text(meta.body, style: const TextStyle(fontSize: 15)),
                                const SizedBox(height: 12),
                                const LinearProgressIndicator(),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (order != null) ...[
                        const SizedBox(height: 12),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Order Items (${order.items.length})',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700, fontSize: 15),
                                ),
                                const SizedBox(height: 10),
                                for (final item in order.items)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${item.quantity}× ',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.accent,
                                          ),
                                        ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.variantNameSnapshot != null
                                                    ? '${item.itemNameSnapshot} (${item.variantNameSnapshot})'
                                                    : item.itemNameSnapshot,
                                                style: const TextStyle(fontWeight: FontWeight.w600),
                                              ),
                                              if (item.addons.isNotEmpty)
                                                Text(
                                                  'Add-ons: ${item.addons.map((a) => a.name).join(', ')}',
                                                  style: const TextStyle(
                                                      fontSize: 12, color: AppColors.muted),
                                                ),
                                              if (item.specialInstructions?.isNotEmpty ?? false)
                                                Text(
                                                  'Note: ${item.specialInstructions}',
                                                  style: const TextStyle(
                                                      fontSize: 12, color: AppColors.accent),
                                                ),
                                            ],
                                          ),
                                        ),
                                        Text(
                                          formatInr(item.lineTotalPaise),
                                          style: const TextStyle(fontWeight: FontWeight.w700),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (order.specialInstructions?.isNotEmpty ?? false) ...[
                                  const Divider(),
                                  Text(
                                    'Kitchen Note: ${order.specialInstructions}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.accent,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Estimated Preparation Time',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [10, 15, 20, 30, 45].map((mins) {
                                  return ChoiceChip(
                                    label: Text('$mins mins'),
                                    selected: _selectedPrepMinutes == mins,
                                    onSelected: _busy
                                        ? null
                                        : (_) => setState(() => _selectedPrepMinutes = mins),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 54,
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.danger,
                                side: const BorderSide(color: AppColors.danger, width: 1.5),
                              ),
                              onPressed: _busy ? null : () => _rejectOrder(meta, order),
                              icon: const Icon(Icons.close),
                              label: const Text(
                                'REJECT',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: SizedBox(
                            height: 54,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.success,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: _busy ? null : () => _acceptOrder(meta),
                              icon: _busy
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Icon(Icons.check_circle_outline),
                              label: Text(
                                'ACCEPT ($_selectedPrepMinutes MIN)',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () => ref
                              .read(orderAlertServiceProvider)
                              .dismissOrderAlert(meta.orderId),
                      icon: const Icon(Icons.volume_off_outlined, size: 18),
                      label: const Text('Silence Ring & Review Later'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
