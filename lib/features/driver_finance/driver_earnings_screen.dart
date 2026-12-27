import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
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
    final cancelledResult =
        ref.watch(driverPeriodCancelledTripsProvider(_period));
    final cancelledTrips =
        cancelledResult.valueOrNull ?? const <DriverTripHistoryTrip>[];
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context);
    final fontFamily = AppTextStyles.fontFamilyFor(locale);
    final title = driverText(context, 'Earnings', 'الأرباح');
    final now = ref.watch(driverCashClockProvider)();
    final window = DriverEarningsWindow(_period, now);
    final date = DateFormat.MMMd(locale.languageCode);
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
        child: RefreshIndicator(
          color: palette.iris,
          backgroundColor: palette.surface,
          onRefresh: () async {
            ref.invalidate(driverCashEarningsProvider(_period));
            ref.invalidate(driverPeriodCancelledTripsProvider(_period));
            await Future.wait([
              ref.read(driverCashEarningsProvider(_period).future),
              ref.read(driverPeriodCancelledTripsProvider(_period).future),
            ]);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontFamily: fontFamily,
                      color: palette.ink,
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                driverText(context, 'Track your driving income.',
                    'تابع دخلك من القيادة.'),
                style: TextStyle(
                  fontFamily: fontFamily,
                  color: palette.secondary,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 16),
              SegmentedButton<DriverEarningsPeriod>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return palette.soft;
                    }
                    return palette.surface;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return palette.iris;
                    }
                    return palette.secondary;
                  }),
                  side: WidgetStatePropertyAll(
                    BorderSide(color: palette.line),
                  ),
                  textStyle: WidgetStatePropertyAll(
                    TextStyle(
                      fontFamily: fontFamily,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                segments: [
                  for (final p in DriverEarningsPeriod.values)
                    ButtonSegment(value: p, label: Text(periodLabel(p))),
                ],
                selected: {_period},
                onSelectionChanged: (selection) {
                  final next = selection.single;
                  if (next == _period) return;
                  setState(() => _period = next);
                },
              ),
              const SizedBox(height: 16),
              if (result.isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (result.hasError || result.valueOrNull == null)
                DriverFinanceCard(
                  child: Column(
                    children: [
                      const SizedBox(height: 8),
                      Icon(Icons.cloud_off_rounded,
                          size: 32, color: palette.secondary),
                      const SizedBox(height: 8),
                      Text(
                        driverText(context, 'Earnings could not be verified.',
                            'تعذر التحقق من الأرباح.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: fontFamily,
                          color: palette.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      TextButton(
                        onPressed: () {
                          ref.invalidate(driverCashEarningsProvider(_period));
                          ref.invalidate(
                              driverPeriodCancelledTripsProvider(_period));
                        },
                        child: Text(
                          driverText(context, 'Retry', 'إعادة المحاولة'),
                          style: TextStyle(
                            fontFamily: fontFamily,
                            color: palette.iris,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                _EarningsContent(
                  key: ValueKey(
                    '${identityHashCode(ref.watch(sessionControllerProvider))}-${_period.name}',
                  ),
                  data: result.valueOrNull!,
                  cancelledTrips: cancelledTrips,
                  window: window,
                  range: start == end ? start : '$start – $end',
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChartBucket {
  const _ChartBucket({
    required this.id,
    required this.label,
    required this.headerLabel,
    required this.amountFils,
  });

  final String id;
  final String label;
  final String headerLabel;
  final int amountFils;
}

class _EarningsContent extends StatefulWidget {
  const _EarningsContent({
    required this.data,
    required this.cancelledTrips,
    required this.window,
    required this.range,
    super.key,
  });

  final DriverCashEarnings data;
  final List<DriverTripHistoryTrip> cancelledTrips;
  final DriverEarningsWindow window;
  final String range;

  @override
  State<_EarningsContent> createState() => _EarningsContentState();
}

class _EarningsContentState extends State<_EarningsContent> {
  String? _selectedId;

  List<_ChartBucket> _buildWeekBuckets(
    BuildContext context,
    DriverCashEarnings data,
    DriverEarningsWindow window,
  ) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final locale = Localizations.localeOf(context).languageCode;
    final dateFmt = DateFormat.MMMd(locale);
    final weekStartLocal = window.start.add(DriverEarningsWindow.jordanOffset);
    final shortNames = isAr
        ? const ['سبت', 'أحد', 'إثنين', 'ثلاثاء', 'أربعاء', 'خميس', 'جمعة']
        : const ['Sat', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri'];

    final byDay = <DateTime, int>{};
    for (final record in data.trips) {
      final receipt = data.receipts[record.trip.tripId];
      if (receipt == null) continue;
      final local = record.completedAt.add(DriverEarningsWindow.jordanOffset);
      final day = DateTime.utc(local.year, local.month, local.day);
      byDay.update(day, (amount) => amount + receipt.amountFils,
          ifAbsent: () => receipt.amountFils);
    }

    return List.generate(7, (index) {
      final day = DateTime.utc(
        weekStartLocal.year,
        weekStartLocal.month,
        weekStartLocal.day + index,
      );
      final amount = byDay[day] ?? 0;
      return _ChartBucket(
        id: 'd-${day.year}-${day.month}-${day.day}',
        label: shortNames[index],
        headerLabel: dateFmt.format(day),
        amountFils: amount,
      );
    });
  }

  List<_ChartBucket> _buildMonthBuckets(
    BuildContext context,
    DriverCashEarnings data,
    DriverEarningsWindow window,
  ) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final locale = Localizations.localeOf(context).languageCode;
    final dateFmt = DateFormat.MMMd(locale);
    final monthStartLocal = window.start.add(DriverEarningsWindow.jordanOffset);
    final year = monthStartLocal.year;
    final month = monthStartLocal.month;
    final daysInMonth = DateTime.utc(year, month + 1, 0).day;

    final totals = List<int>.filled(5, 0);
    for (final record in data.trips) {
      final receipt = data.receipts[record.trip.tripId];
      if (receipt == null) continue;
      final local = record.completedAt.add(DriverEarningsWindow.jordanOffset);
      if (local.year != year || local.month != month) continue;
      final idx = ((local.day - 1) ~/ 7).clamp(0, 4);
      totals[idx] += receipt.amountFils;
    }

    final bucketCount = daysInMonth > 28 ? 5 : 4;
    return List.generate(bucketCount, (index) {
      final startDay = index * 7 + 1;
      final endDay = (index == bucketCount - 1)
          ? daysInMonth
          : (startDay + 6).clamp(1, daysInMonth);
      final rangeStart = DateTime.utc(year, month, startDay);
      final rangeEnd = DateTime.utc(year, month, endDay);
      final header = startDay == endDay
          ? dateFmt.format(rangeStart)
          : '${dateFmt.format(rangeStart)} – ${dateFmt.format(rangeEnd)}';
      return _ChartBucket(
        id: 'w-${index + 1}',
        label: isAr ? 'أ${index + 1}' : 'W${index + 1}',
        headerLabel: header,
        amountFils: totals[index],
      );
    });
  }

  String _defaultBucketId(List<_ChartBucket> buckets, DriverEarningsWindow w) {
    final nonEmpty = buckets.where((b) => b.amountFils > 0).toList();
    if (nonEmpty.isNotEmpty) return nonEmpty.last.id;
    if (w.period == DriverEarningsPeriod.week) {
      final today = w.localDate;
      final todayId = 'd-${today.year}-${today.month}-${today.day}';
      if (buckets.any((b) => b.id == todayId)) return todayId;
    }
    return buckets.last.id;
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final window = widget.window;
    final palette = HeritageHomePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final locale = Localizations.localeOf(context);
    final fontFamily = AppTextStyles.fontFamilyFor(locale);
    final date = DateFormat.MMMd(locale.languageCode);
    final headingStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
          fontFamily: fontFamily,
          color: palette.ink,
          fontWeight: FontWeight.w700,
        );

    final heroInk = isDark ? const Color(0xFF19162B) : Colors.white;
    final heroMutedInk = isDark
        ? const Color(0xFF19162B).withValues(alpha: 0.78)
        : Colors.white.withValues(alpha: 0.85);
    final heroPillBg = isDark
        ? const Color(0xFF19162B).withValues(alpha: 0.14)
        : Colors.white.withValues(alpha: 0.18);

    final verifiedCount = data.receipts.length;
    final avgFils = verifiedCount > 0 ? data.verifiedFils ~/ verifiedCount : 0;
    final missingAllReceipts = data.trips.isNotEmpty && data.receipts.isEmpty;

    final buckets = switch (window.period) {
      DriverEarningsPeriod.today => const <_ChartBucket>[],
      DriverEarningsPeriod.week => _buildWeekBuckets(context, data, window),
      DriverEarningsPeriod.month => _buildMonthBuckets(context, data, window),
    };
    final selectedBucket = buckets.isEmpty
        ? null
        : buckets.firstWhere(
            (b) => b.id == _selectedId,
            orElse: () => buckets.firstWhere(
              (b) => b.id == _defaultBucketId(buckets, window),
              orElse: () => buckets.last,
            ),
          );
    final maxFils = buckets.fold<int>(
      1,
      (largest, b) => largest > b.amountFils ? largest : b.amountFils,
    );

    final emptySubtitle = switch (window.period) {
      DriverEarningsPeriod.today => driverText(
          context,
          'No completed trips today yet. Head online to start earning.',
          'لا توجد رحلات مكتملة اليوم بعد. اتصل بالإنترنت لبدء الكسب.',
        ),
      DriverEarningsPeriod.week => driverText(
          context,
          'Completed cash trips this week will appear here.',
          'ستظهر الرحلات النقدية المكتملة هذا الأسبوع هنا.',
        ),
      DriverEarningsPeriod.month => driverText(
          context,
          'Completed cash trips this month will appear here.',
          'ستظهر الرحلات النقدية المكتملة هذا الشهر هنا.',
        ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Hero Verified Cash card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [palette.iris, const Color(0xFF9C97FF)]
                  : [palette.iris, const Color(0xFF4A43D8)],
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: palette.shadowIris,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      driverText(context, 'Verified cash', 'النقد المؤكد'),
                      style: TextStyle(
                        fontFamily: fontFamily,
                        color: heroMutedInk,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: heroPillBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      widget.range,
                      style: TextStyle(
                        fontFamily: fontFamily,
                        color: heroInk,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                missingAllReceipts
                    ? driverText(context, 'Unavailable', 'غير متاح')
                    : driverCashLabel(context, data.verifiedFils),
                key: const ValueKey('driver-verified-earnings'),
                style: TextStyle(
                  fontFamily: fontFamily,
                  color: heroInk,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (!data.complete) ...[
                const SizedBox(height: 8),
                Text(
                  driverText(
                    context,
                    'Some receipts could not be verified. The amount shown covers verified receipts only.',
                    'تعذر التحقق من بعض الإيصالات. يشمل المبلغ المعروض الإيصالات المؤكدة فقط.',
                  ),
                  style: TextStyle(
                    fontFamily: fontFamily,
                    color: heroMutedInk,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Balanced 2+1 summary metrics (Completed, Cancelled, Avg per trip)
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                icon: Icons.check_circle_outline_rounded,
                iconColor: palette.aqua,
                label: driverText(context, 'Completed trips', 'رحلات مكتملة'),
                value: '${data.trips.length}',
                fontFamily: fontFamily,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricCard(
                icon: Icons.cancel_outlined,
                iconColor: palette.coral,
                label: driverText(context, 'Cancelled trips', 'رحلات ملغاة'),
                value: '${widget.cancelledTrips.length}',
                fontFamily: fontFamily,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _CompactMetricRow(
          icon: Icons.trending_up_rounded,
          iconColor: palette.iris,
          label: driverText(context, 'Avg per trip', 'المتوسط للرحلة'),
          value: missingAllReceipts || data.trips.isEmpty
              ? '—'
              : driverCashLabel(context, avgFils),
          fontFamily: fontFamily,
        ),
        const SizedBox(height: 14),

        // Interactive Analyzer Chart (Week: 7-day Sat-Fri, Month: W1-W5)
        if (buckets.isNotEmpty) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  driverText(
                      context, 'Earnings overview', 'نظرة عامة على الأرباح'),
                  style: headingStyle,
                ),
              ),
              if (selectedBucket != null && !missingAllReceipts)
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: palette.soft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${selectedBucket.headerLabel} · ${driverCashLabel(context, selectedBucket.amountFils)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: fontFamily,
                        color: palette.iris,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          DriverFinanceCard(
            child: SizedBox(
              height: 126,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final bucket in buckets)
                    Expanded(
                      child: _ChartBar(
                        bucket: bucket,
                        selected: bucket.id == selectedBucket?.id,
                        ratio: bucket.amountFils / maxFils,
                        fontFamily: fontFamily,
                        onTap: () => setState(() => _selectedId = bucket.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],

        // Empty State OR Recent Earnings List
        if (data.trips.isEmpty)
          DriverFinanceCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
              child: Column(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: palette.soft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.directions_car_outlined,
                      color: palette.iris,
                      size: 24,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    driverText(
                      context,
                      'No completed Cash trips in this period.',
                      'لا توجد رحلات نقدية مكتملة في هذه الفترة.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      color: palette.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    emptySubtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      color: palette.secondary,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ActionChip(
                    avatar:
                        Icon(Icons.home_rounded, size: 16, color: palette.iris),
                    backgroundColor: palette.soft,
                    side: BorderSide.none,
                    label: Text(
                      driverText(
                          context, 'Go to Driver Home', 'الذهاب للرئيسية'),
                      style: TextStyle(
                        fontFamily: fontFamily,
                        color: palette.iris,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    onPressed: () => context.go('/driver/home'),
                  ),
                ],
              ),
            ),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  driverText(context, 'Recent earnings', 'أحدث الأرباح'),
                  style: headingStyle,
                ),
              ),
              TextButton(
                onPressed: () => context.go('/history'),
                child: Text(
                  driverText(context, 'View all', 'عرض الكل'),
                  style: TextStyle(
                    fontFamily: fontFamily,
                    color: palette.iris,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          for (final record in data.trips.take(3))
            DriverFinanceCard(
              onTap: () => context.push('/history/${record.trip.tripId}'),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: palette.soft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.payments_outlined,
                    color: palette.iris,
                    size: 20,
                  ),
                ),
                title: Text(
                  record.trip.destination.displayValue,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    color: palette.ink,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  date.format(
                    record.completedAt.add(DriverEarningsWindow.jordanOffset),
                  ),
                  style: TextStyle(
                    fontFamily: fontFamily,
                    color: palette.secondary,
                    fontSize: 12,
                  ),
                ),
                trailing: Text(
                  switch (data.receipts[record.trip.tripId]) {
                    final receipt? =>
                      driverCashLabel(context, receipt.amountFils),
                    null => '—',
                  },
                  style: TextStyle(
                    fontFamily: fontFamily,
                    color: palette.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
        ],
        if (widget.cancelledTrips.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  driverText(context, 'Cancelled trips', 'الرحلات الملغاة'),
                  style: headingStyle,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.coral.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${widget.cancelledTrips.length}',
                  style: TextStyle(
                    fontFamily: fontFamily,
                    color: palette.coral,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final trip in widget.cancelledTrips)
            DriverFinanceCard(
              onTap: () => context.push('/history/${trip.tripId}'),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: palette.coral.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.cancel_outlined,
                    color: palette.coral,
                    size: 20,
                  ),
                ),
                title: Text(
                  trip.destination.displayValue,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    color: palette.ink,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  '${trip.pickup.displayValue} · ${date.format(trip.updatedAt.add(DriverEarningsWindow.jordanOffset))}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    color: palette.secondary,
                    fontSize: 12,
                  ),
                ),
                trailing: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: palette.coral.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    driverText(context, 'Cancelled', 'ملغاة'),
                    style: TextStyle(
                      fontFamily: fontFamily,
                      color: palette.coral,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _CompactMetricRow extends StatelessWidget {
  const _CompactMetricRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.fontFamily,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final String fontFamily;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.line),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: fontFamily,
                color: palette.secondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: fontFamily,
              color: palette.ink,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.fontFamily,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final String fontFamily;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: iconColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    color: palette.secondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: fontFamily,
              color: palette.ink,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChartBar extends StatelessWidget {
  const _ChartBar({
    required this.bucket,
    required this.selected,
    required this.ratio,
    required this.fontFamily,
    required this.onTap,
  });

  final _ChartBucket bucket;
  final bool selected;
  final double ratio;
  final String fontFamily;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final hasEarnings = bucket.amountFils > 0;
    final barHeight = hasEarnings ? (16.0 + 72.0 * ratio.clamp(0.0, 1.0)) : 8.0;
    final barColor = selected
        ? palette.iris
        : hasEarnings
            ? palette.iris.withValues(alpha: 0.35)
            : palette.chipBg;

    return Semantics(
      selected: selected,
      button: true,
      label:
          '${bucket.headerLabel} · ${driverCashLabel(context, bucket.amountFils)}',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: 22,
                height: barHeight,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(8),
                  border: !hasEarnings && selected
                      ? Border.all(color: palette.iris, width: 1.5)
                      : null,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                bucket.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: fontFamily,
                  color: selected ? palette.iris : palette.secondary,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
