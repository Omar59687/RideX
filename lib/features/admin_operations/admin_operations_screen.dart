import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/providers/admin_operations_provider.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/google_admin_operations_map.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';
import 'package:ridex/features/driver_finance/driver_finance_widgets.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

import 'admin_operations_contract.dart';

String _t(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

String _shortRef(String id) {
  final compact = id.replaceAll('-', '').toUpperCase();
  final slice = compact.length > 6 ? compact.substring(0, 6) : compact;
  return '#$slice';
}

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  final first = String.fromCharCode(parts.first.runes.first).toUpperCase();
  if (parts.length == 1) {
    return first;
  }
  final last = String.fromCharCode(parts.last.runes.first).toUpperCase();
  return '$first$last';
}

String? _vehicleLabel(AdminDriverPosition driver) {
  final modelParts = [
    driver.vehicleColor,
    driver.vehicleMake,
    driver.vehicleModel,
  ].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty);
  final desc = modelParts.join(' ');
  final plate = driver.vehiclePlate?.trim() ?? '';
  if (desc.isNotEmpty && plate.isNotEmpty) return '$desc · $plate';
  if (desc.isNotEmpty) return desc;
  if (plate.isNotEmpty) return plate;
  return null;
}

String? _fareLabel(BuildContext context, AdminActiveTrip trip) {
  final fils = trip.fareFils;
  if (fils == null) return null;
  final currency = trip.currency?.trim().toUpperCase();
  if (currency == null || currency.isEmpty || currency == 'JOD') {
    return driverCashLabel(context, fils);
  }
  final locale = Localizations.localeOf(context).languageCode;
  final format = NumberFormat.decimalPattern(locale)
    ..minimumFractionDigits = 2
    ..maximumFractionDigits = 3;
  return '${format.format(fils / 1000)} $currency';
}

Color _goldColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFF5B74C)
        : const Color(0xFFB87400);

class AdminOperationsScreen extends ConsumerWidget {
  const AdminOperationsScreen({super.key, this.operations = false});
  final bool operations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    final reader = ref.watch(adminOperationsReaderProvider);
    if (!hasAdminOperationsRole(session) ||
        reader == null ||
        !reader.isCurrent) {
      return _AdminShell(operations: operations, body: [
        _StatusBanner(
          icon: Icons.admin_panel_settings_outlined,
          color: HeritageHomePalette.of(context).coral,
          text: _t(
            context,
            'Admin data unavailable. An active Admin session and configured backend are required.',
            'بيانات الإدارة غير متاحة. يلزم حساب مشرف نشط وخادم مهيأ.',
          ),
        ),
      ]);
    }
    return _AdminSurface(
      key: ValueKey((session, reader, operations)),
      reader: reader,
      operations: operations,
    );
  }
}

class _AdminSurface extends ConsumerStatefulWidget {
  const _AdminSurface({
    super.key,
    required this.reader,
    required this.operations,
  });
  final AdminOperationsReader reader;
  final bool operations;

  @override
  ConsumerState<_AdminSurface> createState() => _AdminSurfaceState();
}

enum _Filter { all, drivers, trips }

