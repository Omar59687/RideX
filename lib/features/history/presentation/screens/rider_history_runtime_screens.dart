import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:ridex/core/models/cash_payment.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/rider_canonical_trip_detail_repository.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';
import 'package:ridex/features/history/data/rider_history_summary_repository.dart';
import 'package:ridex/features/history/data/trip_receipt_pdf_service.dart';
import 'package:ridex/features/history/history_page_size.dart';
import 'package:ridex/features/history/presentation/providers/rider_canonical_trip_detail_providers.dart';
import 'package:ridex/features/history/presentation/providers/rider_history_summary_provider.dart';
import 'package:ridex/features/history/presentation/screens/driver_canonical_history_screens.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_history_icons.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_trip_details_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/rider_payments/models/rider_receipt_state.dart';
import 'package:ridex/features/rider_payments/presentation/providers/rider_checkout_controller_provider.dart';
import 'package:ridex/features/rider_payments/presentation/widgets/rider_checkout_panel.dart';

enum _CanonicalHistoryFilter { all, completed, cancelled }

typedef _HistoryPalette = HeritageHomePalette;

bool _isArabicLocale(BuildContext context) =>
    Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

bool _isCancelledStatus(DriverTripLifecycleStatus status) =>
    status == DriverTripLifecycleStatus.cancelledByRider ||
    status == DriverTripLifecycleStatus.cancelledByDriver ||
    status == DriverTripLifecycleStatus.cancelledByAdmin ||
    status == DriverTripLifecycleStatus.failed;

