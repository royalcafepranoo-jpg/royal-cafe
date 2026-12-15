import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/dio_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/state_views.dart';
import '../../core/utils/formatters.dart';
import '../../models/management_models.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  SalesReportModel? _report;
  bool _loading = true;
  String? _error;

  /// Days covered by the report; null means all time.
  int? _rangeDays = 30;

  static const _ranges = <(String, int?)>[
    ('7 days', 7),
    ('30 days', 30),
    ('90 days', 90),
    ('All time', null),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final range = _rangeDays;
      final resp = await ref.read(dioProvider).get(
            '/owner/reports/sales',
            queryParameters: range == null ? null : {'range_days': range},
          );
      if (!mounted) return;
      setState(() {
        _report = SalesReportModel.fromJson(resp.data as Map<String, dynamic>);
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

  @override
  Widget build(BuildContext context) {
    final report = _report;

    return Scaffold(
      appBar: AppBar(title: const Text('Sales & Reports')),
      body: _loading
          ? const SkeletonList(itemCount: 3, itemHeight: 160, header: true)
          : _error != null || report == null
              ? ErrorView(message: _error ?? 'Could not load report.', onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final (label, days) in _ranges)
                            ChoiceChip(
                              label: Text(label),
                              selected: _rangeDays == days,
                              onSelected: (_) {
                                if (_rangeDays == days) return;
                                setState(() => _rangeDays = days);
                                _load();
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _SummaryBox(
                              title: 'Total Orders',
                              value: '${report.totalOrders}',
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _SummaryBox(
                              title: 'Total Sales',
                              value: formatInr(report.totalRevenuePaise),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _SalesChartCard(
                        title: _rangeDays == null ? 'Sales by Month' : 'Sales per Day',
                        points: _rangeDays == null
                            ? report.monthlySales.reversed.toList()
                            : _fillDays(report.dailySales, _rangeDays!),
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Payment Breakdown',
                        children: [
                          _Line('Online Paid (${report.paymentBreakdown.onlinePaidCount})',
                              formatInr(report.paymentBreakdown.onlinePaidPaise)),
                          _Line('COD Collected (${report.paymentBreakdown.codCollectedCount})',
                              formatInr(report.paymentBreakdown.codCollectedPaise)),
                          _Line('COD Pending (${report.paymentBreakdown.codPendingCount})',
                              formatInr(report.paymentBreakdown.codPendingPaise)),
                          _Line('Refunds (${report.paymentBreakdown.refundedOrPendingCount})',
                              formatInr(report.paymentBreakdown.refundedPaise)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _SectionCard(
                        title: 'Orders by Type',
                        children: report.ordersByType.isEmpty
                            ? [const Text('No orders recorded yet.', style: TextStyle(color: AppColors.muted))]
                            : report.ordersByType
                                .map((t) => _Line(
                                    '${t.label.replaceAll('_', ' ')} (${t.orderCount})',
                                    formatInr(t.revenuePaise)))
                                .toList(),
                      ),
                      const SizedBox(height: 14),
                      _SectionCard(
                        title: 'Best-Selling Items',
                        children: report.bestSellingItems.isEmpty
                            ? [const Text('No items sold yet.', style: TextStyle(color: AppColors.muted))]
                            : report.bestSellingItems
                                .map((b) => _Line(
                                    '${b.itemName} (${b.quantitySold} sold)',
                                    formatInr(b.revenuePaise)))
                                .toList(),
                      ),
                      const SizedBox(height: 14),
                      _SectionCard(
                        title: 'Daily Sales',
                        children: report.dailySales.isEmpty
                            ? [const Text('No daily data yet.', style: TextStyle(color: AppColors.muted))]
                            : report.dailySales
                                .map((d) => _Line(
                                    '${d.label} (${d.orderCount} orders)',
                                    formatInr(d.revenuePaise)))
                                .toList(),
                      ),
                      const SizedBox(height: 14),
                      _SectionCard(
                        title: 'Monthly Sales',
                        children: report.monthlySales.isEmpty
                            ? [const Text('No monthly data yet.', style: TextStyle(color: AppColors.muted))]
                            : report.monthlySales
                                .map((m) => _Line(
                                    '${m.label} (${m.orderCount} orders)',
                                    formatInr(m.revenuePaise)))
                                .toList(),
                      ),
                    ],
                  ),
                ),
    );
  }
}

/// One bar per day for the last [days] days, oldest first, with zero bars
/// for days without orders so gaps are visible.
List<SalesPointModel> _fillDays(List<SalesPointModel> daily, int days) {
  final byDay = {for (final p in daily) p.label: p};
  final today = DateTime.now().toUtc();
  return [
    for (var i = days - 1; i >= 0; i--)
      () {
        final d = today.subtract(Duration(days: i));
        final key = '${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        return byDay[key] ?? SalesPointModel(label: key, orderCount: 0, revenuePaise: 0);
      }(),
  ];
}

/// Simple bar chart drawn with plain widgets, so no chart package is needed.
class _SalesChartCard extends StatelessWidget {
  const _SalesChartCard({required this.title, required this.points});

  final String title;
  final List<SalesPointModel> points;

  @override
  Widget build(BuildContext context) {
    final maxPaise = points.fold<int>(0, (m, p) => p.revenuePaise > m ? p.revenuePaise : m);
    final best = points.isEmpty
        ? null
        : points.reduce((a, b) => b.revenuePaise > a.revenuePaise ? b : a);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            if (best != null && maxPaise > 0)
              Text(
                'Best: ${best.label} · ${formatInr(best.revenuePaise)}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            const SizedBox(height: 12),
            SizedBox(
              height: 140,
              child: maxPaise == 0
                  ? const Center(
                      child: Text('No sales in this period yet.',
                          style: TextStyle(color: AppColors.muted)),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final p in points)
                          Expanded(
                            child: Tooltip(
                              message: '${p.label}\n${formatInr(p.revenuePaise)} · '
                                  '${p.orderCount} orders',
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: points.length > 40 ? 0.5 : 2),
                                child: FractionallySizedBox(
                                  heightFactor: p.revenuePaise == 0
                                      ? 0.02
                                      : (p.revenuePaise / maxPaise).clamp(0.04, 1.0),
                                  alignment: Alignment.bottomCenter,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: p.revenuePaise == 0
                                          ? AppColors.border
                                          : identical(p, best)
                                              ? AppColors.accent
                                              : AppColors.ink,
                                      borderRadius:
                                          const BorderRadius.vertical(top: Radius.circular(3)),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            if (points.length > 1) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(points.first.label,
                      style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                  Text(points.last.label,
                      style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SummaryBox extends StatelessWidget {
  const _SummaryBox({required this.title, required this.value});
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const Divider(height: 18),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.left, this.right);
  final String left;
  final String right;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(left, style: const TextStyle(fontSize: 13))),
          Text(
            right,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