class _AdminSurfaceState extends ConsumerState<_AdminSurface>
    with WidgetsBindingObserver {
  static const _refreshInterval = Duration(seconds: 15);
  static const _retention = Duration(seconds: 30);
  final _clock = Stopwatch()..start();
  final _detailsKey = GlobalKey();
  Timer? _poll;
  Timer? _expiry;
  AdminOperationsSnapshot? _snapshot;
  Duration _readStarted = Duration.zero;
  _Filter _filter = _Filter.all;
  (bool, String)? _selected;
  bool _loading = true, _busy = false, _failed = false, _denied = false;
  bool _foreground = true;
  int _generation = 0;

  bool get _visible => _foreground && ModalRoute.isCurrentOf(context) != false;
  String t(String en, String ar) => _t(context, en, ar);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _foreground) _resume();
    });
  }

  void _resume() {
    _poll ??= Timer.periodic(_refreshInterval, (_) => unawaited(_refresh()));
    unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _resume();
    } else {
      _poll?.cancel();
      _poll = null;
      _expiry?.cancel();
      _generation++;
      setState(() {
        _snapshot = null;
        _busy = false;
        _loading = true;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _expiry?.cancel();
    _clock.stop();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!_visible || _busy || _denied) return;
    final generation = ++_generation;
    final started = _clock.elapsed;
    setState(() => _busy = true);
    bool owned() => mounted && generation == _generation;
    try {
      if (!widget.reader.isCurrent) throw const AdminOperationsDenied();
      final result = await widget.reader.read(operations: widget.operations);
      if (!owned()) return;
      if (!widget.reader.isCurrent) throw const AdminOperationsDenied();
      setState(() {
        _snapshot = result;
        _readStarted = started;
        _failed = false;
      });
      _scheduleExpiry();
    } on AdminOperationsDenied {
      if (!owned()) return;
      _poll?.cancel();
      _poll = null;
      _expiry?.cancel();
      setState(() {
        _snapshot = null;
        _selected = null;
        _denied = true;
      });
    } on Object {
      if (!owned()) return;
      setState(() => _failed = true);
    } finally {
      if (owned()) {
        setState(() {
          _busy = false;
          _loading = false;
        });
      }
    }
  }

  DateTime _serverNow(AdminOperationsSnapshot data) =>
      data.observedAt.add(_clock.elapsed - _readStarted);

  void _scheduleExpiry() {
    _expiry?.cancel();
    final data = _snapshot;
    if (data == null) return;
    final remaining = _retention - (_clock.elapsed - _readStarted);
    if (remaining <= Duration.zero) return;
    var next = remaining;
    for (final driver in data.drivers) {
      final until = driver.positionUntil;
      if (until == null) continue;
      final delay = until.difference(_serverNow(data));
      if (delay > Duration.zero && delay < next) next = delay;
    }
    _expiry = Timer(next, () {
      if (!mounted) return;
      setState(() {});
      _scheduleExpiry();
    });
  }

  AdminGps _gps(AdminOperationsSnapshot data, AdminDriverPosition driver) =>
      driver.gps == AdminGps.fresh &&
              !(driver.positionUntil?.isAfter(_serverNow(data)) ?? false)
          ? AdminGps.stale
          : driver.gps;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final authorized = widget.reader.isCurrent && !_denied;
    final data =
        authorized && _visible && _clock.elapsed - _readStarted < _retention
            ? _snapshot
            : null;
    final statusColor = _failed && data != null
        ? _goldColor(context)
        : _failed
            ? palette.coral
            : palette.aqua;
    return _AdminShell(
      operations: widget.operations,
      onRefresh: authorized ? _refresh : null,
      body: [
        if (widget.operations) ...[
          Text(
            t('Live operations', 'العمليات المباشرة'),
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800, color: palette.ink),
          ),
          const SizedBox(height: 2),
          Text(
            t(
              'Real-time fleet positions and active rides across Jordan.',
              'مواقع الأسطول والرحلات النشطة في الأردن.',
            ),
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: palette.secondary),
          ),
        ] else ...[
          Text(
            t('Admin dashboard', 'لوحة الإدارة'),
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800, color: palette.ink),
          ),
          const SizedBox(height: 2),
          Text(
            t('Here’s what’s happening on RideX.', 'إليك ما يحدث على RideX.'),
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: palette.secondary),
          ),
        ],
        const SizedBox(height: 12),
        if (!authorized)
          _StatusBanner(
            icon: Icons.lock_outline_rounded,
            color: palette.coral,
            text: t(
              'Admin access could not be verified.',
              'تعذر التحقق من صلاحية المشرف.',
            ),
          )
        else ...[
          Container(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 4, 6),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.line),
            ),
            child: Row(children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: _busy ? palette.iris : statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _busy
                        ? t('Refreshing…', 'جارٍ التحديث…')
                        : _failed && data != null
                            ? t(
                                'Refresh failed. Showing the previous snapshot.',
                                'تعذر التحديث. تُعرض اللقطة السابقة.',
                              )
                            : data != null
                                ? t(
                                    'Updated every 15 seconds while visible',
                                    'تحديث كل ١٥ ثانية أثناء العرض',
                                  )
                                : _failed
                                    ? t(
                                        'The backend snapshot could not be loaded.',
                                        'تعذر تحميل لقطة الخادم.',
                                      )
                                    : _loading
                                        ? t('Loading…', 'جارٍ التحميل…')
                                        : t(
                                            'No current snapshot available.',
                                            'لا تتوفر لقطة حديثة.',
                                          ),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: _failed ? statusColor : palette.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ),
              IconButton(
                tooltip: t('Refresh', 'تحديث'),
                onPressed: _busy ? null : _refresh,
                icon:
                    Icon(Icons.refresh_rounded, size: 20, color: palette.iris),
              ),
            ]),
          ),
          if (_busy)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  color: palette.iris,
                  backgroundColor: palette.soft,
                ),
              ),
            ),
          const SizedBox(height: 14),
          if (data != null)
            ...(widget.operations ? _operations(data) : _dashboard(data)),
        ],
      ],
    );
  }

  String _count(AdminOperationsSnapshot data, AdminCount key) {
    final value = data.counts[key];
    return value == null
        ? '—'
        : NumberFormat.decimalPattern(
                Localizations.localeOf(context).languageCode)
            .format(value);
  }

  Widget _metric(
    AdminOperationsSnapshot data,
    AdminCount key,
    String title, {
    required String subtitle,
    required IconData icon,
    required Color accent,
    bool fullWidth = false,
    VoidCallback? onTap,
  }) {
    final palette = HeritageHomePalette.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final chevron =
        isRtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded;
    return DriverFinanceCard(
      onTap: onTap,
      child: fullWidth
          ? Row(
              children: [
                _IconBadge(icon: icon, color: accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: palette.ink,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: palette.secondary,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  _count(data, key),
                  key: ValueKey('admin-count-${key.name}'),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: palette.ink,
                      ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(chevron, size: 20, color: palette.secondary),
                ],
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _IconBadge(icon: icon, color: accent, size: 34),
                    const Spacer(),
                    if (onTap != null)
                      Icon(chevron, size: 18, color: palette.secondary),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  _count(data, key),
                  key: ValueKey('admin-count-${key.name}'),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: palette.ink,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: palette.secondary,
                      ),
                ),
              ],
            ),
    );
  }

  List<Widget> _dashboard(AdminOperationsSnapshot data) {
    final palette = HeritageHomePalette.of(context);
    final gold = _goldColor(context);
    final locale = Localizations.localeOf(context).languageCode;
    final weekTotal = data.week.fold<int>(0, (total, count) => total + count);
    final max =
        data.week.fold<int>(1, (left, right) => left > right ? left : right);

    return [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF242233), Color(0xFF332D5E)],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: const Color(0xFF7C76FF).withValues(alpha: 0.25),
          ),
          boxShadow: palette.controlShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    t(
                      'Completed rides this week',
                      'الرحلات المكتملة هذا الأسبوع',
                    ),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF7C76FF).withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    t('7-day view', 'عرض ٧ أيام'),
                    style: const TextStyle(
                      color: Color(0xFFCFCBE0),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              data.week.isEmpty
                  ? '—'
                  : NumberFormat.decimalPattern(locale).format(weekTotal),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              t(
                'Saturday onwards · Jordan time',
                'من السبت · بتوقيت الأردن',
              ),
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var index = 0; index < 7; index++)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final isFuture = index >= data.week.length;
                        final count = isFuture ? 0 : data.week[index];
                        final dayDate =
                            data.weekStart.add(Duration(days: index));
                        final dayName = DateFormat.E(locale).format(dayDate);
                        final isToday = index == data.week.length - 1;
                        final barHeight = isFuture
                            ? 0.0
                            : (count == 0 ? 4.0 : 60.0 * count / max);
                        return Semantics(
                          label: isFuture
                              ? '$dayName: ${t('upcoming', 'قادم')}'
                              : '$dayName: $count',
                          child: Column(
                            children: [
                              SizedBox(
                                height: 16,
                                child: !isFuture && count > 0
                                    ? Text(
                                        NumberFormat.decimalPattern(locale)
                                            .format(count),
                                        style: TextStyle(
                                          color: isToday
                                              ? Colors.white
                                              : Colors.white60,
                                          fontSize: 10,
                                          fontWeight: isToday
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      )
                                    : null,
                              ),
                              const SizedBox(height: 2),
                              Container(
                                height: 64,
                                width: 18,
                                decoration: BoxDecoration(
                                  color: Colors.white
                                      .withValues(alpha: isFuture ? 0.04 : 0.1),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: barHeight > 0
                                      ? Container(
                                          height: barHeight,
                                          width: 18,
                                          decoration: BoxDecoration(
                                            color: isToday
                                                ? const Color(0xFF66D0D5)
                                                : const Color(0xFF7C76FF),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                dayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isFuture
                                      ? Colors.white30
                                      : (isToday
                                          ? Colors.white
                                          : Colors.white70),
                                  fontSize: 11,
                                  fontWeight: isToday
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      _SectionHeader(
        title: t('Platform overview', 'نظرة عامة على المنصة'),
        subtitle: t('Tap any card to inspect details', 'اضغط لعرض التفاصيل'),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: _metric(
            data,
            AdminCount.riders,
            t('Registered riders', 'الركاب المسجلون'),
            subtitle: t('Tap to view', 'اضغط للعرض'),
            icon: Icons.people_outline_rounded,
            accent: palette.iris,
            onTap: () => context.push('/admin/riders'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _metric(
            data,
            AdminCount.drivers,
            t('Registered drivers', 'السائقون المسجلون'),
            subtitle: t('Tap to view', 'اضغط للعرض'),
            icon: Icons.badge_outlined,
            accent: palette.aqua,
            onTap: () => context.push('/admin/drivers'),
          ),
        ),
      ]),
      Row(children: [
        Expanded(
          child: _metric(
            data,
            AdminCount.active,
            t('Active rides', 'الرحلات النشطة'),
            subtitle: t('Live right now', 'مباشر الآن'),
            icon: Icons.route_rounded,
            accent: palette.coral,
            onTap: () => context.push('/admin/operations'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _metric(
            data,
            AdminCount.online,
            t('Drivers with fresh GPS', 'السائقون بموقع حديث'),
            subtitle: t('Live right now', 'مباشر الآن'),
            icon: Icons.gps_fixed_rounded,
            accent: palette.aqua,
            onTap: () => context.push('/admin/operations'),
          ),
        ),
      ]),
      Row(children: [
        Expanded(
          child: _metric(
            data,
            AdminCount.approved,
            t('Approved drivers', 'السائقون المعتمدون'),
            subtitle: t('Ready for dispatch', 'جاهزون للعمل'),
            icon: Icons.verified_user_outlined,
            accent: palette.iris,
            onTap: () => context.push('/admin/drivers'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _metric(
            data,
            AdminCount.completed,
            t('Completed rides · all time', 'الرحلات المكتملة · الإجمالي'),
            subtitle: t('Tap to view history', 'اضغط لعرض السجل'),
            icon: Icons.task_alt_rounded,
            accent: gold,
            onTap: () => context.push('/admin/trips'),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      _SectionHeader(
        title: t('Needs attention', 'يحتاج إلى انتباه'),
        subtitle: t('Items awaiting admin review', 'عناصر بانتظار المراجعة'),
      ),
      const SizedBox(height: 8),
      _metric(
        data,
        AdminCount.pending,
        t('Pending driver applications', 'طلبات السائقين المعلقة'),
        subtitle: t('Awaiting review', 'بانتظار المراجعة'),
        icon: Icons.assignment_ind_outlined,
        accent: gold,
        fullWidth: true,
        onTap: () => context.push('/admin/applications'),
      ),
      _metric(
        data,
        AdminCount.support,
        t('Support requests awaiting response', 'طلبات الدعم بانتظار الرد'),
        subtitle: t('Awaiting review', 'بانتظار المراجعة'),
        icon: Icons.support_agent_rounded,
        accent: palette.coral,
        fullWidth: true,
        onTap: () => context.push('/admin/support'),
      ),
      const SizedBox(height: 10),
      _SectionHeader(
        title: t('Quick actions', 'إجراءات سريعة'),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _QuickActionChip(
            icon: Icons.map_outlined,
            label: t('Live operations', 'العمليات المباشرة'),
            color: palette.aqua,
            onTap: () => context.push('/admin/operations'),
          ),
          _QuickActionChip(
            icon: Icons.payments_outlined,
            label: t('Cash payment summaries', 'ملخصات المدفوعات النقدية'),
            color: palette.iris,
            onTap: () => context.push('/admin/finances'),
          ),
          _QuickActionChip(
            icon: Icons.assignment_outlined,
            label: t('Review applications', 'مراجعة الطلبات'),
            color: gold,
            onTap: () => context.push('/admin/applications'),
          ),
        ],
      ),
    ];
  }

  String _driverStateLabel(DriverAvailabilityState state) => switch (state) {
        DriverAvailabilityState.available => t('Available', 'متاح'),
        DriverAvailabilityState.reserved => t('Reserved', 'محجوز'),
        DriverAvailabilityState.onTrip => t('Assigned', 'في رحلة'),
        DriverAvailabilityState.offline => t('Offline', 'غير متصل'),
      };

  Color _driverStateColor(
          BuildContext context, DriverAvailabilityState state) =>
      switch (state) {
        DriverAvailabilityState.available =>
          HeritageHomePalette.of(context).aqua,
        DriverAvailabilityState.reserved => _goldColor(context),
        DriverAvailabilityState.onTrip => HeritageHomePalette.of(context).iris,
        DriverAvailabilityState.offline =>
          HeritageHomePalette.of(context).secondary,
      };

  String _gpsStateLabel(AdminGps gps) => switch (gps) {
        AdminGps.fresh => t('Fresh GPS', 'موقع حديث'),
        AdminGps.stale => t('Stale GPS', 'موقع قديم'),
        AdminGps.missing => t('No GPS record', 'لا يوجد سجل موقع'),
        AdminGps.unavailable => t('GPS unavailable', 'الموقع غير متاح'),
      };

  Color _gpsStateColor(BuildContext context, AdminGps gps) => switch (gps) {
        AdminGps.fresh => HeritageHomePalette.of(context).aqua,
        AdminGps.stale => _goldColor(context),
        AdminGps.missing => HeritageHomePalette.of(context).coral,
        AdminGps.unavailable => HeritageHomePalette.of(context).secondary,
      };

  Color _tripStatusColor(
          BuildContext context, DriverTripLifecycleStatus status) =>
      switch (status) {
        DriverTripLifecycleStatus.accepted =>
          HeritageHomePalette.of(context).iris,
        DriverTripLifecycleStatus.driverArriving => _goldColor(context),
        DriverTripLifecycleStatus.driverArrived =>
          HeritageHomePalette.of(context).aqua,
        DriverTripLifecycleStatus.inProgress =>
          HeritageHomePalette.of(context).aqua,
        _ => HeritageHomePalette.of(context).secondary,
      };

  String _tripTitle(AdminActiveTrip trip) {
    final pickup = trip.pickupLabel;
    final dest = trip.destinationLabel;
    final arrow = Directionality.of(context) == TextDirection.rtl ? '←' : '→';
    if (pickup != null && dest != null) return '$pickup $arrow $dest';
    if (pickup != null) return '${t('From', 'من')} $pickup';
    if (dest != null) return '${t('To', 'إلى')} $dest';
    return '${t('Trip', 'رحلة')} ${_shortRef(trip.id)}';
  }

  String _tripSubtitle(AdminActiveTrip trip) {
    final fare = _fareLabel(context, trip);
    final parts = [
      if (trip.riderName != null) trip.riderName!,
      if (trip.driverName != null) trip.driverName!,
      if (fare != null) fare,
    ];
    return parts.isEmpty ? _shortRef(trip.id) : parts.join(' · ');
  }

  String _driverTitle(AdminDriverPosition driver) =>
      driver.displayName ?? '${t('Driver', 'سائق')} ${_shortRef(driver.id)}';

  List<Widget> _operations(AdminOperationsSnapshot data) {
    final palette = HeritageHomePalette.of(context);
    final showDrivers = _filter != _Filter.trips;
    final showTrips = _filter != _Filter.drivers;
    final maps = ref.watch(mapPlatformSupportedProvider) &&
        ref.watch(mapConfigurationProvider).valueOrNull == true;
    final drivers = showDrivers ? data.drivers : const <AdminDriverPosition>[];
    final trips = showTrips ? data.trips : const <AdminActiveTrip>[];
    final pins = <AdminMapPin>[
      for (final driver in drivers)
        if (_gps(data, driver) == AdminGps.fresh && driver.point != null)
          AdminMapPin(
            'driver-${driver.id}',
            driver.point!,
            () => _select(true, driver.id),
            driver: true,
            title: _driverTitle(driver),
            snippet: _vehicleLabel(driver) ?? _driverStateLabel(driver.state),
          ),
      for (final trip in trips) ...[
        AdminMapPin(
          'pickup-${trip.id}',
          trip.pickup,
          () => _select(false, trip.id),
          pickup: true,
          title:
              '${t('Pickup', 'الانطلاق')}: ${trip.pickupLabel ?? _shortRef(trip.id)}',
          snippet: trip.riderName ?? driverTripStatus(context, trip.status),
        ),
        AdminMapPin(
          'destination-${trip.id}',
          trip.destination,
          () => _select(false, trip.id),
          title:
              '${t('Destination', 'الوجهة')}: ${trip.destinationLabel ?? _shortRef(trip.id)}',
          snippet: _fareLabel(context, trip) ??
              trip.driverName ??
              driverTripStatus(context, trip.status),
        ),
      ],
    ];

    return [
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final (filter, label) in [
            (_Filter.all, t('All', 'الكل')),
            (_Filter.drivers, t('Drivers', 'السائقون')),
            (_Filter.trips, t('Active rides', 'الرحلات النشطة')),
          ])
            ChoiceChip(
              label: Text(label),
              selected: _filter == filter,
              selectedColor: palette.soft,
              side: BorderSide(
                color: _filter == filter ? palette.iris : palette.line,
              ),
              labelStyle: TextStyle(
                fontWeight:
                    _filter == filter ? FontWeight.w700 : FontWeight.w500,
                color: _filter == filter ? palette.iris : palette.ink,
              ),
              onSelected: (_) {
                if (_filter == filter) return;
                setState(() {
                  _filter = filter;
                  _selected = null;
                });
              },
            ),
        ],
      ),
      const SizedBox(height: 10),
      Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: 292,
          child: maps && pins.isNotEmpty
              ? GoogleAdminOperationsMap(pins: pins)
              : ColoredBox(
                  color: palette.surface,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _IconBadge(
                            icon: Icons.map_outlined,
                            color: palette.iris,
                            size: 48,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            maps
                                ? t(
                                    'No authorized positions to display.',
                                    'لا توجد مواقع مصرح بعرضها.',
                                  )
                                : t(
                                    'Google Maps is unavailable. Use the verified lists below.',
                                    'خرائط Google غير متاحة. استخدم القوائم المؤكدة أدناه.',
                                  ),
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  color: palette.secondary,
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
      const SizedBox(height: 10),
      // Map legend strip
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.line),
        ),
        child: Wrap(
          spacing: 14,
          runSpacing: 6,
          alignment: WrapAlignment.start,
          children: [
            _LegendItem(
              icon: Icons.directions_car_rounded,
              color: palette.iris,
              label: t('Car = Driver', 'سيارة = سائق'),
            ),
            _LegendItem(
              icon: Icons.location_on_rounded,
              color: palette.coral,
              label: t('Coral pin = Pickup', 'دبوس مرجاني = انطلاق'),
            ),
            _LegendItem(
              icon: Icons.flag_rounded,
              color: palette.aqua,
              label: t('Teal pin = Destination', 'دبوس فيروزي = وجهة'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      // Color-coded fleet availability chips
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _CountDotChip(
            color: palette.aqua,
            label: t('Available', 'متاح'),
            count: _count(data, AdminCount.available),
          ),
          _CountDotChip(
            color: _goldColor(context),
            label: t('Reserved', 'محجوز'),
            count: _count(data, AdminCount.reserved),
          ),
          _CountDotChip(
            color: palette.iris,
            label: t('Assigned', 'في رحلة'),
            count: _count(data, AdminCount.assigned),
          ),
          _CountDotChip(
            color: palette.secondary,
            label: t('Offline', 'غير متصل'),
            count: _count(data, AdminCount.offline),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (_selected case (final driverSelected, final id)) ...[
        for (final trip in trips)
          if (!driverSelected && id == trip.id)
            KeyedSubtree(
              key: _detailsKey,
              child: _buildTripDetail(trip),
            ),
        for (final driver in drivers)
          if (driverSelected && id == driver.id)
            KeyedSubtree(
              key: _detailsKey,
              child: _buildDriverDetail(data, driver),
            ),
      ],
      if (showTrips) ...[
        const SizedBox(height: 6),
        _SectionHeader(
          title: t('Active trips', 'الرحلات النشطة'),
          trailing: _count(data, AdminCount.active),
        ),
        const SizedBox(height: 8),
        if (trips.isEmpty)
          _EmptyHint(
            text: t(
              'No active trips in this snapshot.',
              'لا توجد رحلات نشطة في هذه اللقطة.',
            ),
          ),
        if ((data.counts[AdminCount.active] ?? 0) > trips.length)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              t(
                'Showing the 50 most recently updated trips.',
                'تُعرض آخر ٥٠ رحلة بحسب التحديث.',
              ),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: palette.secondary),
            ),
          ),
        for (final trip in trips) _tripRow(trip),
      ],
      if (showDrivers) ...[
        const SizedBox(height: 10),
        _SectionHeader(
          title: t('Drivers', 'السائقون'),
          trailing: _count(data, AdminCount.approved),
        ),
        const SizedBox(height: 8),
        if (data.counts[AdminCount.available] == 0)
          _EmptyHint(
            text: t('No available drivers.', 'لا يوجد سائقون متاحون.'),
          ),
        if (drivers.isEmpty)
          _EmptyHint(
            text: t(
              'No eligible drivers in this snapshot.',
              'لا يوجد سائقون مؤهلون في هذه اللقطة.',
            ),
          ),
        if ((data.counts[AdminCount.approved] ?? 0) > drivers.length)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              t(
                'Showing up to 50 eligible drivers, with non-offline drivers first.',
                'تُعرض بيانات حتى ٥٠ سائقًا مؤهلًا، بدءًا بالسائقين غير المنقطعين.',
              ),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: palette.secondary),
            ),
          ),
        for (final driver in drivers) _driverRow(data, driver),
      ],
    ];
  }

  Widget _buildTripDetail(AdminActiveTrip trip) {
    final palette = HeritageHomePalette.of(context);
    final statusColor = _tripStatusColor(context, trip.status);
    final fare = _fareLabel(context, trip);
    return DriverFinanceCard(
      key: ValueKey('admin-detail-${trip.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StatusPill(
                label: driverTripStatus(context, trip.status),
                color: statusColor,
              ),
              const SizedBox(width: 8),
              SelectableText(
                _shortRef(trip.id),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: palette.secondary,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: t('Close', 'إغلاق'),
                onPressed: () => setState(() => _selected = null),
                icon: Icon(Icons.close_rounded,
                    size: 18, color: palette.secondary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _DetailRow(
            icon: Icons.radio_button_checked_rounded,
            color: palette.coral,
            label: t('Pickup', 'الانطلاق'),
            value: trip.pickupLabel ??
                '${trip.pickup.latitude.toStringAsFixed(4)}, ${trip.pickup.longitude.toStringAsFixed(4)}',
          ),
          const SizedBox(height: 8),
          _DetailRow(
            icon: Icons.flag_rounded,
            color: palette.aqua,
            label: t('Destination', 'الوجهة'),
            value: trip.destinationLabel ??
                '${trip.destination.latitude.toStringAsFixed(4)}, ${trip.destination.longitude.toStringAsFixed(4)}',
          ),
          if (trip.riderName != null ||
              trip.driverName != null ||
              fare != null) ...[
            const Divider(height: 20),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                if (trip.riderName != null)
                  _DetailMeta(
                    label: t('Rider', 'الراكب'),
                    value: trip.riderName!,
                  ),
                if (trip.driverName != null)
                  _DetailMeta(
                    label: t('Driver', 'السائق'),
                    value: trip.driverName!,
                  ),
                if (fare != null)
                  _DetailMeta(
                    label: t('Fare', 'الأجرة'),
                    value: fare,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDriverDetail(
      AdminOperationsSnapshot data, AdminDriverPosition driver) {
    final palette = HeritageHomePalette.of(context);
    final gps = _gps(data, driver);
    final vehicle = _vehicleLabel(driver);
    return DriverFinanceCard(
      key: ValueKey('admin-detail-${driver.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _DriverAvatar(name: driver.displayName),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _driverTitle(driver),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: palette.ink,
                          ),
                    ),
                    SelectableText(
                      _shortRef(driver.id),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: palette.secondary,
                          ),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: t('Close', 'إغلاق'),
                onPressed: () => setState(() => _selected = null),
                icon: Icon(Icons.close_rounded,
                    size: 18, color: palette.secondary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _StatusPill(
                label: _driverStateLabel(driver.state),
                color: _driverStateColor(context, driver.state),
              ),
              _StatusPill(
                label: _gpsStateLabel(gps),
                color: _gpsStateColor(context, gps),
              ),
            ],
          ),
          if (vehicle != null) ...[
            const SizedBox(height: 10),
            _DetailRow(
              icon: Icons.directions_car_outlined,
              color: palette.iris,
              label: t('Vehicle', 'المركبة'),
              value: vehicle,
            ),
          ],
        ],
      ),
    );
  }

  Widget _tripRow(AdminActiveTrip trip) {
    final palette = HeritageHomePalette.of(context);
    final selected = _selected == (false, trip.id);
    final statusColor = _tripStatusColor(context, trip.status);
    return DriverFinanceCard(
      key: ValueKey('admin-row-${trip.id}'),
      onTap: () => _select(false, trip.id),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _IconBadge(
            icon: Icons.route_rounded,
            color: selected ? palette.iris : palette.coral,
            size: 38,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _tripTitle(trip),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                ),
                const SizedBox(height: 3),
                Text(
                  _tripSubtitle(trip),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: palette.secondary,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _StatusPill(
            label: driverTripStatus(context, trip.status),
            color: statusColor,
          ),
        ],
      ),
    );
  }

  Widget _driverRow(AdminOperationsSnapshot data, AdminDriverPosition driver) {
    final palette = HeritageHomePalette.of(context);
    final gps = _gps(data, driver);
    final vehicle = _vehicleLabel(driver);
    return DriverFinanceCard(
      key: ValueKey('admin-row-${driver.id}'),
      onTap: () => _select(true, driver.id),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _DriverAvatar(name: driver.displayName),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _driverTitle(driver),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                ),
                if (vehicle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    vehicle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: palette.secondary,
                        ),
                  ),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _StatusPill(
                      label: _driverStateLabel(driver.state),
                      color: _driverStateColor(context, driver.state),
                      compact: true,
                    ),
                    _StatusPill(
                      label: _gpsStateLabel(gps),
                      color: _gpsStateColor(context, gps),
                      compact: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Icon(
            Directionality.of(context) == TextDirection.rtl
                ? Icons.chevron_left_rounded
                : Icons.chevron_right_rounded,
            size: 20,
            color: palette.secondary,
          ),
        ],
      ),
    );
  }

  void _select(bool driver, String id) {
    setState(() => _selected = (driver, id));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final details = _detailsKey.currentContext;
      if (mounted && details != null) {
        unawaited(Scrollable.ensureVisible(
          details,
          duration: const Duration(milliseconds: 200),
        ));
      }
    });
  }
}

class _AdminShell extends ConsumerStatefulWidget {
  const _AdminShell({
    required this.operations,
    required this.body,
    this.onRefresh,
  });
  final bool operations;
  final List<Widget> body;
  final Future<void> Function()? onRefresh;

  @override
  ConsumerState<_AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<_AdminShell> {
  bool _signingOut = false;

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    try {
      await ref.read(sessionControllerProvider.notifier).signOut();
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t(
          context,
          'Sign-out could not be confirmed.',
          'تعذر تأكيد تسجيل الخروج.',
        )),
      ));
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        Row(children: [
          const RideXHeritageWordmark(fontSize: 25),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: palette.soft,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: palette.iris.withValues(alpha: 0.3)),
            ),
            child: Text(
              _t(context, 'Admin', 'مشرف'),
              style: TextStyle(
                color: palette.iris,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: _t(context, 'Sign out', 'تسجيل الخروج'),
            icon: Icon(Icons.logout_rounded, color: palette.ink),
            onPressed: _signingOut ? null : _signOut,
          ),
        ]),
        const SizedBox(height: 8),
        ...widget.body,
      ],
    );
    return Scaffold(
      backgroundColor: palette.bg,
      bottomNavigationBar: AdminHeritageNav(index: widget.operations ? 1 : 0),
      body: SafeArea(
        child: widget.onRefresh == null
            ? list
            : RefreshIndicator(
                color: palette.iris,
                onRefresh: widget.onRefresh!,
                child: list,
              ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: palette.ink,
                    ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: palette.secondary,
                      ),
                ),
            ],
          ),
        ),
        if (trailing != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: palette.chipBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              trailing!,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: palette.chipInk,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
      ],
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({
    required this.icon,
    required this.color,
    this.size = 40,
  });
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: color, size: size * 0.52),
    );
  }
}

