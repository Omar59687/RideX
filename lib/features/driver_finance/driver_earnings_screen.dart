import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

import 'driver_finance_providers.dart';
import 'driver_finance_widgets.dart';

class DriverEarningsScreen extends ConsumerStatefulWidget {
  const DriverEarningsScreen({super.key});

  @override
  ConsumerState<DriverEarningsScreen> createState() => _DriverEarningsState();
}

class _DriverEarningsState extends ConsumerState<DriverEarningsScreen> {
  DriverEarningsPeriod _period = DriverEarningsPeriod.week;

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(driverCashEarningsProvider(_period));
    final palette = HeritageHomePalette.of(context);
    final title = driverText(context, 'Earnings', 'الأرباح');
    final now = ref.watch(driverCashClockProvider)();
    final window = DriverEarningsWindow(_period, now);
    final locale = Localizations.localeOf(context).languageCode;
    final date = DateFormat.MMMd(locale);
    final start =
        date.format(window.start.add(DriverEarningsWindow.jordanOffset));
    final end = date.format(window.localDate);
    String periodLabel(DriverEarningsPeriod period) => switch (period) {
          DriverEarningsPeriod.today => driverText(context, 'Today', 'اليوم'),
          DriverEarningsPeriod.week => driverText(context, 'Week', 'الأسبوع'),
          DriverEarningsPeriod.month => driverText(context, 'Month', 'الشهر'),
        };

    return Scaffold(
      backgroundColor: palette.bg,
      bottomNavigationBar: const DriverFinanceNavigation(index: 1),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineMedium),
            Text(
                driverText(context, 'Track your driving income.',
                    'تابع دخلك من القيادة.'),
                style: TextStyle(color: palette.secondary)),
            const SizedBox(height: 16),
            SegmentedButton<DriverEarningsPeriod>(
              showSelectedIcon: false,
              segments: [
                for (final p in DriverEarningsPeriod.values)
                  ButtonSegment(value: p, label: Text(periodLabel(p))),
              ],
              selected: {_period},
              onSelectionChanged: (selection) {
                final next = selection.single;
                if (next == _period) return;
                setState(() {
                  _period = next;
                  ref.invalidate(driverCashEarningsProvider(_period));
                });
              },
            ),
            const SizedBox(height: 16),
            if (result.isLoading)
              const Center(child: CircularProgressIndicator())
            else if (result.hasError || result.valueOrNull == null)
              DriverFinanceCard(
                child: Column(
                  children: [
                    Text(driverText(context, 'Earnings could not be verified.',
                        'تعذر التحقق من الأرباح.')),
                    TextButton(
                      onPressed: () =>
                          ref.invalidate(driverCashEarningsProvider(_period)),
                      child:
                          Text(driverText(context, 'Retry', 'إعادة المحاولة')),
                    ),
                  ],
                ),
              )
            else
              _EarningsContent(
                key: ObjectKey(ref.watch(sessionControllerProvider)),
                data: result.valueOrNull!,
                range: start == end ? start : '$start – $end',
              ),
          ],
        ),
      ),
    );
  }
}

class _EarningsContent extends StatefulWidget {
  const _EarningsContent({required this.data, required this.range, super.key});
  final DriverCashEarnings data;
  final String range;

  @override
  State<_EarningsContent> createState() => _EarningsContentState();
}

class _EarningsContentState extends State<_EarningsContent> {
  DateTime? _selection;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final date = DateFormat.MMMd(locale);
    final heading = Theme.of(context).textTheme.titleMedium;
    final byDay = <DateTime, int>{};
    for (final record in data.trips.reversed) {
      final receipt = data.receipts[record.trip.tripId];
      if (receipt == null) continue;
      final local = record.completedAt.add(DriverEarningsWindow.jordanOffset);
      final day = DateTime.utc(local.year, local.month, local.day);
      byDay.update(day, (amount) => amount + receipt.amountFils,
          ifAbsent: () => receipt.amountFils);
    }
    final visibleDays = byDay.keys.toList();
    final selected = byDay.containsKey(_selection)
        ? _selection
        : visibleDays.isEmpty
            ? null
            : visibleDays.last;
    final max = byDay.values
        .fold<int>(1, (largest, value) => largest > value ? largest : value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: palette.iris,
            borderRadius: BorderRadius.circular(22),
          ),
          child: DefaultTextStyle(
            style: TextStyle(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF19162B)
                  : Colors.white,
              fontSize: 14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(driverText(context, 'Verified cash', 'النقد المؤكد')),
                Text(
                  data.trips.isNotEmpty && data.receipts.isEmpty
                      ? driverText(context, 'Unavailable', 'غير متاح')
                      : driverCashLabel(context, data.verifiedFils),
                  key: const ValueKey('driver-verified-earnings'),
                  style: const TextStyle(
                      fontSize: 28, fontWeight: FontWeight.w800),
                ),
                Text(widget.range),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        DriverFinanceCard(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(driverText(
                context, 'Completed Cash trips', 'الرحلات النقدية المكتملة')),
            Text('${data.trips.length}', style: heading),
            if (!data.complete)
              Text(driverText(
                  context,
                  'Some receipts could not be verified. The amount shown covers verified receipts only.',
                  'تعذر التحقق من بعض الإيصالات. يشمل المبلغ المعروض الإيصالات المؤكدة فقط.')),
            if (data.trips.isEmpty)
              Text(driverText(
                  context,
                  'No completed Cash trips in this period.',
                  'لا توجد رحلات نقدية مكتملة في هذه الفترة.')),
          ],
        )),
        if (selected != null) ...[
          Text(
              driverText(context, 'Earnings overview', 'نظرة عامة على الأرباح'),
              style: heading),
          const SizedBox(height: 8),
          DriverFinanceCard(
            child: Column(
              children: [
                Text(
                    '${date.format(selected)} · ${driverCashLabel(context, byDay[selected]!)}'),
                SizedBox(
                  height: 115,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final day in visibleDays)
                        Semantics(
                          selected: day == selected,
                          button: true,
                          label:
                              '${date.format(day)} · ${driverCashLabel(context, byDay[day]!)}',
                          child: InkWell(
                            onTap: () => setState(() => _selection = day),
                            child: SizedBox(
                              width: 60,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Container(
                                    width: 20,
                                    height: 8.0 + 64.0 * byDay[day]! / max,
                                    decoration: BoxDecoration(
                                      color: day == selected
                                          ? palette.iris
                                          : palette.chipBg,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                  Text(date.format(day),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        Row(
          children: [
            Expanded(
                child: Text(
                    driverText(context, 'Recent earnings', 'أحدث الأرباح'),
                    style: heading)),
            TextButton(
              onPressed: () => context.go('/history'),
              child: Text(driverText(context, 'View all', 'عرض الكل')),
            ),
          ],
        ),
        for (final record in data.trips.take(3))
          DriverFinanceCard(
            onTap: () => context.push('/history/${record.trip.tripId}'),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(record.trip.destination.displayValue),
              subtitle: Text(date.format(
                  record.completedAt.add(DriverEarningsWindow.jordanOffset))),
              trailing: Text(switch (data.receipts[record.trip.tripId]) {
                final receipt? => driverCashLabel(context, receipt.amountFils),
                null => '—',
              }),
            ),
          ),
      ],
    );
  }
}
