import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:ridex/core/providers/admin_console_provider.dart';
import 'package:ridex/core/services/admin_report_export.dart';
import 'package:ridex/features/admin_console/admin_console_contract.dart';
import 'package:ridex/features/admin_console/admin_console_widgets.dart';
import 'package:ridex/features/admin_directory/admin_heritage_icon.dart';
import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

String _periodLabel(BuildContext c, AdminReportPeriod p) => switch (p) {
  AdminReportPeriod.week => acText(c, 'Week', 'الأسبوع'),
  AdminReportPeriod.month => acText(c, 'Month', 'الشهر'),
  AdminReportPeriod.year => acText(c, 'Year', 'السنة'),
};

class AdminReportsScreen extends ConsumerWidget {
  const AdminReportsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gateway = ref.watch(adminConsoleGatewayProvider);
    if (gateway == null || !gateway.isCurrent) {
      return const AdminConsoleUnavailable();
    }
    return _Reports(key: ValueKey(gateway), gateway: gateway);
  }
}

class _Reports extends StatefulWidget {
  const _Reports({super.key, required this.gateway});
  final AdminConsoleGateway gateway;
  @override
  State<_Reports> createState() => _ReportsState();
}

class _ReportsState extends State<_Reports> {
  var _period = AdminReportPeriod.week;
  late Future<AdminReport?> _report = widget.gateway.report(_period);
  bool _sharing = false;

  void _load(AdminReportPeriod period) => setState(() {
    _period = period;
    _report = widget.gateway.report(period);
  });

