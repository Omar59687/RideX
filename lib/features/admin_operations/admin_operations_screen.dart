import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/providers/admin_operations_provider.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/google_admin_operations_map.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/driver_finance/driver_finance_widgets.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

import 'admin_operations_contract.dart';

String _t(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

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
        Text(_t(
            context,
            'Admin data unavailable. An active Admin session and configured backend are required.',
            'بيانات الإدارة غير متاحة. يلزم حساب مشرف نشط وخادم مهيأ.')),
      ]);
    }
    return _AdminSurface(
        key: ValueKey((session, reader, operations)),
        reader: reader,
        operations: operations);
  }
}

class _AdminSurface extends ConsumerStatefulWidget {
  const _AdminSurface(
      {super.key, required this.reader, required this.operations});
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
    final authorized = widget.reader.isCurrent && !_denied;
    final data =
        authorized && _visible && _clock.elapsed - _readStarted < _retention
            ? _snapshot
            : null;
    return _AdminShell(operations: widget.operations, body: [
      if (widget.operations) ...[
        Text(t('Live operations', 'العمليات المباشرة'),
            style: Theme.of(context).textTheme.headlineSmall),
        Text(t('Operational snapshots', 'لقطات الحالة التشغيلية')),
      ] else ...[
        Text(t('Admin dashboard', 'لوحة الإدارة'),
            style: Theme.of(context).textTheme.headlineSmall),
        Text(t('Here’s what’s happening on RideX.', 'إليك ما يحدث على RideX.')),
      ],
      const SizedBox(height: 12),
      if (!authorized)
        Text(t('Admin access could not be verified.',
            'تعذر التحقق من صلاحية المشرف.'))
      else ...[
        Row(children: [
          Expanded(
              child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _busy
                        ? t('Refreshing…', 'جارٍ التحديث…')
                        : _failed && data != null
                            ? t('Refresh failed. Showing the previous snapshot.',
                                'تعذر التحديث. تُعرض اللقطة السابقة.')
                            : data != null
                                ? t('Updated every 15 seconds while visible',
                                    'تحديث كل ١٥ ثانية أثناء العرض')
                                : _failed
                                    ? t('The backend snapshot could not be loaded.',
                                        'تعذر تحميل لقطة الخادم.')
                                    : _loading
                                        ? t('Loading…', 'جارٍ التحميل…')
                                        : t('No current snapshot available.',
                                            'لا تتوفر لقطة حديثة.'),
                  ))),
          IconButton(
            tooltip: t('Refresh', 'تحديث'),
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ]),
        if (_busy) const LinearProgressIndicator(),
        if (data != null)
          ...(widget.operations ? _operations(data) : _dashboard(data)),
      ],
    ]);
  }

  String _count(AdminOperationsSnapshot data, AdminCount key) {
    final value = data.counts[key];
    return value == null
        ? '—'
        : NumberFormat.decimalPattern(
                Localizations.localeOf(context).languageCode)
            .format(value);
  }

  Widget _metric(AdminOperationsSnapshot data, AdminCount key, String title,
          {VoidCallback? onTap}) =>
      DriverFinanceCard(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.bodySmall),
              Text(_count(data, key),
                  key: ValueKey('admin-count-${key.name}'),
                  style: Theme.of(context).textTheme.titleLarge),
            ],
          ));

  List<Widget> _dashboard(AdminOperationsSnapshot data) {
    final locale = Localizations.localeOf(context).languageCode;
    final max =
        data.week.fold<int>(1, (left, right) => left > right ? left : right);
    return [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: const Color(0xFF242233),
            borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('Completed rides this week', 'الرحلات المكتملة هذا الأسبوع'),
              style: const TextStyle(color: Colors.white70)),
          Text(
              data.week.isEmpty
                  ? '—'
                  : NumberFormat.decimalPattern(locale).format(
                      data.week.fold<int>(0, (total, count) => total + count)),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w800)),
          Text(t('Saturday onwards · Jordan time', 'من السبت · بتوقيت الأردن'),
              style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 8),
          Row(children: [
            for (var index = 0; index < data.week.length; index++)
              Expanded(
                  child: Semantics(
                label:
                    '${DateFormat.E(locale).format(data.weekStart.add(Duration(days: index)))}: ${data.week[index]}',
                child: Column(children: [
                  SizedBox(
                      height: 68,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                            height: 64.0 * data.week[index] / max,
                            width: 16,
                            decoration: BoxDecoration(
                                color: const Color(0xFF7C76FF),
                                borderRadius: BorderRadius.circular(5))),
                      )),
                  Text(
                      DateFormat.E(locale)
                          .format(data.weekStart.add(Duration(days: index))),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 11)),
                ]),
              )),
          ]),
        ]),
      ),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
            child: _metric(data, AdminCount.riders,
                t('Registered riders', 'الركاب المسجلون'),
                onTap: () => context.go('/admin/riders'))),
        const SizedBox(width: 8),
        Expanded(
            child: _metric(data, AdminCount.drivers,
                t('Registered drivers', 'السائقون المسجلون'),
                onTap: () => context.go('/admin/drivers'))),
      ]),
      Row(children: [
        Expanded(
            child: _metric(
                data, AdminCount.active, t('Active rides', 'الرحلات النشطة'),
                onTap: () => context.go('/admin/operations'))),
        const SizedBox(width: 8),
        Expanded(
            child: _metric(data, AdminCount.online,
                t('Drivers with fresh GPS', 'السائقون بموقع حديث'),
                onTap: () => context.go('/admin/operations'))),
      ]),
      Row(children: [
        Expanded(
            child: _metric(data, AdminCount.approved,
                t('Approved drivers', 'السائقون المعتمدون'),
                onTap: () => context.go('/admin/drivers'))),
        const SizedBox(width: 8),
        Expanded(
            child: _metric(data, AdminCount.completed,
                t('Completed rides · all time', 'الرحلات المكتملة · الإجمالي'),
                onTap: () => context.go('/admin/trips'))),
      ]),
      Text(t('Needs attention', 'يحتاج إلى انتباه'),
          style: Theme.of(context).textTheme.titleMedium),
      _metric(data, AdminCount.pending,
          t('Pending driver applications', 'طلبات السائقين المعلقة'),
          onTap: () => context.go('/admin/applications')),
      _metric(data, AdminCount.support,
          t('Support requests awaiting response', 'طلبات الدعم بانتظار الرد'),
          onTap: () => context.go('/admin/support')),
      Text(t('Quick access', 'وصول سريع'),
          style: Theme.of(context).textTheme.titleMedium),
      TextButton(
          onPressed: () => context.push('/admin/payments'),
          child: Text(t('Cash payment summaries', 'ملخصات المدفوعات النقدية'))),
    ];
  }

  List<Widget> _operations(AdminOperationsSnapshot data) {
    final showDrivers = _filter != _Filter.trips;
    final showTrips = _filter != _Filter.drivers;
    final maps = ref.watch(mapPlatformSupportedProvider) &&
        ref.watch(mapConfigurationProvider).valueOrNull == true;
    final drivers = showDrivers ? data.drivers : const <AdminDriverPosition>[];
    final trips = showTrips ? data.trips : const <AdminActiveTrip>[];
    final pins = <AdminMapPin>[
      for (final driver in drivers)
        if (_gps(data, driver) == AdminGps.fresh && driver.point != null)
          AdminMapPin('driver-${driver.id}', driver.point!,
              () => _select(true, driver.id),
              driver: true),
      for (final trip in trips) ...[
        AdminMapPin(
            'pickup-${trip.id}', trip.pickup, () => _select(false, trip.id),
            pickup: true),
        AdminMapPin('destination-${trip.id}', trip.destination,
            () => _select(false, trip.id)),
      ],
    ];
    String driverState(DriverAvailabilityState state) => switch (state) {
          DriverAvailabilityState.available => t('Available', 'متاح'),
          DriverAvailabilityState.reserved => t('Reserved', 'محجوز'),
          DriverAvailabilityState.onTrip => t('Assigned', 'في رحلة'),
          DriverAvailabilityState.offline => t('Offline', 'غير متصل'),
        };
    String gpsState(AdminGps gps) => switch (gps) {
          AdminGps.fresh => t('Fresh GPS', 'موقع حديث'),
          AdminGps.stale => t('Stale GPS', 'موقع قديم'),
          AdminGps.missing => t('No GPS record', 'لا يوجد سجل موقع'),
          AdminGps.unavailable => t('GPS unavailable', 'الموقع غير متاح'),
        };
    return [
      Wrap(spacing: 8, children: [
        for (final (filter, label) in [
          (_Filter.all, t('All', 'الكل')),
          (_Filter.drivers, t('Drivers', 'السائقون')),
          (_Filter.trips, t('Active rides', 'الرحلات النشطة')),
        ])
          ChoiceChip(
              label: Text(label),
              selected: _filter == filter,
              onSelected: (_) {
                if (_filter == filter) return;
                setState(() {
                  _filter = filter;
                  _selected = null;
                });
              }),
      ]),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: 292,
          child: maps && pins.isNotEmpty
              ? GoogleAdminOperationsMap(pins: pins)
              : ColoredBox(
                  color: HeritageHomePalette.of(context).surface,
                  child: Center(
                      child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.map_outlined, size: 36),
                      const SizedBox(height: 8),
                      Text(
                          maps
                              ? t('No authorized positions to display.',
                                  'لا توجد مواقع مصرح بعرضها.')
                              : t('Google Maps is unavailable. Use the verified lists below.',
                                  'خرائط Google غير متاحة. استخدم القوائم المؤكدة أدناه.'),
                          textAlign: TextAlign.center),
                    ]),
                  )),
                ),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 12, runSpacing: 8, children: [
        Text('${t('Available', 'متاح')} ${_count(data, AdminCount.available)}'),
        Text('${t('Reserved', 'محجوز')} ${_count(data, AdminCount.reserved)}'),
        Text(
            '${t('Assigned', 'في رحلة')} ${_count(data, AdminCount.assigned)}'),
        Text('${t('Offline', 'غير متصل')} ${_count(data, AdminCount.offline)}'),
      ]),
      if (_selected case (final driverSelected, final id)) ...[
        for (final trip in trips)
          if (!driverSelected && id == trip.id)
            KeyedSubtree(
                key: _detailsKey,
                child: DriverFinanceCard(
                    key: ValueKey('admin-detail-$id'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(id),
                        Text(driverTripStatus(context, trip.status)),
                        Text(
                            '${t('Pickup', 'الانطلاق')} · ${trip.pickup.latitude}, ${trip.pickup.longitude}'),
                        Text(
                            '${t('Destination', 'الوجهة')} · ${trip.destination.latitude}, ${trip.destination.longitude}'),
                      ],
                    ))),
        for (final driver in drivers)
          if (driverSelected && id == driver.id)
            KeyedSubtree(
                key: _detailsKey,
                child: DriverFinanceCard(
                    key: ValueKey('admin-detail-$id'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(id),
                        Text(driverState(driver.state)),
                        Text(gpsState(_gps(data, driver))),
                      ],
                    ))),
      ],
      if (showTrips) ...[
        Text(t('Active trips', 'الرحلات النشطة'),
            style: Theme.of(context).textTheme.titleMedium),
        if (trips.isEmpty)
          Text(t('No active trips in this snapshot.',
              'لا توجد رحلات نشطة في هذه اللقطة.')),
        if ((data.counts[AdminCount.active] ?? 0) > trips.length)
          Text(t('Showing the 50 most recently updated trips.',
              'تُعرض آخر ٥٠ رحلة بحسب التحديث.')),
        for (final trip in trips)
          _row(trip.id, driverTripStatus(context, trip.status),
              Icons.route_outlined, false),
      ],
      if (showDrivers) ...[
        Text(t('Drivers', 'السائقون'),
            style: Theme.of(context).textTheme.titleMedium),
        if (data.counts[AdminCount.available] == 0)
          Text(t('No available drivers.', 'لا يوجد سائقون متاحون.')),
        if (drivers.isEmpty)
          Text(t('No eligible drivers in this snapshot.',
              'لا يوجد سائقون مؤهلون في هذه اللقطة.')),
        if ((data.counts[AdminCount.approved] ?? 0) > drivers.length)
          Text(t(
              'Showing up to 50 eligible drivers, with non-offline drivers first.',
              'تُعرض بيانات حتى ٥٠ سائقًا مؤهلًا، بدءًا بالسائقين غير المنقطعين.')),
        for (final driver in drivers)
          _row(
              driver.id,
              '${driverState(driver.state)} · ${gpsState(_gps(data, driver))}',
              Icons.directions_car_outlined,
              true),
      ],
    ];
  }

  Widget _row(String id, String detail, IconData icon, bool driver) =>
      DriverFinanceCard(
        key: ValueKey('admin-row-$id'),
        onTap: () => _select(driver, id),
        child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(icon),
            title: Text(id),
            subtitle: Text(detail),
            trailing: const Icon(Icons.navigate_next)),
      );

  void _select(bool driver, String id) {
    setState(() => _selected = (driver, id));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final details = _detailsKey.currentContext;
      if (mounted && details != null) {
        unawaited(Scrollable.ensureVisible(details,
            duration: const Duration(milliseconds: 200)));
      }
    });
  }

  final _detailsKey = GlobalKey();
}

class _AdminShell extends ConsumerStatefulWidget {
  const _AdminShell({required this.operations, required this.body});
  final bool operations;
  final List<Widget> body;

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
    return Scaffold(
      backgroundColor: palette.bg,
      bottomNavigationBar: AdminHeritageNav(index: widget.operations ? 1 : 0),
      body: SafeArea(
          child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        children: [
          Row(children: [
            const RideXHeritageWordmark(fontSize: 25),
            const SizedBox(width: 8),
            Chip(label: Text(_t(context, 'Admin', 'مشرف'))),
            const Spacer(),
            IconButton(
              tooltip: _t(context, 'Sign out', 'تسجيل الخروج'),
              icon: const Icon(Icons.logout),
              onPressed: _signingOut ? null : _signOut,
            ),
          ]),
          ...widget.body,
        ],
      )),
    );
  }
}
