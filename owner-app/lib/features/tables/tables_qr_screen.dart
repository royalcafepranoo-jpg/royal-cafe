import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/network/dio_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/state_views.dart';
import '../../core/utils/formatters.dart';
import '../../models/management_models.dart';

class TablesQrScreen extends ConsumerStatefulWidget {
  const TablesQrScreen({super.key});

  @override
  ConsumerState<TablesQrScreen> createState() => _TablesQrScreenState();
}

class _TablesQrScreenState extends ConsumerState<TablesQrScreen> {
  List<OwnerTableModel> _tables = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadTables();
  }

  Future<void> _loadTables() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final resp = await ref.read(dioProvider).get('/owner/tables');
      if (!mounted) return;
      setState(() {
        _tables = (resp.data as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(OwnerTableModel.fromJson)
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = extractApiError(e);
        _loading = false;
      });
    }
  }

  Future<void> _createTableDialog() async {
    final numCtrl = TextEditingController(text: 'Table ${_tables.length + 1}');
    final labelCtrl = TextEditingController();
    final capCtrl = TextEditingController(text: '4');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Table & QR'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: numCtrl, decoration: const InputDecoration(labelText: 'Table Number *')),
            const SizedBox(height: 10),
            TextField(
                controller: labelCtrl,
                decoration: const InputDecoration(labelText: 'Section / Label (optional)')),
            const SizedBox(height: 10),
            TextField(
              controller: capCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Seating Capacity'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
        ],
      ),
    );

    if (ok == true && numCtrl.text.trim().isNotEmpty) {
      try {
        await ref.read(dioProvider).post('/owner/tables', data: {
          'table_number': numCtrl.text.trim(),
          'label': labelCtrl.text.trim().isEmpty ? null : labelCtrl.text.trim(),
          'capacity': int.tryParse(capCtrl.text.trim()) ?? 4,
        });
        await _loadTables();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
          );
        }
      }
    }
    numCtrl.dispose();
    labelCtrl.dispose();
    capCtrl.dispose();
  }

  Future<void> _toggleQr(OwnerTableModel table, bool active) async {
    try {
      await ref.read(dioProvider).patch('/owner/tables/${table.id}', data: {'qr_active': active});
      await _loadTables();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _rotateQr(OwnerTableModel table) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Make a new QR for ${table.tableNumber}?',
      message: 'The QR code printed on this table will stop working right away. '
          'You will need to print and place the new one.',
      confirmLabel: 'Make New QR',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await ref.read(dioProvider).post('/owner/tables/${table.id}/rotate-qr');
      await _loadTables();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('New QR generated for ${table.tableNumber}.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<Uint8List> _fetchQrPngBytes(String tableId) async {
    final resp = await ref.read(dioProvider).get<List<int>>(
          '/owner/tables/$tableId/qr-image',
          queryParameters: {'format': 'png'},
          options: Options(responseType: ResponseType.bytes),
        );
    return Uint8List.fromList(resp.data ?? const []);
  }

  Future<void> _previewAndShareQr(OwnerTableModel table) async {
    try {
      final pngBytes = await _fetchQrPngBytes(table.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(table.tableNumber),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.memory(pngBytes, width: 240, fit: BoxFit.contain),
              const SizedBox(height: 10),
              if (table.customerQrUrl != null)
                Text(
                  table.customerQrUrl!,
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                  textAlign: TextAlign.center,
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            FilledButton.icon(
              onPressed: () async {
                final slug = table.tableNumber.toLowerCase().replaceAll(' ', '-');
                await Share.shareXFiles(
                  [XFile.fromData(pngBytes, mimeType: 'image/png', name: '$slug-qr.png')],
                  text: '${table.tableNumber} QR Code',
                );
              },
              icon: const Icon(Icons.share),
              label: const Text('Download / Share'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tables & QR Codes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createTableDialog,
        icon: const Icon(Icons.add),
        label: const Text('New Table'),
      ),
      body: _loading
          ? const SkeletonList(itemCount: 5, itemHeight: 118)
          : _error != null
              ? ErrorView(message: _error!, onRetry: _loadTables)
              : RefreshIndicator(
                  onRefresh: _loadTables,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                    itemCount: _tables.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final t = _tables[index];
                      final qrEnabled = t.activeQr?.isActive ?? false;
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.tableNumber,
                                        style: const TextStyle(
                                            fontSize: 16, fontWeight: FontWeight.w700),
                                      ),
                                      Text(
                                        'Seats ${t.capacity}${t.label != null ? ' · ${t.label}' : ''}',
                                        style: const TextStyle(fontSize: 12, color: AppColors.muted),
                                      ),
                                    ],
                                  ),
                                  Switch(
                                    value: qrEnabled,
                                    onChanged: (val) => _toggleQr(t, val),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: qrEnabled ? () => _previewAndShareQr(t) : null,
                                      icon: const Icon(Icons.qr_code_2, size: 18),
                                      label: const Text('Preview / Download'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    onPressed: () => _rotateQr(t),
                                    child: const Text('Rotate'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}
