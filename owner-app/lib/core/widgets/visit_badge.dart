import 'package:flutter/material.dart';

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
    final (Color bg, Color border, Color fg, IconData icon) = n == 1
        ? (
            const Color(0xFFE0F2FE),
            const Color(0xFFBAE6FD),
            const Color(0xFF0369A1),
            Icons.waving_hand_outlined,
          )
        : n >= kRegularFromVisit
            ? (
                const Color(0xFFFEF3C7),
                const Color(0xFFF59E0B),
                const Color(0xFF92400E),
                Icons.workspace_premium_outlined,
              )
            : (
                const Color(0xFFF3EAD3),
                const Color(0xFFE6D5A7),
                const Color(0xFF7A520D),
                Icons.replay_outlined,
              );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border),
      ),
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
