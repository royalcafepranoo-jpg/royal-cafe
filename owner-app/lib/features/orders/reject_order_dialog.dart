import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

const kRejectReasonPresets = [
  'Item out of stock',
  'Kitchen too busy',
  'Closing soon',
  'Delivery unavailable',
];

/// Asks for a rejection reason, with one-tap presets. Returns the reason, or
/// null if the owner backed out.
Future<String?> showRejectOrderDialog(
  BuildContext context, {
  required bool isPrepaid,
  String title = 'Reject Order',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _RejectOrderDialog(title: title, isPrepaid: isPrepaid),
  );
}

class _RejectOrderDialog extends StatefulWidget {
  const _RejectOrderDialog({required this.title, required this.isPrepaid});

  final String title;
  final bool isPrepaid;

  @override
  State<_RejectOrderDialog> createState() => _RejectOrderDialogState();
}

class _RejectOrderDialogState extends State<_RejectOrderDialog> {
  final _reasonCtrl = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _reasonCtrl.text.trim();
    if (text.length < 3) {
      setState(() => _errorText = 'Pick a reason above or type at least 3 characters');
      return;
    }
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.isPrepaid) ...[
              const Text(
                'This order is prepaid. Rejecting it automatically starts a refund.',
                style: TextStyle(fontSize: 12, color: AppColors.danger, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in kRejectReasonPresets)
                  ChoiceChip(
                    label: Text(preset),
                    selected: _reasonCtrl.text == preset,
                    onSelected: (_) => setState(() {
                      _reasonCtrl.text = preset;
                      _errorText = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reasonCtrl,
              maxLines: 2,
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
              decoration: InputDecoration(
                labelText: 'Rejection reason *',
                hintText: 'Or type your own reason',
                errorText: _errorText,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: _submit,
          child: const Text('Confirm Reject'),
        ),
      ],
    );
  }
}