const List<String> _arabicMonths = [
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

const List<String> _englishMonths = [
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

String _formatLocalizedDayMonth(DateTime value, {required bool isArabic}) {
  final local = value.toLocal();
  final monthName = isArabic
      ? _arabicMonths[local.month - 1]
      : _englishMonths[local.month - 1];
  return '${local.day} $monthName';
}

String _formatLocalizedTime12h(DateTime value, {required bool isArabic}) {
  final local = value.toLocal();
  final hour24 = local.hour;
  final hour12 = hour24 == 0 ? 12 : (hour24 > 12 ? hour24 - 12 : hour24);
  final minute = local.minute.toString().padLeft(2, '0');
  final period =
      hour24 >= 12 ? (isArabic ? 'م' : 'PM') : (isArabic ? 'ص' : 'AM');
  return '$hour12:$minute $period';
}

String _formatLocalizedDateTime(DateTime value, {required bool isArabic}) =>
    '${_formatLocalizedDayMonth(value, isArabic: isArabic)} · '
    '${_formatLocalizedTime12h(value, isArabic: isArabic)}';

String _formatLocalizedVehicleType(String? code, {required bool isArabic}) {
  if (code == null || code.trim().isEmpty) return '—';
  return switch (code.trim().toLowerCase()) {
    'economy' => isArabic ? 'اقتصادي' : 'Economy',
    'comfort' => isArabic ? 'مريح' : 'Comfort',
    'xl' => isArabic ? 'كبير XL' : 'XL',
    final other => other,
  };
}

String _formatLocalizedDuration(int? seconds, {required bool isArabic}) {
  if (seconds == null || seconds <= 0) return '—';
  final minutes = (seconds / 60).round().clamp(1, 9999);
  return isArabic ? '$minutes د' : '$minutes min';
}

String _formatLocalizedDistance(int? meters, {required bool isArabic}) {
  if (meters == null || meters <= 0) return '—';
  final km = (meters / 1000).toStringAsFixed(1);
  return isArabic ? '$km كم' : '$km km';
}

class _HistoryFilterPill extends StatelessWidget {
  const _HistoryFilterPill({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final _HistoryPalette palette;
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
              style: TextStyle(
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

class _CanonicalHistoryRow extends StatelessWidget {
  const _CanonicalHistoryRow({
    required this.row,
    required this.palette,
    required this.isArabic,
    required this.onTap,
    super.key,
  });

  final RiderHistorySummary row;
  final _HistoryPalette palette;
  final bool isArabic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isCancelled = _isCancelledStatus(row.status);
    final title = row.destinationLabel?.trim().isNotEmpty == true
        ? row.destinationLabel!.trim()
        : _statusLabel(row.status, isArabic: isArabic);
    final paymentLabel = row.paymentMethod == null
        ? (isArabic ? 'الدفع غير مؤكد' : 'Payment unverified')
        : switch (row.paymentMethod!) {
            PaymentMethod.cash => isArabic ? 'نقدي' : 'Cash',
            PaymentMethod.card => isArabic ? 'بطاقة' : 'Card',
          };
    final areaOrPayment = row.pickupLabel?.trim().isNotEmpty == true
        ? row.pickupLabel!.trim()
        : paymentLabel;
    final timeStr = _formatLocalizedTime12h(row.createdAt, isArabic: isArabic);
    final statusText = _statusLabel(row.status, isArabic: isArabic);
    final statusColor = isCancelled ? palette.coral : palette.aqua;
    final fareText = isCancelled || row.fareFils == null
        ? '—'
        : _formatHeritageMoney(row.fareFils!, isArabic: isArabic);

    return Semantics(
      button: true,
      label: '$title, $statusText, $timeStr, $fareText',
      child: InkWell(
        onTap: onTap,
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
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$areaOrPayment · $timeStr',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: palette.secondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      statusText,
                      style: TextStyle(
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
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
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
      ),
    );
  }
}

/// Selects the authenticated participant's own canonical history surface.
class RoleAwareHistoryRoute extends ConsumerWidget {
  const RoleAwareHistoryRoute({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(sessionControllerProvider).role;
    if (role == RideRole.rider) return const RiderCanonicalHistoryScreen();
    if (role == RideRole.driver) return const DriverCanonicalHistoryScreen();
    final isArabic = _isArabicLocale(context);
    return Scaffold(
      body: Center(
        child: Text(
          isArabic
              ? 'سجل الرحلات غير متاح لهذا الحساب.'
              : 'Trip history is unavailable for this account.',
        ),
      ),
    );
  }
}

class RoleAwareTripDetailsRoute extends ConsumerWidget {
  const RoleAwareTripDetailsRoute({required this.tripId, super.key});
  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(sessionControllerProvider).role;
    if (role == RideRole.rider) {
      return RiderCanonicalHistoryDetailScreen(tripId: tripId);
    }
    if (role == RideRole.driver) {
      return DriverCanonicalTripDetailsScreen(tripId: tripId);
    }
    final isArabic = _isArabicLocale(context);
    return Scaffold(
      body: Center(
        child: Text(
          isArabic
              ? 'تعذر التحقق من صلاحية الوصول إلى الرحلة.'
              : 'Trip access could not be verified.',
        ),
      ),
    );
  }
}

/// Approved RideX Heritage Activity — Option A backed by canonical Supabase
/// `user_trip_history_v1` pagination and participant authorization.
class RiderCanonicalHistoryScreen extends ConsumerStatefulWidget {
  const RiderCanonicalHistoryScreen({super.key});

  @override
  ConsumerState<RiderCanonicalHistoryScreen> createState() =>
      _RiderCanonicalHistoryScreenState();
}

class _RiderCanonicalHistoryScreenState
    extends ConsumerState<RiderCanonicalHistoryScreen> {
  final _rows = <RiderHistorySummary>[];
  RiderHistorySummaryCursor? _cursor;
  SessionState? _owner;
  int _generation = 0;
  bool _loading = false;
  bool _failed = false;
  bool _loaded = false;
  _CanonicalHistoryFilter _filter = _CanonicalHistoryFilter.all;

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
    final repository = ref.read(riderHistorySummaryRepositoryProvider);
    if (owner.role != RideRole.rider ||
        owner.user?.isBlocked != false ||
        repository == null) {
      setState(() {
        _rows.clear();
        _cursor = null;
        _owner = null;
        _loading = false;
        _failed = true;
        _loaded = true;
      });
      return;
    }
    final generation = ++_generation;
    final cursor = reset ? null : _cursor;
    setState(() {
      if (reset) {
        _rows.clear();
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
          !identical(ref.read(sessionControllerProvider), owner)) {
        return;
      }
      setState(() {
        _rows.addAll(page.rows);
        _cursor = page.nextCursor;
        _loaded = true;
        _loading = false;
      });
    } on Object {
      if (!mounted ||
          generation != _generation ||
          !identical(ref.read(sessionControllerProvider), owner)) {
        return;
      }
      setState(() {
        _failed = true;
        _loaded = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(sessionControllerProvider);
    final repository = ref.watch(riderHistorySummaryRepositoryProvider);
    ref.listen(sessionControllerProvider, (previous, next) {
      if (!identical(previous, next)) {
        _generation++;
        setState(() {
          _rows.clear();
          _cursor = null;
          _owner = null;
          _loaded = false;
          _loading = false;
          _filter = _CanonicalHistoryFilter.all;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _load(reset: true);
        });
      }
    });
    ref.listen(riderHistorySummaryRepositoryProvider, (previous, next) {
      if (!identical(previous, next)) {
        _generation++;
        setState(() {
          _rows.clear();
          _cursor = null;
          _owner = null;
          _loaded = false;
          _loading = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _load(reset: true);
        });
      }
    });

    final palette = _HistoryPalette.of(context);
    final isArabic = _isArabicLocale(context);

    if (current.role != RideRole.rider || current.user?.isBlocked != false) {
      return Scaffold(
        backgroundColor: palette.bg,
        body: Center(
          child: Text(
            isArabic
                ? 'سجّل الدخول كراكب لعرض رحلاتك.'
                : 'Sign in as a Rider to view your trips.',
          ),
        ),
      );
    }
    if (repository == null) {
      return Scaffold(
        backgroundColor: palette.bg,
        bottomNavigationBar: const RideXBottomNavigation(currentIndex: 1),
        body: Center(
          child: Text(
            isArabic
                ? 'تعذر التحقق من سجل الرحلات.'
                : 'Trip history could not be verified.',
          ),
        ),
      );
    }
    if (_owner != null && !identical(_owner, current)) {
      return Scaffold(
        backgroundColor: palette.bg,
        body: Center(
          child: Text(
            isArabic ? 'جاري تحديث سجل الراكب.' : 'Refreshing Rider history.',
          ),
        ),
      );
    }

    final visibleRows = _rows
        .where((row) => switch (_filter) {
              _CanonicalHistoryFilter.all => true,
              _CanonicalHistoryFilter.completed =>
                row.status == DriverTripLifecycleStatus.completed,
              _CanonicalHistoryFilter.cancelled =>
                _isCancelledStatus(row.status),
            })
        .toList(growable: false);

    return Scaffold(
      backgroundColor: palette.bg,
      bottomNavigationBar: const RideXBottomNavigation(currentIndex: 1),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // .act-header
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
                          isArabic ? 'النشاط' : 'Activity',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: isArabic ? 0 : -0.84,
                            height: 1.15,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          isArabic ? 'رحلاتك السابقة.' : 'Your previous rides.',
                          style: TextStyle(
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

            // .act-filters
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              child: Row(
                children: [
                  for (var index = 0;
                      index < _CanonicalHistoryFilter.values.length;
                      index++) ...[
                    if (index > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _HistoryFilterPill(
                        key: ValueKey(
                          'canonical-history-filter-${_CanonicalHistoryFilter.values[index].name}',
                        ),
                        label: switch (_CanonicalHistoryFilter.values[index]) {
                          _CanonicalHistoryFilter.all =>
                            isArabic ? 'الكل' : 'All',
                          _CanonicalHistoryFilter.completed =>
                            isArabic ? 'مكتملة' : 'Completed',
                          _CanonicalHistoryFilter.cancelled =>
                            isArabic ? 'ملغاة' : 'Cancelled',
                        },
                        selected:
                            _filter == _CanonicalHistoryFilter.values[index],
                        palette: palette,
                        onTap: () => setState(
                          () => _filter = _CanonicalHistoryFilter.values[index],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Content
            Expanded(
              child: !_loaded
                  ? const Center(child: CircularProgressIndicator())
                  : _failed && _rows.isEmpty
                      ? _wrapRefreshableEmpty(
                          Center(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    isArabic
                                        ? 'تعذر التحقق من سجل الرحلات.'
                                        : 'Trip history could not be verified.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: palette.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  TextButton(
                                    onPressed: () => _load(reset: true),
                                    child: Text(
                                      isArabic ? 'إعادة المحاولة' : 'Retry',
                                      style: TextStyle(
                                        color: palette.iris,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : _rows.isEmpty
                          ? _wrapRefreshableEmpty(
                              _EmptyActivityCard(
                                palette: palette,
                                title: isArabic
                                    ? 'لا توجد رحلات بعد'
                                    : 'No rides in this view',
                                subtitle: isArabic
                                    ? 'ستظهر رحلاتك المكتملة والملغاة هنا.'
                                    : 'Completed and cancelled rides will appear here.',
                              ),
                            )
                          : visibleRows.isEmpty && _cursor == null
                              ? _wrapRefreshableEmpty(
                                  _EmptyActivityCard(
                                    palette: palette,
                                    title: isArabic
                                        ? 'لا توجد رحلات في هذا العرض'
                                        : 'No rides in this view',
                                    subtitle: isArabic
                                        ? 'ستظهر رحلاتك المكتملة والملغاة هنا.'
                                        : 'Completed and cancelled rides will appear here.',
                                    actionLabel: isArabic
                                        ? 'عرض كل الرحلات'
                                        : 'Show all rides',
                                    onAction: () => setState(
                                      () =>
                                          _filter = _CanonicalHistoryFilter.all,
                                    ),
                                  ),
                                )
                              : _buildHistoryList(
                                  context,
                                  rows: visibleRows,
                                  palette: palette,
                                  isArabic: isArabic,
                                  loading: _loading,
                                  canLoadMore: _cursor != null || _failed,
                                  onLoadMore: () => _load(reset: false),
                                ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wrapRefreshableEmpty(Widget child) {
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryList(
    BuildContext context, {
    required List<RiderHistorySummary> rows,
    required _HistoryPalette palette,
    required bool isArabic,
    required bool loading,
    required bool canLoadMore,
    required VoidCallback onLoadMore,
  }) {
    final children = <Widget>[];
    String? previousGroup;
    for (final row in rows) {
      final group = _relativeDayLabel(row.createdAt, isArabic: isArabic);
      if (group != previousGroup) {
        if (previousGroup != null) {
          children.add(const SizedBox(height: 18));
        }
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              group,
              style: TextStyle(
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
        _CanonicalHistoryRow(
          key: ValueKey('canonical-history-${row.tripId}'),
          row: row,
          palette: palette,
          isArabic: isArabic,
          onTap: () => context.push('/history/${row.tripId}'),
        ),
      );
    }

    if (canLoadMore) {
      children.add(const SizedBox(height: 14));
      children.add(
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: loading ? null : onLoadMore,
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
              loading
                  ? (isArabic ? 'جاري التحميل…' : 'Loading…')
                  : _failed
                      ? (isArabic ? 'إعادة المحاولة' : 'Retry')
                      : (isArabic ? 'تحميل المزيد' : 'Load more'),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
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

class _EmptyActivityCard extends StatelessWidget {
  const _EmptyActivityCard({
    required this.palette,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final _HistoryPalette palette;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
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
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: palette.secondary,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 12),
                TextButton(
                  onPressed: onAction,
                  child: Text(
                    actionLabel!,
                    style: TextStyle(
                      color: palette.iris,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Approved RideX Heritage Trip Details & Receipt — Option B backed by
/// exact participant-RLS Supabase reads, verified cash/card payment evidence,
/// and Arabic/English Unicode PDF receipt export with native Open/Share.
class RiderCanonicalHistoryDetailScreen extends ConsumerStatefulWidget {
  const RiderCanonicalHistoryDetailScreen({
    required this.tripId,
    this.pdfService,
    super.key,
  });

  final String tripId;
  final TripReceiptPdfService? pdfService;

  @override
  ConsumerState<RiderCanonicalHistoryDetailScreen> createState() =>
      _RiderCanonicalHistoryDetailScreenState();
}

class _RiderCanonicalHistoryDetailScreenState
    extends ConsumerState<RiderCanonicalHistoryDetailScreen> {
  RiderHistorySummary? _trip;
  SessionState? _owner;
  int _generation = 0;
  bool _loading = true;
  bool _failed = false;
  bool _breakdownExpanded = false;
  bool _downloadingReceipt = false;

  late final TripReceiptPdfService _pdfService =
      widget.pdfService ?? TripReceiptPdfService();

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

  Future<void> _load() async {
    final owner = ref.read(sessionControllerProvider);
    final repository = ref.read(riderHistorySummaryRepositoryProvider);
    final generation = ++_generation;
    setState(() {
      _owner = owner;
      _trip = null;
      _loading = true;
      _failed = false;
    });
    try {
      final trip = repository == null
          ? null
          : await repository.readExactTrip(widget.tripId);
      if (!mounted ||
          generation != _generation ||
          !identical(ref.read(sessionControllerProvider), owner)) {
        return;
      }
      setState(() {
        _trip = trip;
        _loading = false;
      });
      if (trip?.paymentMethod == PaymentMethod.card) {
        await ref
            .read(riderCheckoutControllerProvider)
            .refresh(tripId: widget.tripId);
      }
    } on Object {
      if (!mounted ||
          generation != _generation ||
          !identical(ref.read(sessionControllerProvider), owner)) {
        return;
      }
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  Future<void> _downloadReceipt({
    required RiderHistorySummary trip,
    required RiderCanonicalTripDetail? cashDetail,
    required RiderReceiptState? cardReceiptState,
    required bool isArabic,
    required _HistoryPalette palette,
  }) async {
    if (_downloadingReceipt) return;

    final verifiedCardReceipt = switch (cardReceiptState) {
      RiderReceiptVerified(:final receipt) => receipt,
      _ => null,
    };
    final hasVerifiedCash = cashDetail != null &&
        cashDetail.tripId == trip.tripId &&
        cashDetail.tripVersion == trip.version &&
        cashDetail.payment.status == CashPaymentStatus.paid;

    if (!hasVerifiedCash && verifiedCardReceipt == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'الإيصال الموثّق غير متاح لهذه الرحلة حالياً.'
                : 'A verified receipt is not available for this trip yet.',
          ),
        ),
      );
      return;
    }

    setState(() => _downloadingReceipt = true);
    try {
      final breakdown = trip.fareBreakdown;
      final breakdownLines = <({String label, String amount})>[];
      if (breakdown != null && !_isCancelledStatus(trip.status)) {
        breakdownLines.add((
          label: isArabic ? 'الأجرة الأساسية' : 'Base fare',
          amount:
              _formatHeritageMoney(breakdown.baseFareFils, isArabic: isArabic),
        ));
        breakdownLines.add((
          label: isArabic ? 'المسافة والوقت' : 'Distance & time',
          amount: _formatHeritageMoney(
            breakdown.distanceFils + breakdown.durationFils,
            isArabic: isArabic,
          ),
        ));
        if (breakdown.stopsFils > 0) {
          final stopCount = trip.stopLabels.length;
          breakdownLines.add((
            label: isArabic
                ? (stopCount > 0
                    ? 'رسوم التوقفات ($stopCount)'
                    : 'رسوم التوقفات')
                : (stopCount > 0 ? 'Stops fee ($stopCount)' : 'Stops fee'),
            amount:
                _formatHeritageMoney(breakdown.stopsFils, isArabic: isArabic),
          ));
        }
        if (breakdown.minimumApplied) {
          breakdownLines.add((
            label: isArabic ? 'الحد الأدنى للأجرة' : 'Minimum fare applied',
            amount: _formatHeritageMoney(
              breakdown.minimumFareFils,
              isArabic: isArabic,
            ),
          ));
        }
      }

      final totalFils =
          hasVerifiedCash ? cashDetail.payment.amountFils : trip.fareFils;
      final totalFareLabel = totalFils != null
          ? _formatHeritageMoney(totalFils, isArabic: isArabic)
          : (isArabic ? 'دفع بالبطاقة موثّق' : 'Verified Card Payment');
      final issuedAt = cashDetail?.receiptIssuedAt;
      final receiptNumber =
          cashDetail?.receiptNumber ?? verifiedCardReceipt?.receiptNumber;

      final receiptData = TripReceiptData(
        tripId: trip.tripId,
        dateTimeLabel: _formatLocalizedDateTime(
          trip.createdAt,
          isArabic: isArabic,
        ),
        statusLabel: _statusLabel(trip.status, isArabic: isArabic),
        pickupLabel: trip.pickupLabel ??
            (isArabic ? 'موقع الانطلاق' : 'Pickup location'),
        destinationLabel:
            trip.destinationLabel ?? (isArabic ? 'الوجهة' : 'Destination'),
        paymentMethodLabel: trip.paymentMethod == PaymentMethod.card
            ? (isArabic ? 'بطاقة' : 'Card')
            : (isArabic ? 'نقدي' : 'Cash'),
        totalFareLabel: totalFareLabel,
        isArabic: isArabic,
        receiptNumber: receiptNumber,
        receiptIssuedDateLabel: issuedAt == null
            ? null
            : _formatLocalizedDateTime(issuedAt, isArabic: isArabic),
        receiptStatusLabel: hasVerifiedCash
            ? (cashDetail.receipt == RiderReceiptEvidence.issued
                ? (isArabic
                    ? 'تم التحقق من إصدار الإيصال'
                    : 'Verified canonical receipt issued')
                : (isArabic
                    ? 'تم التحقق من الدفع؛ إصدار الإيصال قيد الانتظار'
                    : 'Payment verified; receipt issuance pending'))
            : (isArabic
                ? 'تم التحقق من إيصال البطاقة'
                : 'Verified canonical card receipt'),
        stops: trip.stopLabels,
        durationLabel: trip.routeDurationSeconds == null
            ? null
            : _formatLocalizedDuration(
                trip.routeDurationSeconds,
                isArabic: isArabic,
              ),
        distanceLabel: trip.routeDistanceMeters == null
            ? null
            : _formatLocalizedDistance(
                trip.routeDistanceMeters,
                isArabic: isArabic,
              ),
        rideTypeLabel: trip.vehicleTypeCode == null
            ? null
            : _formatLocalizedVehicleType(
                trip.vehicleTypeCode,
                isArabic: isArabic,
              ),
        breakdownLines: breakdownLines,
      );

      final file = await _pdfService.saveReceiptPdf(receiptData);
      if (!mounted) return;
      await _showReceiptReadySheet(
        context,
        file: file,
        receiptNumber: receiptNumber,
        totalFareLabel: totalFareLabel,
        isArabic: isArabic,
        palette: palette,
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'تعذر حفظ إيصال PDF.'
                : 'Could not save the receipt PDF.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _downloadingReceipt = false);
      }
    }
  }

  Future<void> _showReceiptReadySheet(
    BuildContext context, {
    required File file,
    required String? receiptNumber,
    required String totalFareLabel,
    required bool isArabic,
    required _HistoryPalette palette,
  }) async {
    final fileName = file.path.split(RegExp(r'[/\\]')).last;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.line,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isArabic ? 'الإيصال جاهز' : 'Receipt ready',
                  key: const ValueKey('receipt-ready-sheet-title'),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  receiptNumber != null
                      ? '$fileName · #$receiptNumber · $totalFareLabel'
                      : '$fileName · $totalFareLabel',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: palette.secondary,
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  key: const ValueKey('receipt-open-pdf-button'),
                  onPressed: () async {
                    Navigator.of(sheetContext).pop();
                    try {
                      await _pdfService.openReceiptPdf(
                        file,
                        title:
                            isArabic ? 'إيصال رحلة رايد إكس' : 'RideX Receipt',
                      );
                    } on Object {
                      if (!mounted) return;
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isArabic
                                ? 'تعذر فتح ملف PDF على هذا الجهاز.'
                                : 'Could not open the PDF on this device.',
                          ),
                        ),
                      );
                    }
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 50),
                    backgroundColor: const Color(0xFF625BF6),
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
                  label: Text(
                    isArabic ? 'فتح الإيصال PDF' : 'Open PDF receipt',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const ValueKey('receipt-share-pdf-button'),
                  onPressed: () async {
                    Navigator.of(sheetContext).pop();
                    try {
                      await _pdfService.shareReceiptPdf(
                        file,
                        title:
                            isArabic ? 'إيصال رحلة رايد إكس' : 'RideX Receipt',
                      );
                    } on Object {
                      if (!mounted) return;
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isArabic
                                ? 'تعذرت مشاركة ملف PDF.'
                                : 'Could not share the PDF receipt.',
                          ),
                        ),
                      );
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                    foregroundColor: palette.iris,
                    side: BorderSide(color: palette.line),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.share_outlined, size: 19),
                  label: Text(
                    isArabic ? 'مشاركة أو حفظ PDF' : 'Share or save PDF',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final repository = ref.watch(riderHistorySummaryRepositoryProvider);
    ref.listen(sessionControllerProvider, (previous, next) {
      if (!identical(previous, next)) {
        _generation++;
        setState(() {
          _trip = null;
          _owner = null;
          _loading = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _load();
        });
      }
    });
    ref.listen(riderHistorySummaryRepositoryProvider, (previous, next) {
      if (!identical(previous, next)) {
        _generation++;
        setState(() {
          _trip = null;
          _owner = null;
          _loading = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _load();
        });
      }
    });

    final palette = _HistoryPalette.of(context);
    final isArabic = _isArabicLocale(context);

    if (session.role != RideRole.rider || session.user?.isBlocked != false) {
      return Scaffold(
        backgroundColor: palette.bg,
        body: Center(
          child: Text(
            isArabic
                ? 'تعذر التحقق من صلاحية الوصول إلى الرحلة.'
                : 'Trip access could not be verified.',
          ),
        ),
      );
    }
    if (repository == null) {
      return Scaffold(
        backgroundColor: palette.bg,
        body: Center(
          child: Text(
            isArabic
                ? 'تعذر التحقق من صلاحية الوصول إلى الرحلة.'
                : 'Trip access could not be verified.',
          ),
        ),
      );
    }
    if (_owner != null && !identical(_owner, session)) {
      return Scaffold(
        backgroundColor: palette.bg,
        body: Center(
          child: Text(
            isArabic ? 'جاري تحديث تفاصيل الرحلة.' : 'Refreshing Trip details.',
          ),
        ),
      );
    }

    final trip = _trip;
    final isCompletedCash = trip != null &&
        trip.paymentMethod == PaymentMethod.cash &&
        trip.status == DriverTripLifecycleStatus.completed;
    final cashDetailAsync = isCompletedCash
        ? ref.watch(riderExactCanonicalCashTripProvider(trip.tripId))
        : null;
    final verifiedCashDetail = trip == null
        ? null
        : cashDetailAsync?.maybeWhen(
            data: (detail) => detail != null &&
                    detail.tripId == trip.tripId &&
                    detail.tripVersion == trip.version
                ? detail
                : null,
            orElse: () => null,
          );
    final checkoutState = trip?.paymentMethod == PaymentMethod.card
        ? ref.watch(riderCheckoutControllerProvider).state
        : null;

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _failed
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isArabic
                              ? 'تعذر التحقق من تفاصيل الرحلة.'
                              : 'Trip details could not be verified.',
                          style: TextStyle(color: palette.ink),
                        ),
                        TextButton(
                          onPressed: _load,
                          child: Text(isArabic ? 'إعادة المحاولة' : 'Retry'),
                        ),
                      ],
                    ),
                  )
                : trip == null
                    ? Center(
                        child: Text(
                          isArabic
                              ? 'الرحلة غير متاحة أو لا يمكن التحقق من صلاحيتها.'
                              : 'Trip is unavailable or could not be authorized.',
                          style: TextStyle(color: palette.ink),
                        ),
                      )
                    : _buildTripDetailsBody(
                        context,
                        trip: trip,
                        palette: palette,
                        isArabic: isArabic,
                        cashDetail: verifiedCashDetail,
                        cardReceiptState: checkoutState?.receipt,
                      ),
      ),
    );
  }

  Widget _buildTripDetailsBody(
    BuildContext context, {
    required RiderHistorySummary trip,
    required _HistoryPalette palette,
    required bool isArabic,
    required RiderCanonicalTripDetail? cashDetail,
    required RiderReceiptState? cardReceiptState,
  }) {
    final isCancelled = _isCancelledStatus(trip.status);
    final statusText = _statusLabel(trip.status, isArabic: isArabic);
    final statusColor = isCancelled ? palette.coral : palette.aqua;
    final dateStr =
        _formatLocalizedDateTime(trip.createdAt, isArabic: isArabic);
    final startTimeStr = DateFormat('HH:mm').format(trip.createdAt.toLocal());
    final endTimeStr = trip.completedAt != null && !isCancelled
        ? DateFormat('HH:mm').format(trip.completedAt!.toLocal())
        : '—';
    final paymentTitle = switch (trip.paymentMethod) {
      PaymentMethod.cash => isArabic ? 'دفع نقدي' : 'Cash payment',
      PaymentMethod.card => isArabic ? 'دفع بالبطاقة' : 'Card payment',
      null => isArabic ? 'الدفع غير مؤكد' : 'Payment unverified',
    };
    final effectiveFareFils =
        cashDetail?.payment.amountFils ?? (isCancelled ? null : trip.fareFils);
    final fareDisplay = effectiveFareFils != null
        ? _formatHeritageMoney(effectiveFareFils, isArabic: isArabic)
        : (isCancelled ? (isArabic ? '0.00 د.أ' : '0.00 JOD') : '—');
    final durationVal = isCancelled
        ? '—'
        : _formatLocalizedDuration(
            trip.routeDurationSeconds,
            isArabic: isArabic,
          );
    final distanceVal = isCancelled
        ? '—'
        : _formatLocalizedDistance(
            trip.routeDistanceMeters,
            isArabic: isArabic,
          );
    final rideTypeVal = _formatLocalizedVehicleType(
      trip.vehicleTypeCode,
      isArabic: isArabic,
    );

    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight - 32,
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // .td-header (.td-back-btn has margin-inline-start: -8px)
                  Row(
                    children: [
                      Transform.translate(
                        offset: Offset(isRtl ? 8 : -8, 0),
                        child: Semantics(
                          button: true,
                          label: isArabic ? 'رجوع' : 'Back',
                          child: InkWell(
                            key: const ValueKey('trip-details-back-button'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              if (context.canPop()) {
                                context.pop();
                              } else {
                                context.go('/history');
                              }
                            },
                            child: SizedBox(
                              width: 38,
                              height: 38,
                              child: Center(
                                child: HeritageHistoryIcon.backArrow(
                                  size: 22,
                                  color: palette.ink,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Text(
                          isArabic ? 'تفاصيل الرحلة' : 'Trip details',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: isArabic ? 0 : -0.55,
                            color: palette.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // .td-meta-row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          dateStr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: palette.secondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // .td-map-card
                  HeritageTripDetailsMap(
                    tripId: trip.tripId,
                    stopsCount: trip.stopLabels.length,
                    pickupPoint: trip.pickupPoint,
                    destinationPoint: trip.destinationPoint,
                    stopPoints: trip.stopPoints,
                    pickupLabel:
                        trip.pickupLabel ?? (isArabic ? 'الانطلاق' : 'Pickup'),
                    destinationLabel: trip.destinationLabel ??
                        (isArabic ? 'الوجهة' : 'Destination'),
                    stopLabels: trip.stopLabels,
                    height: 162,
                    semanticLabel: isArabic
                        ? 'خريطة مسار الرحلة'
                        : 'Trip route overview map',
                  ),
                  if (trip.pickupPoint != null &&
                      trip.destinationPoint != null) ...[
                    const SizedBox(height: 10),
                    _OpenInGoogleMapsPill(
                      pickupPoint: trip.pickupPoint!,
                      destinationPoint: trip.destinationPoint!,
                      stopPoints: trip.stopPoints,
                      isArabic: isArabic,
                      palette: palette,
                    ),
                  ],
                  const SizedBox(height: 18),

                  // .td-section-title
                  Text(
                    isArabic ? 'مسار رحلتك' : 'Your journey',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: isArabic ? 0 : -0.36,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // .td-journey-list (pickup + real intermediate stops + destination)
                  _HeritageJourneyTimeline(
                    pickupTitle: trip.pickupLabel ??
                        (isArabic
                            ? 'تفاصيل نقطة الانطلاق غير متوفرة'
                            : 'Pickup details unavailable'),
                    pickupSub: isArabic ? 'الانطلاق' : 'Pickup',
                    startTime: startTimeStr,
                    stopLabels: trip.stopLabels,
                    isArabic: isArabic,
                    destinationTitle: trip.destinationLabel ??
                        (isArabic
                            ? 'تفاصيل الوجهة غير متوفرة'
                            : 'Destination details unavailable'),
                    destinationSub: isArabic ? 'الوجهة' : 'Destination',
                    endTime: endTimeStr,
                    palette: palette,
                  ),
                  const SizedBox(height: 16),

                  Divider(height: 1, thickness: 1, color: palette.line),
                  const SizedBox(height: 16),

                  // .td-metrics (locked route estimates + vehicle category)
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          label: isArabic
                              ? 'المدة المقدّرة للمسار: $durationVal'
                              : 'Estimated route duration: $durationVal',
                          child: _HeritageMetricCell(
                            icon: HeritageHistoryIcon.clock(
                              size: 14,
                              color: palette.secondary,
                            ),
                            label: isArabic ? 'المدة' : 'Duration',
                            value: durationVal,
                            palette: palette,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          label: isArabic
                              ? 'المسافة المقدّرة للمسار: $distanceVal'
                              : 'Estimated route distance: $distanceVal',
                          child: _HeritageMetricCell(
                            icon: HeritageHistoryIcon.routeLine(
                              size: 14,
                              color: palette.secondary,
                            ),
                            label: isArabic ? 'المسافة' : 'Distance',
                            value: distanceVal,
                            palette: palette,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _HeritageMetricCell(
                          label: isArabic ? 'نوع الرحلة' : 'Ride type',
                          value: rideTypeVal,
                          palette: palette,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  Divider(height: 1, thickness: 1, color: palette.line),
                  const SizedBox(height: 14),

                  // .td-payment-row
                  Row(
                    children: [
                      SizedBox(
                        width: 26,
                        height: 26,
                        child: Center(
                          child: trip.paymentMethod == PaymentMethod.card
                              ? Icon(
                                  Icons.credit_card_rounded,
                                  size: 22,
                                  color: palette.aqua,
                                )
                              : HeritageHistoryIcon.cashOutline(
                                  size: 24,
                                  color: palette.aqua,
                                ),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              paymentTitle,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: palette.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isArabic ? 'الأجرة النهائية' : 'Final fare',
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        fareDisplay,
                        key: const ValueKey('td-final-fare'),
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: palette.ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Canonical verification evidence
                  if (trip.paymentMethod == PaymentMethod.card)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: RiderCheckoutPanel(
                        state: ref.watch(riderCheckoutControllerProvider).state,
                        onRetry: () => ref
                            .read(riderCheckoutControllerProvider)
                            .refresh(tripId: widget.tripId),
                        onReceiptRecheck: () => ref
                            .read(riderCheckoutControllerProvider)
                            .refresh(tripId: widget.tripId),
                      ),
                    )
                  else if (trip.paymentMethod == PaymentMethod.cash &&
                      trip.status == DriverTripLifecycleStatus.completed)
                    _CompletedCashEvidence(
                      trip: trip,
                      palette: palette,
                      isArabic: isArabic,
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        isArabic
                            ? 'الدفع والإيصال غير موثّقين.'
                            : 'Payment and receipt are unverified.',
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.secondary,
                        ),
                      ),
                    ),

                  // .td-breakdown-toggle
                  Semantics(
                    button: true,
                    toggled: _breakdownExpanded,
                    label:
                        isArabic ? 'عرض تفاصيل الأجرة' : 'View fare breakdown',
                    child: InkWell(
                      key: const ValueKey('td-breakdown-toggle'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(
                        () => _breakdownExpanded = !_breakdownExpanded,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              isArabic
                                  ? 'عرض تفاصيل الأجرة'
                                  : 'View fare breakdown',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: palette.iris,
                              ),
                            ),
                            AnimatedRotation(
                              turns: _breakdownExpanded ? 0.5 : 0,
                              duration: const Duration(milliseconds: 180),
                              child: HeritageHistoryIcon.chevronDown(
                                size: 17,
                                color: palette.iris,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // .td-breakdown-box
                  if (_breakdownExpanded) ...[
                    const SizedBox(height: 6),
                    _FareBreakdownCard(
                      isCancelled: isCancelled,
                      isArabic: isArabic,
                      palette: palette,
                      breakdown: trip.fareBreakdown,
                      stopsCount: trip.stopLabels.length,
                      paymentTitle: paymentTitle,
                      fareDisplay: fareDisplay,
                    ),
                  ],

                  const Spacer(),
                  const SizedBox(height: 10),

                  // .td-footer-actions
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const ValueKey('td-download-receipt-button'),
                      onPressed: _downloadingReceipt
                          ? null
                          : () => _downloadReceipt(
                                trip: trip,
                                cashDetail: cashDetail,
                                cardReceiptState: cardReceiptState,
                                isArabic: isArabic,
                                palette: palette,
                              ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(double.infinity, 54),
                        backgroundColor: const Color(0xFF625BF6),
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                        elevation: 0,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_downloadingReceipt)
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          else
                            HeritageHistoryIcon.download(
                              size: 19,
                              color: Colors.white,
                            ),
                          const SizedBox(width: 9),
                          Text(
                            isArabic ? 'تحميل الإيصال' : 'Download receipt',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FareBreakdownCard extends StatelessWidget {
  const _FareBreakdownCard({
    required this.isCancelled,
    required this.isArabic,
    required this.palette,
    required this.breakdown,
    required this.stopsCount,
    required this.paymentTitle,
    required this.fareDisplay,
  });

  final bool isCancelled;
  final bool isArabic;
  final _HistoryPalette palette;
  final FareBreakdown? breakdown;
  final int stopsCount;
  final String paymentTitle;
  final String fareDisplay;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('td-breakdown-box'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isCancelled) ...[
            _BreakdownRow(
              label: isArabic ? 'رسوم الإلغاء' : 'Cancellation fee',
              value: isArabic ? '0.00 د.أ' : '0.00 JOD',
              palette: palette,
            ),
            const SizedBox(height: 8),
            Text(
              isArabic
                  ? 'لا توجد رسوم — تم الإلغاء قبل الانطلاق.'
                  : 'No charge — cancelled before pickup.',
              style: TextStyle(fontSize: 13, color: palette.secondary),
            ),
          ] else if (breakdown != null) ...[
            Text(
              isArabic
                  ? 'تفصيل الأجرة المقدّرة عند الحجز'
                  : 'Quoted fare breakdown (locked at booking)',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: palette.secondary,
              ),
            ),
            const SizedBox(height: 8),
            _BreakdownRow(
              label: isArabic ? 'الأجرة الأساسية' : 'Base fare',
              value: _formatHeritageMoney(
                breakdown!.baseFareFils,
                isArabic: isArabic,
              ),
              palette: palette,
            ),
            const SizedBox(height: 8),
            _BreakdownRow(
              label: isArabic ? 'المسافة والوقت' : 'Distance & time',
              value: _formatHeritageMoney(
                breakdown!.distanceFils + breakdown!.durationFils,
                isArabic: isArabic,
              ),
              palette: palette,
            ),
            if (breakdown!.stopsFils > 0) ...[
              const SizedBox(height: 8),
              _BreakdownRow(
                label: isArabic
                    ? (stopsCount > 0
                        ? 'رسوم التوقفات ($stopsCount)'
                        : 'رسوم التوقفات')
                    : (stopsCount > 0
                        ? 'Stops fee ($stopsCount)'
                        : 'Stops fee'),
                value: _formatHeritageMoney(
                  breakdown!.stopsFils,
                  isArabic: isArabic,
                ),
                palette: palette,
              ),
            ],
            if (breakdown!.minimumApplied) ...[
              const SizedBox(height: 8),
              _BreakdownRow(
                label: isArabic ? 'تطبيق الحد الأدنى' : 'Minimum fare applied',
                value: _formatHeritageMoney(
                  breakdown!.minimumFareFils,
                  isArabic: isArabic,
                ),
                palette: palette,
              ),
            ],
            const SizedBox(height: 8),
            Divider(height: 1, color: palette.line),
            const SizedBox(height: 8),
            _BreakdownRow(
              label: isArabic ? 'المجموع' : 'Total',
              value: fareDisplay,
              palette: palette,
              isTotal: true,
            ),
          ] else ...[
            _BreakdownRow(
              label: isArabic ? 'طريقة الدفع' : 'Payment method',
              value: paymentTitle,
              palette: palette,
            ),
            const SizedBox(height: 8),
            Text(
              isArabic
                  ? 'تفصيل بنود الأجرة غير متوفر لهذا السجل.'
                  : 'Itemized fare breakdown is unavailable for this trip record.',
              style: TextStyle(fontSize: 12.5, color: palette.secondary),
            ),
            const SizedBox(height: 8),
            Divider(height: 1, color: palette.line),
            const SizedBox(height: 8),
            _BreakdownRow(
              label: isArabic ? 'المجموع' : 'Total',
              value: fareDisplay,
              palette: palette,
              isTotal: true,
            ),
          ],
        ],
      ),
    );
  }
}

class _OpenInGoogleMapsPill extends StatelessWidget {
  const _OpenInGoogleMapsPill({
    required this.pickupPoint,
    required this.destinationPoint,
    required this.stopPoints,
    required this.isArabic,
    required this.palette,
  });

  final LocationPoint pickupPoint;
  final LocationPoint destinationPoint;
  final List<LocationPoint> stopPoints;
  final bool isArabic;
  final _HistoryPalette palette;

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
    final fallbackMessage = isArabic
        ? 'تعذّر فتح خرائط جوجل على هذا الجهاز.'
        : 'Could not open Google Maps on this device.';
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
                  isArabic ? 'فتح في خرائط جوجل' : 'Open in Google Maps',
                  style: TextStyle(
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

class _HeritageJourneyTimeline extends StatelessWidget {
  const _HeritageJourneyTimeline({
    required this.pickupTitle,
    required this.pickupSub,
    required this.startTime,
    required this.stopLabels,
    required this.isArabic,
    required this.destinationTitle,
    required this.destinationSub,
    required this.endTime,
    required this.palette,
  });

  final String pickupTitle;
  final String pickupSub;
  final String startTime;
  final List<String> stopLabels;
  final bool isArabic;
  final String destinationTitle;
  final String destinationSub;
  final String endTime;
  final _HistoryPalette palette;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _JourneyRow(
          dot: Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              color: palette.coral,
              shape: BoxShape.circle,
            ),
          ),
          showConnector: true,
          title: pickupTitle,
          subtitle: pickupSub,
          time: startTime,
          palette: palette,
        ),
        for (var i = 0; i < stopLabels.length; i++)
          _JourneyRow(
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
                '${i + 1}',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  height: 1,
                  color: palette.iris,
                ),
              ),
            ),
            showConnector: true,
            title: stopLabels[i],
            subtitle: isArabic ? 'محطة ${i + 1}' : 'Stop ${i + 1}',
            time: '',
            palette: palette,
          ),
        _JourneyRow(
          dot: Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              color: palette.aqua,
              shape: BoxShape.circle,
            ),
          ),
          showConnector: false,
          title: destinationTitle,
          subtitle: destinationSub,
          time: endTime,
          palette: palette,
        ),
      ],
    );
  }
}

class _JourneyRow extends StatelessWidget {
  const _JourneyRow({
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
  final _HistoryPalette palette;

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
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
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
                    style: TextStyle(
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
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: palette.secondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HeritageMetricCell extends StatelessWidget {
  const _HeritageMetricCell({
    this.icon,
    required this.label,
    required this.value,
    required this.palette,
  });

  final Widget? icon;
  final String label;
  final String value;
  final _HistoryPalette palette;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              icon!,
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: palette.secondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: palette.ink,
          ),
        ),
      ],
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({
    required this.label,
    required this.value,
    required this.palette,
    this.isTotal = false,
  });

  final String label;
  final String value;
  final _HistoryPalette palette;
  final bool isTotal;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: isTotal ? 14.5 : 13.5,
              fontWeight: isTotal ? FontWeight.w800 : FontWeight.w400,
              color: isTotal ? palette.ink : palette.secondary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          value,
          style: TextStyle(
            fontSize: isTotal ? 14.5 : 13.5,
            fontWeight: isTotal ? FontWeight.w800 : FontWeight.w700,
            color: palette.ink,
          ),
        ),
      ],
    );
  }
}

class _CompletedCashEvidence extends ConsumerWidget {
  const _CompletedCashEvidence({
    required this.trip,
    required this.palette,
    required this.isArabic,
  });

  final RiderHistorySummary trip;
  final _HistoryPalette palette;
  final bool isArabic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = riderExactCanonicalCashTripProvider(trip.tripId);
    final read = ref.watch(provider);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: read.when(
        skipLoadingOnRefresh: false,
        skipLoadingOnReload: false,
        loading: () => Text(
          isArabic
              ? 'جاري التحقق من الدفع النقدي والإيصال.'
              : 'Checking Cash payment and receipt.',
          style: TextStyle(fontSize: 12.5, color: palette.secondary),
        ),
        error: (_, __) => _unverified(ref, provider),
        data: (detail) {
          if (detail == null ||
              detail.tripId != trip.tripId ||
              detail.tripVersion != trip.version) {
            return _unverified(ref, provider);
          }
          final amountText = _formatHeritageMoney(
            detail.payment.amountFils,
            isArabic: isArabic,
          );
          final statusLine = switch (detail.payment.status) {
            CashPaymentStatus.paid =>
              isArabic ? 'الدفع نقداً · تم الدفع' : 'Cash payment · Paid',
            CashPaymentStatus.cashSelected => isArabic
                ? 'تم اختيار الدفع النقدي (غير مدفوع بعد)'
                : 'Cash selected (unpaid)',
            CashPaymentStatus.cancelled =>
              isArabic ? 'تم إلغاء الدفع النقدي' : 'Cash payment cancelled',
          };
          final receiptLine = detail.receipt == RiderReceiptEvidence.issued
              ? (detail.receiptNumber != null
                  ? (isArabic
                      ? 'تم التحقق من إصدار الإيصال (#${detail.receiptNumber}).'
                      : 'Receipt issuance verified (#${detail.receiptNumber}).')
                  : (isArabic
                      ? 'تم التحقق من إصدار الإيصال.'
                      : 'Receipt issuance verified.'))
              : (isArabic
                  ? 'الإيصال غير موثّق. هذا لا يعني فشل الدفع.'
                  : 'Receipt unverified. This does not mean payment failed.');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$amountText · $statusLine',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.secondary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                receiptLine,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: detail.receipt == RiderReceiptEvidence.issued
                      ? palette.aqua
                      : palette.secondary,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _unverified(
    WidgetRef ref,
    AutoDisposeFutureProvider<RiderCanonicalTripDetail?> provider,
  ) =>
      Wrap(
        spacing: 8,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            isArabic
                ? 'تعذر التحقق من الدفع النقدي والإيصال.'
                : 'Cash payment and receipt could not be verified.',
            style: TextStyle(fontSize: 12, color: palette.secondary),
          ),
          InkWell(
            onTap: () => ref.invalidate(provider),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                isArabic
                    ? 'إعادة التحقق من تفاصيل الدفع النقدي'
                    : 'Recheck Cash details',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: palette.iris,
                ),
              ),
            ),
          ),
        ],
      );
}

String _formatHeritageMoney(int fils, {required bool isArabic}) {
  final whole = fils ~/ 1000;
  final frac = (fils % 1000).toString().padLeft(3, '0');
  final dec = fils % 10 == 0 ? frac.substring(0, 2) : frac;
  final currency = isArabic ? 'د.أ' : 'JOD';
  return '$whole.$dec $currency';
}

String _statusLabel(
  DriverTripLifecycleStatus status, {
  required bool isArabic,
}) =>
    switch (status) {
      DriverTripLifecycleStatus.accepted => isArabic ? 'تم القبول' : 'Accepted',
      DriverTripLifecycleStatus.driverArriving =>
        isArabic ? 'السائق في الطريق' : 'Driver arriving',
      DriverTripLifecycleStatus.driverArrived =>
        isArabic ? 'وصل السائق' : 'Driver arrived',
      DriverTripLifecycleStatus.inProgress =>
        isArabic ? 'قيد التنفيذ' : 'In progress',
      DriverTripLifecycleStatus.completed => isArabic ? 'مكتملة' : 'Completed',
      DriverTripLifecycleStatus.cancelledByRider =>
        isArabic ? 'ملغاة' : 'Cancelled',
      DriverTripLifecycleStatus.cancelledByDriver =>
        isArabic ? 'ملغاة' : 'Cancelled',
      DriverTripLifecycleStatus.cancelledByAdmin =>
        isArabic ? 'ملغاة' : 'Cancelled',
      DriverTripLifecycleStatus.failed => isArabic ? 'فشلت' : 'Failed',
    };

String _relativeDayLabel(DateTime value, {required bool isArabic}) {
  final date = value.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  if (day == today) return isArabic ? 'اليوم' : 'Today';
  if (day == today.subtract(const Duration(days: 1))) {
    return isArabic ? 'أمس' : 'Yesterday';
  }
  return _formatLocalizedDayMonth(date, isArabic: isArabic);
}
