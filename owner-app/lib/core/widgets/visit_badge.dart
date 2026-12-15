import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/order_labels.dart';

/// Small pill telling the owner whether a guest is new, returning or a
/// regular. Shows nothing when the guest can't be recognised.
class VisitBadge extends StatelessWidget {
  const VisitBadge({super.key, required this.visitNumber});

  final int? visitNumber;

  @override
  Widget build(BuildContext context) {
    final label = visitLabel(visitNumber);
    if (label == null) return const SizedBox.shrink();
    final n = visitNumber!;
    final (Color bg, Color fg, IconData icon) = n == 1
        ? (const Color(0xFFE0F2FE), AppColors.info, Icons.waving_hand_outlined)
        : n >= kRegularFromVisit
            ? (AppColors.ink, AppColors.gold, Icons.workspace_premium_outlined)
            : (AppColors.goldSoft, AppColors.accentDark, Icons.replay_outlined);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
        ],
      ),
    );
  }
}