class _DriverAvatar extends StatelessWidget {
  const _DriverAvatar({this.name});
  final String? name;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final label = name;
    return CircleAvatar(
      radius: 20,
      backgroundColor: palette.soft,
      child: label == null
          ? Icon(Icons.directions_car_rounded, size: 19, color: palette.iris)
          : Text(
              _initials(label),
              style: TextStyle(
                color: palette.iris,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.color,
    this.compact = false,
  });
  final String label;
  final Color color;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: compact ? 11 : 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.icon,
    required this.color,
    required this.label,
  });
  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: palette.secondary,
                fontWeight: FontWeight.w600,
              ),
        ),
      ],
    );
  }
}

class _CountDotChip extends StatelessWidget {
  const _CountDotChip({
    required this.color,
    required this.label,
    required this.count,
  });
  final Color color;
  final String label;
  final String count;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            '$label $count',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: palette.ink,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class _QuickActionChip extends StatelessWidget {
  const _QuickActionChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 7),
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: palette.ink,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: color),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: palette.secondary,
                    ),
              ),
              Text(
                value,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: palette.ink,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DetailMeta extends StatelessWidget {
  const _DetailMeta({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: palette.secondary,
              ),
        ),
        Text(
          value,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: palette.ink,
                fontWeight: FontWeight.w700,
              ),
        ),
      ],
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.icon,
    required this.color,
    required this.text,
  });
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: palette.ink,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: palette.secondary,
            ),
      ),
    );
  }
}
