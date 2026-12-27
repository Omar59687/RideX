import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_finance/driver_finance_providers.dart';
import 'package:ridex/features/driver_finance/driver_finance_widgets.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/history/history_page_size.dart';
import 'package:ridex/features/history/presentation/providers/driver_trip_history_provider.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_history_icons.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_trip_details_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

enum _HistoryFilter { all, completed, cancelled }

bool _isDriverArabic(BuildContext context) =>
    Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

bool _isDriverCancelled(DriverTripLifecycleStatus status) => switch (status) {
      DriverTripLifecycleStatus.cancelledByRider ||
      DriverTripLifecycleStatus.cancelledByDriver ||
      DriverTripLifecycleStatus.cancelledByAdmin ||
      DriverTripLifecycleStatus.failed =>
        true,
      _ => false,
    };

const List<String> _driverArabicMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

const List<String> _driverEnglishMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _driverFormatDayMonth(DateTime value, {required bool isArabic}) {
  final local = _jordan(value);
  final monthName = isArabic
      ? _driverArabicMonths[local.month - 1]
      : _driverEnglishMonths[local.month - 1];
  return '${local.day} $monthName';
}

String _driverFormatTime12h(DateTime value, {required bool isArabic}) {
  final local = _jordan(value);
  final hour24 = local.hour;
  final hour12 = hour24 == 0 ? 12 : (hour24 > 12 ? hour24 - 12 : hour24);
  final minute = local.minute.toString().padLeft(2, '0');
  final period =
      hour24 >= 12 ? (isArabic ? 'م' : 'PM') : (isArabic ? 'ص' : 'AM');
  return '$hour12:$minute $period';
}

String _driverRelativeDayLabel(DateTime value, {required bool isArabic}) {
  final date = _jordan(value);
  final now = _jordan(DateTime.now().toUtc());
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  if (day == today) return isArabic ? 'اليوم' : 'Today';
  if (day == today.subtract(const Duration(days: 1))) {
    return isArabic ? 'أمس' : 'Yesterday';
  }
  return _driverFormatDayMonth(value, isArabic: isArabic);
}

String _driverFormatDateTime(DateTime value, {required bool isArabic}) =>
    '${_driverFormatDayMonth(value, isArabic: isArabic)} · '
    '${_driverFormatTime12h(value, isArabic: isArabic)}';

TextStyle _driverTextStyle(
  BuildContext context, {
  required double fontSize,
  FontWeight fontWeight = FontWeight.w400,
  Color? color,
  double? height,
  double? letterSpacing,
  bool tabular = false,
}) {
  final isArabic = _isDriverArabic(context);
  return TextStyle(
    fontFamily: isArabic ? AppTextStyles.arabicFontFamily : null,
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    height: height,
    letterSpacing: isArabic ? 0 : letterSpacing,
    fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
  );
}

class DriverCanonicalHistoryScreen extends ConsumerStatefulWidget {
  const DriverCanonicalHistoryScreen({super.key});

  @override
  ConsumerState<DriverCanonicalHistoryScreen> createState() =>
      _DriverCanonicalHistoryScreenState();
}

