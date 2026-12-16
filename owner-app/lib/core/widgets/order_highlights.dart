import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/order_labels.dart';

/// Shared prep time presets offered when accepting a pending order.
const kPrepTimeOptions = [10, 15, 20, 30, 45];

/// High-contrast prep-time chip selector so the active duration is always
/// legible (never dark text on a dark chip).
class PrepTimeChips extends StatelessWidget {
  const PrepTimeChips({
    super.key,
    required this.selectedMinutes,
    required this.onSelected,
  });

  final int selectedMinutes;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: kPrepTimeOptions.map((mins) {
        final selected = selectedMinutes == mins;
        return ChoiceChip(
          label: Text('$mins mins'),
          selected: selected,
          selectedColor: AppColors.info,
          backgroundColor: Colors.white,
          checkmarkColor: Colors.white,
          side: BorderSide(
            color: selected ? AppColors.info : AppColors.border,
          ),
          labelStyle: TextStyle(
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.ink,
          ),
          onSelected: onSelected == null ? null : (_) => onSelected!(mins),
        );
      }).toList(),
    );
  }
}

/// Color-coded channel / table pill so Dine-In table numbers, Delivery, and
/// Takeaway stand out at a glance without dark-on-gold contrast issues.
class OrderChannelPill extends StatelessWidget {
  const OrderChannelPill({
    super.key,
    required this.orderType,
    this.tableNumber,
    this.uppercase = false,
  });

  final String orderType;
  final String? tableNumber;
  final bool uppercase;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color border, Color fg, IconData icon) = switch (orderType) {
      'DINE_IN' => (
          const Color(0xFFD1FAE5),
          const Color(0xFFA7F3D0),
          const Color(0xFF047857),
          Icons.table_restaurant_rounded,
        ),
      'DELIVERY' => (
          const Color(0xFFE0F2FE),
          const Color(0xFFBAE6FD),
          const Color(0xFF0369A1),
          Icons.delivery_dining_rounded,
        ),
      _ => (
          const Color(0xFFEDE9FE),
          const Color(0xFFDDD6FE),
          const Color(0xFF5B21B6),
          Icons.shopping_bag_rounded,
        ),
    };

    final raw = switch (orderType) {
      'DINE_IN' =>
        (tableNumber?.isNotEmpty ?? false) ? 'Dine-in · $tableNumber' : 'Dine-in',
      _ => orderTypeLabel(orderType),
    };
    final label = uppercase ? raw.toUpperCase() : raw;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tinted customer name line (with optional phone) for quick visual scanning.
class CustomerHighlight extends StatelessWidget {
  const CustomerHighlight({
    super.key,
    required this.name,
    this.phone,
    this.fontSize = 15,
  });

  final String name;
  final String? phone;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final cleanPhone = phone?.trim();
    final hasPhone = cleanPhone != null && cleanPhone.isNotEmpty;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFBFDBFE)),
          ),
          child: const Icon(Icons.person_rounded, size: 15, color: Color(0xFF1D4ED8)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 2,
            children: [
              Text(
                name,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E40AF),
                ),
              ),
              if (hasPhone)
                Text(
                  '· $cleanPhone',
                  style: TextStyle(
                    fontSize: fontSize - 1,
                    fontWeight: FontWeight.w500,
                    color: AppColors.muted,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