  Future<void> _export(AdminReport report, {required bool pdf}) async {
    if (_sharing || !widget.gateway.isCurrent) return;
    setState(() => _sharing = true);
    try {
      const exporter = AdminReportExport();
      if (pdf) {
        await exporter.shareSummary(
          report,
          arabic: Localizations.localeOf(context).languageCode == 'ar',
          isCurrent: () => mounted && widget.gateway.isCurrent,
        );
      } else {
        await Clipboard.setData(ClipboardData(text: exporter.csv(report)));
      }
      if (mounted && widget.gateway.isCurrent && !pdf) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              acText(
                context,
                'CSV copied to clipboard.',
                'تم نسخ CSV إلى الحافظة.',
              ),
            ),
          ),
        );
      }
    } on Object catch (e) {
      if (mounted && widget.gateway.isCurrent) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(acFailure(context, e))));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String en, String ar) => acText(context, en, ar);
    final palette = HeritageHomePalette.of(context);
    return AdminHeritagePage(
      back: false,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: t('Back', 'رجوع'),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 38, height: 44),
              onPressed: () => context.go('/admin/manage'),
              icon: AdminHeritageIcon(
                'arrow',
                color: palette.ink,
                mirror: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FutureBuilder<AdminReport?>(
                future: _report,
                builder: (context, snapshot) {
                  final report =
                      snapshot.connectionState == ConnectionState.done &&
                          !snapshot.hasError &&
                          widget.gateway.isCurrent
                      ? snapshot.data
                      : null;
                  if (report == null) return const SizedBox.shrink();
                  Widget action(String label, bool pdf) => OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      foregroundColor: pdf ? palette.iris : palette.ink,
                      side: BorderSide(color: palette.line),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _sharing
                        ? null
                        : () => _export(report, pdf: pdf),
                    child: Text(label),
                  );
                  return Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    children: [
                      action(t('Copy CSV', 'نسخ CSV'), false),
                      action(t('Share PDF', 'مشاركة PDF'), true),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        AdminPageTitle(
          t('Reports & analytics', 'التقارير والتحليلات'),
          t('Understand how RideX is performing.', 'تابع أداء RideX.'),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in AdminReportPeriod.values)
              ChoiceChip(
                label: Text(_periodLabel(context, p)),
                selected: _period == p,
                onSelected: (_) => _load(p),
              ),
          ],
        ),
        const SizedBox(height: 16),
        FutureBuilder<AdminReport?>(
          future: _report,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError ||
                snapshot.data == null ||
                !widget.gateway.isCurrent) {
              return AdminConsoleStateMessage(
                message: snapshot.hasError
                    ? acFailure(context, snapshot.error!)
                    : t(
                        'Report data is unavailable. The approved report service is required.',
                        'بيانات التقرير غير متاحة. يلزم توفر خدمة التقارير المعتمدة.',
                      ),
                retry: () => _load(_period),
              );
            }
            final r = snapshot.data!;
            final rate = r.completionRate;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, box) {
                    final columns = box.maxWidth < 330 ? 1 : 2;
                    final metrics = [
                      (
                        t('New riders', 'ركاب جدد'),
                        acNumber(context, r.newRiders),
                      ),
                      (
                        t('New drivers', 'سائقون جدد'),
                        acNumber(context, r.newDrivers),
                      ),
                      (
                        t('Completion rate', 'نسبة الإكمال'),
                        rate == null
                            ? '—'
                            : NumberFormat(
                                '0.0%',
                                Localizations.localeOf(context).languageCode,
                              ).format(rate),
                      ),
                      (
                        t('Completed rides', 'الرحلات المكتملة'),
                        acNumber(context, r.completed),
                      ),
                    ];
                    return Wrap(
                      spacing: 11,
                      runSpacing: 11,
                      children: [
                        for (final (label, value) in metrics)
                          SizedBox(
                            width:
                                (box.maxWidth - (columns - 1) * 11) / columns,
                            child: AdminConsoleCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(label),
                                  const SizedBox(height: 6),
                                  Text(
                                    value,
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      color:
                                          label ==
                                              t(
                                                'Completion rate',
                                                'نسبة الإكمال',
                                              )
                                          ? palette.aqua
                                          : label ==
                                                t(
                                                  'Completed rides',
                                                  'الرحلات المكتملة',
                                                )
                                          ? palette.ink
                                          : palette.iris,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 6),
                AdminConsoleCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t('Trip outcomes', 'نتائج الرحلات'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          SizedBox(
                            width: 104,
                            height: 104,
                            child: CustomPaint(
                              painter: _OutcomePainter(
                                r.completed,
                                r.cancelled,
                                r.failed,
                                HeritageHomePalette.of(context).iris,
                                HeritageHomePalette.of(context).coral,
                              ),
                              child: Center(
                                child: Text(
                                  rate == null
                                      ? '—'
                                      : NumberFormat(
                                          '0.0%',
                                          Localizations.localeOf(
                                            context,
                                          ).languageCode,
                                        ).format(rate),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${t('Completed', 'مكتملة')} · ${acNumber(context, r.completed)}',
                                ),
                                Text(
                                  '${t('Cancelled', 'ملغاة')} · ${acNumber(context, r.cancelled)}',
                                ),
                                Text(
                                  '${t('Failed', 'فاشلة')} · ${acNumber(context, r.failed)}',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        t(
                          'Rate uses completed, cancelled and failed trips created in this period.',
                          'تُحسب النسبة من الرحلات المكتملة والملغاة والفاشلة التي أُنشئت خلال الفترة.',
                        ),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                AdminConsoleHero(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t('Ride demand', 'الطلب على الرحلات'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 92,
                        child: _DemandBars(
                          buckets: r.buckets,
                          observedAt: r.observedAt,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        t(
                          'Created trips by period',
                          'الرحلات المنشأة حسب الفترة',
                        ),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${t('Updated', 'آخر تحديث')} · ${acDate(context, r.observedAt)}',
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _DemandBars extends StatelessWidget {
  const _DemandBars({required this.buckets, required this.observedAt});
  final List<AdminReportBucket> buckets;
  final DateTime observedAt;
  @override
  Widget build(BuildContext context) {
    final max = buckets.fold<int>(0, (m, b) => math.max(m, b.created));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < buckets.length; i++)
          Expanded(
            child: Semantics(
              label:
                  '${acDate(context, buckets[i].start)}: ${buckets[i].created}',
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  widthFactor: 0.72,
                  child: Container(
                    height: max == 0 ? 1 : 92 * buckets[i].created / max,
                    decoration: BoxDecoration(
                      color:
                          !observedAt.isBefore(buckets[i].start) &&
                              (i == buckets.length - 1 ||
                                  observedAt.isBefore(buckets[i + 1].start))
                          ? const Color(0xffa5a0ff)
                          : const Color(0xff625bf6),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _OutcomePainter extends CustomPainter {
  const _OutcomePainter(
    this.completed,
    this.cancelled,
    this.failed,
    this.iris,
    this.coral,
  );
  final int completed, cancelled, failed;
  final Color iris, coral;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 9;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..isAntiAlias = true;
    final total = completed + cancelled + failed;
    if (total == 0) {
      canvas.drawCircle(center, radius, paint..color = Colors.grey);
      return;
    }
    var start = -math.pi / 2;
    for (final (n, color) in [
      (completed, iris),
      (cancelled, coral),
      (failed, Colors.amber),
    ]) {
      final sweep = 2 * math.pi * n / total;
      canvas.drawArc(rect, start, sweep, false, paint..color = color);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_OutcomePainter old) =>
      completed != old.completed ||
      cancelled != old.cancelled ||
      failed != old.failed ||
      iris != old.iris ||
      coral != old.coral;
}