class _DriverCanonicalHistoryScreenState
    extends ConsumerState<DriverCanonicalHistoryScreen> {
  final _trips = <DriverTripHistoryTrip>[];
  DriverTripHistoryCursor? _cursor;
  SessionState? _owner;
  int _generation = 0;
  bool _loading = false;
  bool _loaded = false;
  bool _failed = false;
  _HistoryFilter _filter = _HistoryFilter.all;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(reset: true);
    });
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  Future<void> _load({required bool reset}) async {
    if (_loading && !reset) return;
    final owner = ref.read(sessionControllerProvider);
    final repository = ref.read(driverTripHistoryRepositoryProvider);
    if (owner.role != RideRole.driver ||
        owner.user?.isBlocked != false ||
        repository == null) {
      setState(() {
        _trips.clear();
        _cursor = null;
        _owner = null;
        _loading = false;
        _loaded = true;
        _failed = true;
      });
      return;
    }
    final generation = ++_generation;
    final cursor = reset ? null : _cursor;
    setState(() {
      if (reset) {
        _trips.clear();
        _cursor = null;
        _loaded = false;
      }
      _owner = owner;
      _loading = true;
      _failed = false;
    });
    try {
      final page = await repository.readPage(
        limit: canonicalHistoryPageSize,
        cursor: cursor,
      );
      if (!mounted ||
          generation != _generation ||
          (!identical(ref.read(sessionControllerProvider), owner) ||
              !identical(
                  ref.read(driverTripHistoryRepositoryProvider), repository))) {
        return;
      }
      final seen = _trips.map((trip) => trip.tripId).toSet();
      final verified = <DriverTripHistoryTrip>[];
      DriverTripHistoryTrip? previous = _trips.isEmpty ? null : _trips.last;
      for (final trip in page.trips) {
        final ordered = previous == null ||
            trip.createdAt.isBefore(previous.createdAt) ||
            (trip.createdAt.isAtSameMomentAs(previous.createdAt) &&
                trip.tripId.compareTo(previous.tripId) < 0);
        if (trip.driverId != owner.user!.id || !ordered) {
          throw const DriverTripHistoryException(
            DriverTripHistoryFailure.invalidResponse,
          );
        }
        if (!seen.add(trip.tripId)) {
          throw const DriverTripHistoryException(
            DriverTripHistoryFailure.invalidResponse,
          );
        }
        verified.add(trip);
        previous = trip;
      }
      setState(() {
        _trips.addAll(verified);
        _cursor = page.nextCursor;
        _loaded = true;
        _loading = false;
      });
    } on Object {
      if (!mounted ||
          generation != _generation ||
          (!identical(ref.read(sessionControllerProvider), owner) ||
              !identical(
                  ref.read(driverTripHistoryRepositoryProvider), repository))) {
        return;
      }
      setState(() {
        _failed = true;
        _loaded = true;
        _loading = false;
      });
    }
  }

  void _clearForNewOwner() {
    _generation++;
    setState(() {
      _trips.clear();
      _cursor = null;
      _owner = null;
      _loading = false;
      _loaded = false;
      _failed = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(reset: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final owner = ref.watch(sessionControllerProvider);
    final repository = ref.watch(driverTripHistoryRepositoryProvider);
    ref.listen(sessionControllerProvider, (previous, next) {
      if (!identical(previous, next)) _clearForNewOwner();
    });
    ref.listen(driverTripHistoryRepositoryProvider, (previous, next) {
      if (!identical(previous, next)) _clearForNewOwner();
    });

    final palette = HeritageHomePalette.of(context);
    final isArabic = _isDriverArabic(context);

    if (owner.role != RideRole.driver || owner.user?.isBlocked != false) {
      return Scaffold(
        backgroundColor: palette.bg,
        body: Center(
          child: Text(
            driverText(
              context,
              'Sign in as the owning Driver to continue.',
              'سجّل الدخول بالحساب السائق لعرض الرحلات.',
            ),
            style: _driverTextStyle(context, fontSize: 15, color: palette.ink),
          ),
        ),
      );
    }
    if (repository == null) {
      return Scaffold(
        backgroundColor: palette.bg,
        bottomNavigationBar: const DriverFinanceNavigation(index: 2),
        body: Center(
          child: Text(
            driverText(
              context,
              'Trip history could not be verified.',
              'تعذر التحقق من سجل الرحلات.',
            ),
            style: _driverTextStyle(context, fontSize: 15, color: palette.ink),
          ),
        ),
      );
    }
    if (_owner != null && !identical(_owner, owner)) {
      return Scaffold(
        backgroundColor: palette.bg,
        body: Center(
          child: Text(
            driverText(
              context,
              'Refreshing Driver history.',
              'جارٍ تحديث سجل السائق.',
            ),
            style: _driverTextStyle(context, fontSize: 15, color: palette.ink),
          ),
        ),
      );
    }

    final filtered = _trips
        .where((trip) => switch (_filter) {
              _HistoryFilter.all => true,
              _HistoryFilter.completed =>
                trip.status == DriverTripLifecycleStatus.completed,
              _HistoryFilter.cancelled => _isDriverCancelled(trip.status),
            })
        .toList(growable: false);

    String filterLabel(_HistoryFilter filter) => switch (filter) {
          _HistoryFilter.all => driverText(context, 'All', 'الكل'),
          _HistoryFilter.completed =>
            driverText(context, 'Completed', 'مكتملة'),
          _HistoryFilter.cancelled => driverText(context, 'Cancelled', 'ملغاة'),
        };

    return Scaffold(
      backgroundColor: palette.bg,
      bottomNavigationBar: const DriverFinanceNavigation(index: 2),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Heritage root Activity header (no back arrow on root tab)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          driverText(context, 'Activity', 'النشاط'),
                          style: _driverTextStyle(
                            context,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.84,
                            height: 1.15,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          driverText(
                            context,
                            'Your driving history.',
                            'سجل رحلاتك كسائق.',
                          ),
                          style: _driverTextStyle(
                            context,
                            fontSize: 15,
                            color: palette.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Heritage segmented pill filter tabs
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              child: Row(
                children: [
                  for (var index = 0;
                      index < _HistoryFilter.values.length;
                      index++) ...[
                    if (index > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _DriverHistoryFilterPill(
                        key: ValueKey(
                          'driver-history-filter-${_HistoryFilter.values[index].name}',
                        ),
                        label: filterLabel(_HistoryFilter.values[index]),
                        selected: _filter == _HistoryFilter.values[index],
                        palette: palette,
                        onTap: () => setState(
                          () => _filter = _HistoryFilter.values[index],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Content with pull-to-refresh
            Expanded(
              child: !_loaded
                  ? const Center(child: CircularProgressIndicator())
                  : _failed && _trips.isEmpty
                      ? RefreshIndicator(
                          color: palette.iris,
                          backgroundColor: palette.surface,
                          onRefresh: () => _load(reset: true),
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 48,
                            ),
                            children: [
                              Text(
                                driverText(
                                  context,
                                  'Driver trips could not be verified.',
                                  'تعذر التحقق من رحلات السائق.',
                                ),
                                textAlign: TextAlign.center,
                                style: _driverTextStyle(
                                  context,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: palette.ink,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Center(
                                child: TextButton(
                                  onPressed: _loading
                                      ? null
                                      : () => _load(reset: true),
                                  child: Text(
                                    driverText(
                                      context,
                                      'Retry',
                                      'إعادة المحاولة',
                                    ),
                                    style: _driverTextStyle(
                                      context,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: palette.iris,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : _buildHistoryList(
                          context,
                          trips: filtered,
                          palette: palette,
                          isArabic: isArabic,
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryList(
    BuildContext context, {
    required List<DriverTripHistoryTrip> trips,
    required HeritageHomePalette palette,
    required bool isArabic,
  }) {
    final children = <Widget>[];
    if (trips.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.line),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _cursor == null
                      ? driverText(context, 'No trips found.', 'لا توجد رحلات.')
                      : driverText(
                          context,
                          'No matching trips on loaded pages.',
                          'لا توجد رحلات مطابقة في الصفحات المحملة.',
                        ),
                  textAlign: TextAlign.center,
                  style: _driverTextStyle(
                    context,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
                if (_filter != _HistoryFilter.all && _cursor == null) ...[
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: () =>
                        setState(() => _filter = _HistoryFilter.all),
                    child: Text(
                      driverText(context, 'Show all trips', 'عرض كل الرحلات'),
                      style: _driverTextStyle(
                        context,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: palette.iris,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    } else {
      String? previousGroup;
      for (final trip in trips) {
        final group =
            _driverRelativeDayLabel(trip.createdAt, isArabic: isArabic);
        if (group != previousGroup) {
          if (previousGroup != null) {
            children.add(const SizedBox(height: 18));
          }
          children.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                group,
                style: _driverTextStyle(
                  context,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
            ),
          );
          previousGroup = group;
        }
        children.add(
          _DriverHistoryCard(
            key: ValueKey('driver-history-${trip.tripId}'),
            trip: trip,
          ),
        );
      }
    }

    if (_cursor != null || _failed) {
      children.add(const SizedBox(height: 14));
      children.add(
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: _loading ? null : () => _load(reset: _trips.isEmpty),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 46),
              backgroundColor: palette.surface,
              foregroundColor: palette.iris,
              side: BorderSide(color: palette.line),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Text(
              _loading
                  ? driverText(context, 'Loading…', 'جاري التحميل…')
                  : _failed
                      ? driverText(context, 'Retry', 'إعادة المحاولة')
                      : driverText(context, 'Load more', 'تحميل المزيد'),
              style: _driverTextStyle(
                context,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: palette.iris,
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: palette.iris,
      backgroundColor: palette.surface,
      onRefresh: () => _load(reset: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: children,
      ),
    );
  }
}

class _DriverHistoryFilterPill extends StatelessWidget {
  const _DriverHistoryFilterPill({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? const Color(0xFF625BF6) : palette.chipBg,
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(15),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: _driverTextStyle(
                context,
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? Colors.white : palette.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DriverCanonicalTripDetailsScreen extends ConsumerStatefulWidget {
  const DriverCanonicalTripDetailsScreen({required this.tripId, super.key});
  final String tripId;

  @override
  ConsumerState<DriverCanonicalTripDetailsScreen> createState() =>
      _DriverCanonicalTripDetailsScreenState();
}

class _DriverCanonicalTripDetailsScreenState
    extends ConsumerState<DriverCanonicalTripDetailsScreen> {
  DriverTripHistoryTrip? _trip;
  SessionState? _owner;
  int _generation = 0;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant DriverCanonicalTripDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId) _clearForNewOwner();
  }

  Future<void> _load() async {
    final id = widget.tripId;
    final owner = ref.read(sessionControllerProvider);
    final repository = ref.read(driverTripHistoryRepositoryProvider);
    final generation = ++_generation;
    setState(() {
      _owner = owner;
      _trip = null;
      _loading = true;
      _failed = false;
    });
    try {
      final trip =
          repository == null ? null : await repository.readExactTrip(id);
      if (!mounted ||
          generation != _generation ||
          (!identical(ref.read(sessionControllerProvider), owner) ||
              !identical(
                  ref.read(driverTripHistoryRepositoryProvider), repository))) {
        return;
      }
      setState(() {
        _trip = trip?.tripId == id && trip?.driverId == owner.user?.id
            ? trip
            : null;
        _loading = false;
        _failed = _trip == null;
      });
    } on Object {
      if (!mounted ||
          generation != _generation ||
          (!identical(ref.read(sessionControllerProvider), owner) ||
              !identical(
                  ref.read(driverTripHistoryRepositoryProvider), repository))) {
        return;
      }
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _clearForNewOwner() {
    _generation++;
    setState(() {
      _trip = null;
      _owner = null;
      _loading = true;
      _failed = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final owner = ref.watch(sessionControllerProvider);
    ref.watch(driverTripHistoryRepositoryProvider);
    ref.listen(sessionControllerProvider, (previous, next) {
      if (!identical(previous, next)) _clearForNewOwner();
    });
    ref.listen(driverTripHistoryRepositoryProvider, (previous, next) {
      if (!identical(previous, next)) _clearForNewOwner();
    });

    final palette = HeritageHomePalette.of(context);

    if (owner.role != RideRole.driver || owner.user?.isBlocked != false) {
      return Scaffold(
        backgroundColor: palette.bg,
        body: SafeArea(
          child: Column(
            children: [
              const _DriverTripDetailsHeader(),
              Expanded(
                child: Center(
                  child: Text(
                    driverText(
                      context,
                      'Trip access could not be verified.',
                      'تعذر التحقق من صلاحية عرض الرحلة.',
                    ),
                    style: _driverTextStyle(
                      context,
                      fontSize: 15,
                      color: palette.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_owner != null && !identical(_owner, owner)) {
      return Scaffold(
        backgroundColor: palette.bg,
        body: SafeArea(
          child: Column(
            children: [
              const _DriverTripDetailsHeader(),
              Expanded(
                child: Center(
                  child: Text(
                    driverText(
                      context,
                      'Refreshing Trip details.',
                      'جارٍ تحديث تفاصيل الرحلة.',
                    ),
                    style: _driverTextStyle(
                      context,
                      fontSize: 15,
                      color: palette.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: _loading
            ? const Column(
                children: [
                  _DriverTripDetailsHeader(),
                  Expanded(child: Center(child: CircularProgressIndicator())),
                ],
              )
            : _failed || _trip == null
                ? Column(
                    children: [
                      const _DriverTripDetailsHeader(),
                      Expanded(
                        child: _RetryMessage(
                          message: driverText(
                            context,
                            'Trip details could not be verified for this account.',
                            'تعذر التحقق من تفاصيل الرحلة لهذا الحساب.',
                          ),
                          onRetry: _loading ? null : _load,
                        ),
                      ),
                    ],
                  )
                : _DriverTripDetailContent(trip: _trip!),
      ),
    );
  }
}

class _DriverTripDetailsHeader extends StatelessWidget {
  const _DriverTripDetailsHeader();

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Row(
        children: [
          Transform.translate(
            offset: Offset(isRtl ? 8 : -8, 0),
            child: IconButton(
              tooltip: driverText(context, 'Trip history', 'سجل الرحلات'),
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/history');
                }
              },
              icon: HeritageHistoryIcon.backArrow(
                size: 22,
                color: palette.ink,
              ),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              driverText(context, 'Trip details', 'تفاصيل الرحلة'),
              style: _driverTextStyle(
                context,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.55,
                color: palette.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverTripDetailContent extends ConsumerWidget {
  const _DriverTripDetailContent({required this.trip});
  final DriverTripHistoryTrip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = _isDriverArabic(context);
    final isCancelled = _isDriverCancelled(trip.status);
    final statusColor = isCancelled ? palette.coral : palette.aqua;
    final receipt = trip.status == DriverTripLifecycleStatus.completed
        ? ref.watch(driverCashReceiptProvider(trip.tripId))
        : null;
    final evidence = receipt?.isLoading == false ? receipt?.valueOrNull : null;

    final pickupPoint = LocationPoint(
      latitude: trip.pickup.latitude,
      longitude: trip.pickup.longitude,
    );
    final destinationPoint = LocationPoint(
      latitude: trip.destination.latitude,
      longitude: trip.destination.longitude,
    );
    final stopPoints = [
      for (final stop in trip.stops)
        LocationPoint(
          latitude: stop.location.latitude,
          longitude: stop.location.longitude,
        ),
    ];
    final stopLabels = [
      for (final stop in trip.stops) stop.location.displayValue,
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _DriverTripDetailsHeader(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Meta row: date/time + Aqua/Coral status badge
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        _driverFormatDateTime(
                          trip.createdAt,
                          isArabic: isArabic,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _driverTextStyle(
                          context,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: palette.secondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        driverTripStatus(context, trip.status),
                        style: _driverTextStyle(
                          context,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Real Google Map route preview
                HeritageTripDetailsMap(
                  tripId: trip.tripId,
                  pickupPoint: pickupPoint,
                  destinationPoint: destinationPoint,
                  stopPoints: stopPoints,
                  pickupLabel: trip.pickup.displayValue,
                  destinationLabel: trip.destination.displayValue,
                  stopLabels: stopLabels,
                  stopsCount: trip.stops.length,
                  height: 162,
                  semanticLabel: driverText(
                    context,
                    'Trip route overview map',
                    'خريطة مسار الرحلة',
                  ),
                ),
                const SizedBox(height: 10),
                _DriverOpenInGoogleMapsPill(
                  pickupPoint: pickupPoint,
                  destinationPoint: destinationPoint,
                  stopPoints: stopPoints,
                  palette: palette,
                ),
                const SizedBox(height: 18),

                // Your journey card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: palette.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        driverText(context, 'Your journey', 'مسار رحلتك'),
                        style: _driverTextStyle(
                          context,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.36,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(height: 14),
                      _DriverJourneyRow(
                        dot: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: palette.coral,
                            shape: BoxShape.circle,
                          ),
                        ),
                        showConnector: true,
                        title: trip.pickup.displayValue,
                        subtitle: driverText(context, 'Pickup', 'الانطلاق'),
                        time: _driverFormatTime12h(
                          trip.createdAt,
                          isArabic: isArabic,
                        ),
                        palette: palette,
                      ),
                      for (final stop in trip.stops)
                        _DriverJourneyRow(
                          dot: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: palette.surface,
                              shape: BoxShape.circle,
                              border: Border.all(color: palette.iris, width: 2),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '${stop.sequence}',
                              style: _driverTextStyle(
                                context,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                height: 1,
                                color: palette.iris,
                              ),
                            ),
                          ),
                          showConnector: true,
                          title: stop.location.displayValue,
                          subtitle:
                              '${driverText(context, 'Stop', 'محطة')} ${stop.sequence}',
                          time: '',
                          palette: palette,
                        ),
                      _DriverJourneyRow(
                        dot: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: palette.aqua,
                            shape: BoxShape.circle,
                          ),
                        ),
                        showConnector: false,
                        title: trip.destination.displayValue,
                        subtitle: driverText(context, 'Destination', 'الوجهة'),
                        time: '',
                        palette: palette,
                      ),
                    ],
                  ),
                ),

                if (receipt != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: palette.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (receipt.isLoading)
                          const LinearProgressIndicator()
                        else if (evidence != null) ...[
                          Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: palette.aqua.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  Icons.check_rounded,
                                  size: 20,
                                  color: palette.aqua,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      driverText(
                                        context,
                                        'Cash fare',
                                        'الأجرة النقدية',
                                      ),
                                      style: _driverTextStyle(
                                        context,
                                        fontSize: 13,
                                        color: palette.secondary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      driverText(
                                        context,
                                        'Verified receipt',
                                        'الإيصال المؤكد',
                                      ),
                                      style: _driverTextStyle(
                                        context,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: palette.ink,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                driverCashLabel(context, evidence.amountFils),
                                style: _driverTextStyle(
                                  context,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: palette.ink,
                                  tabular: true,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: palette.line),
                          const SizedBox(height: 10),
                          SelectableText(
                            evidence.number,
                            style: _driverTextStyle(
                              context,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: palette.secondary,
                              tabular: true,
                            ),
                          ),
                        ] else ...[
                          Text(
                            driverText(
                              context,
                              'Cash receipt unavailable or unverified',
                              'الإيصال النقدي غير متاح أو غير مؤكد',
                            ),
                            style: _driverTextStyle(
                              context,
                              fontSize: 14,
                              color: palette.secondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton(
                              onPressed: receipt.isLoading
                                  ? null
                                  : () => ref.invalidate(
                                        driverCashReceiptProvider(trip.tripId),
                                      ),
                              child: Text(
                                driverText(
                                  context,
                                  'Check receipt',
                                  'تحقق من الإيصال',
                                ),
                                style: _driverTextStyle(
                                  context,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: palette.iris,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverOpenInGoogleMapsPill extends StatelessWidget {
  const _DriverOpenInGoogleMapsPill({
    required this.pickupPoint,
    required this.destinationPoint,
    required this.stopPoints,
    required this.palette,
  });

  final LocationPoint pickupPoint;
  final LocationPoint destinationPoint;
  final List<LocationPoint> stopPoints;
  final HeritageHomePalette palette;

  Uri _buildDirectionsUri() {
    final queryParameters = <String, String>{
      'api': '1',
      'origin': '${pickupPoint.latitude},${pickupPoint.longitude}',
      'destination':
          '${destinationPoint.latitude},${destinationPoint.longitude}',
      'travelmode': 'driving',
      if (stopPoints.isNotEmpty)
        'waypoints': stopPoints
            .map((point) => '${point.latitude},${point.longitude}')
            .join('|'),
    };
    return Uri.https('www.google.com', '/maps/dir/', queryParameters);
  }

  Future<void> _launchGoogleMaps(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final fallbackMessage = driverText(
      context,
      'Could not open Google Maps on this device.',
      'تعذّر فتح خرائط جوجل على هذا الجهاز.',
    );
    try {
      final launched = await launchUrl(
        _buildDirectionsUri(),
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        messenger?.showSnackBar(SnackBar(content: Text(fallbackMessage)));
      }
    } on Object {
      messenger?.showSnackBar(SnackBar(content: Text(fallbackMessage)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Material(
        color: palette.surface,
        shape: StadiumBorder(side: BorderSide(color: palette.line)),
        child: InkWell(
          key: const ValueKey('trip-details-open-google-maps'),
          onTap: () => _launchGoogleMaps(context),
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.map_outlined,
                  size: 16,
                  color: palette.iris,
                ),
                const SizedBox(width: 6),
                Text(
                  driverText(
                    context,
                    'Open in Google Maps',
                    'فتح في خرائط جوجل',
                  ),
                  style: _driverTextStyle(
                    context,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.open_in_new_rounded,
                  size: 14,
                  color: palette.secondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DriverJourneyRow extends StatelessWidget {
  const _DriverJourneyRow({
    required this.dot,
    required this.showConnector,
    required this.title,
    required this.subtitle,
    required this.time,
    required this.palette,
  });

  final Widget dot;
  final bool showConnector;
  final String title;
  final String subtitle;
  final String time;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                const SizedBox(height: 4),
                dot,
                if (showConnector)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.only(top: 4),
                      color: palette.line,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: showConnector ? 16 : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    title,
                    style: _driverTextStyle(
                      context,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _driverTextStyle(
                      context,
                      fontSize: 13,
                      color: palette.secondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (time.isNotEmpty) ...[
            const SizedBox(width: 10),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                time,
                style: _driverTextStyle(
                  context,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: palette.secondary,
                  tabular: true,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RetryMessage extends StatelessWidget {
  const _RetryMessage({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: _driverTextStyle(
                context,
                fontSize: 15,
                color: palette.ink,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 10),
              TextButton(
                onPressed: onRetry,
                child: Text(
                  driverText(context, 'Retry', 'إعادة المحاولة'),
                  style: _driverTextStyle(
                    context,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: palette.iris,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DriverHistoryCard extends ConsumerWidget {
  const _DriverHistoryCard({required this.trip, super.key});
  final DriverTripHistoryTrip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isArabic = _isDriverArabic(context);
    final isCancelled = _isDriverCancelled(trip.status);
    final receipt = trip.status == DriverTripLifecycleStatus.completed
        ? ref.watch(driverCashReceiptProvider(trip.tripId))
        : null;
    final evidence = receipt?.isLoading == false ? receipt?.valueOrNull : null;
    final palette = HeritageHomePalette.of(context);
    final statusColor = isCancelled ? palette.coral : palette.aqua;
    final timeStr = _driverFormatTime12h(trip.createdAt, isArabic: isArabic);
    final fareText =
        evidence == null ? '—' : driverCashLabel(context, evidence.amountFils);

    return InkWell(
      onTap: () => context.push('/history/${trip.tripId}'),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: palette.line)),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: palette.chipBg,
                borderRadius: BorderRadius.circular(13),
              ),
              alignment: Alignment.center,
              child: HeritageHistoryIcon.car(
                size: 22,
                color: palette.secondary,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trip.destination.displayValue,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _driverTextStyle(
                      context,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${trip.pickup.displayValue} · $timeStr',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _driverTextStyle(
                      context,
                      fontSize: 13,
                      color: palette.secondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    driverTripStatus(context, trip.status),
                    style: _driverTextStyle(
                      context,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  fareText,
                  style: _driverTextStyle(
                    context,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                    tabular: true,
                  ),
                ),
                const SizedBox(height: 6),
                HeritageHistoryIcon.chevronRight(
                  size: 16,
                  color: palette.secondary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

DateTime _jordan(DateTime date) =>
    date.toUtc().add(DriverEarningsWindow.jordanOffset);
