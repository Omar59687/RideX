import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/payment_method.dart';

import 'package:ridex/features/driver_finance/driver_finance_providers.dart';
import 'package:ridex/features/driver_finance/driver_finance_widgets.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/history/history_page_size.dart';
import 'package:ridex/features/history/presentation/providers/driver_trip_history_provider.dart';

enum _HistoryFilter { all, completed, cancelled }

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
              DriverTripHistoryFailure.invalidResponse);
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

    if (owner.role != RideRole.driver || owner.user?.isBlocked != false) {
      return _DriverHistoryShell(
        child: Center(
            child: Text(driverText(
                context,
                'Sign in as the owning Driver to continue.',
                'سجّل الدخول بالحساب السائق لعرض الرحلات.'))),
      );
    }
    if (repository == null) {
      return _DriverHistoryShell(
        child: Center(
            child: Text(driverText(
                context,
                'Trip history could not be verified.',
                'تعذر التحقق من سجل الرحلات.'))),
      );
    }
    if (_owner != null && !identical(_owner, owner)) {
      return _DriverHistoryShell(
        child: Center(
            child: Text(driverText(context, 'Refreshing Driver history.',
                'جارٍ تحديث سجل السائق.'))),
      );
    }
    final filtered = _trips
        .where((trip) => switch (_filter) {
              _HistoryFilter.all => true,
              _HistoryFilter.completed =>
                trip.status == DriverTripLifecycleStatus.completed,
              _HistoryFilter.cancelled => switch (trip.status) {
                  DriverTripLifecycleStatus.cancelledByRider ||
                  DriverTripLifecycleStatus.cancelledByDriver ||
                  DriverTripLifecycleStatus.cancelledByAdmin =>
                    true,
                  _ => false,
                },
            })
        .toList(growable: false);
    String filterLabel(_HistoryFilter filter) => switch (filter) {
          _HistoryFilter.all => driverText(context, 'All', 'الكل'),
          _HistoryFilter.completed =>
            driverText(context, 'Completed', 'مكتملة'),
          _HistoryFilter.cancelled => driverText(context, 'Cancelled', 'ملغاة'),
        };
    return _DriverHistoryShell(
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        itemCount: filtered.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(driverText(
                      context, 'Your driving history.', 'سجل رحلاتك كسائق.')),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final filter in _HistoryFilter.values)
                        ChoiceChip(
                          label: Text(filterLabel(filter)),
                          selected: _filter == filter,
                          onSelected: (_) => setState(() => _filter = filter),
                        ),
                    ],
                  ),
                ],
              ),
            );
          }
          if (index == filtered.length + 1) {
            return Column(
              children: [
                if (_loading || !_loaded) const LinearProgressIndicator(),
                if (_failed)
                  Text(driverText(
                      context,
                      'Driver trips could not be verified.',
                      'تعذر التحقق من رحلات السائق.')),
                if (_loaded && !_loading && !_failed && filtered.isEmpty)
                  Text(_cursor == null
                      ? driverText(context, 'No trips found.', 'لا توجد رحلات.')
                      : driverText(
                          context,
                          'No matching trips on loaded pages.',
                          'لا توجد رحلات مطابقة في الصفحات المحملة.')),
                if (_cursor != null || _failed)
                  TextButton(
                    onPressed:
                        _loading ? null : () => _load(reset: _trips.isEmpty),
                    child: Text(_failed
                        ? driverText(context, 'Retry', 'إعادة المحاولة')
                        : driverText(context, 'Load more', 'تحميل المزيد')),
                  ),
              ],
            );
          }
          final trip = filtered[index - 1];
          final date = _jordan(trip.createdAt);
          final previous =
              index > 1 ? _jordan(filtered[index - 2].createdAt) : null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (previous == null || !DateUtils.isSameDay(date, previous))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8, top: 8),
                  child: Text(
                      MaterialLocalizations.of(context).formatShortDate(date)),
                ),
              _DriverHistoryCard(
                  key: ValueKey('driver-history-${trip.tripId}'), trip: trip),
            ],
          );
        },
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

    if (owner.role != RideRole.driver || owner.user?.isBlocked != false) {
      return _DriverHistoryShell(
        title: driverText(context, 'Trip details', 'تفاصيل الرحلة'),
        backToHistory: true,
        child: Center(
            child: Text(driverText(
                context,
                'Trip access could not be verified.',
                'تعذر التحقق من صلاحية عرض الرحلة.'))),
      );
    }
    if (_owner != null && !identical(_owner, owner)) {
      return _DriverHistoryShell(
        title: driverText(context, 'Trip details', 'تفاصيل الرحلة'),
        backToHistory: true,
        child: Center(
            child: Text(driverText(context, 'Refreshing Trip details.',
                'جارٍ تحديث تفاصيل الرحلة.'))),
      );
    }
    return _DriverHistoryShell(
      title: driverText(context, 'Trip details', 'تفاصيل الرحلة'),
      backToHistory: true,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed || _trip == null
              ? _RetryMessage(
                  message: driverText(
                      context,
                      'Trip details could not be verified for this account.',
                      'تعذر التحقق من تفاصيل الرحلة لهذا الحساب.'),
                  onRetry: _loading ? null : _load,
                )
              : _DriverTripDetailContent(trip: _trip!),
    );
  }
}

class _DriverTripDetailContent extends ConsumerWidget {
  const _DriverTripDetailContent({required this.trip});
  final DriverTripHistoryTrip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipt = trip.status == DriverTripLifecycleStatus.completed
        ? ref.watch(driverCashReceiptProvider(trip.tripId))
        : null;
    final evidence = receipt?.isLoading == false ? receipt?.valueOrNull : null;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        DriverFinanceCard(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                '${driverText(context, 'Trip status', 'حالة الرحلة')}: ${driverTripStatus(context, trip.status)}'),
            Text(_dateLabel(trip.createdAt)),
            if (trip.paymentMethod case final method?)
              Text(
                'Payment method: ${method == PaymentMethod.cash ? 'Cash' : 'Card'}',
              ),
            if (trip.paymentMethod == PaymentMethod.cash)
              Text(
                'Cash settlement and receipt details are unavailable to Drivers.',
              ),
            if (trip.lockedFareFils != null)
              Text(
                'Locked Trip fare: ${driverCashLabel(context, trip.lockedFareFils!)}',
              ),
            if (trip.currentFareFils != null)
              Text(
                'Final Trip fare: ${driverCashLabel(context, trip.currentFareFils!)}',
              ),
            if (trip.cashFareFils != null)
              Text(driverText(
                context,
                'Trip fare is not a Driver payout.',
                'أجرة الرحلة ليست مستحقات السائق.',
              )),
            const SizedBox(height: 12),
            Text(driverText(context, 'Pickup', 'نقطة الانطلاق')),
            SelectableText(trip.pickup.displayValue),
            for (final stop in trip.stops)
              ListTile(
                title: Text(
                    '${driverText(context, 'Stop', 'محطة')} ${stop.sequence}'),
                subtitle: Text(stop.location.displayValue),
              ),
            const SizedBox(height: 12),
            Text(driverText(context, 'Destination', 'الوجهة')),
            SelectableText(trip.destination.displayValue),
          ],
        )),
        TextButton(
          onPressed: () => context.push(Uri(
              path: '/driver/support',
              queryParameters: {'trip': trip.tripId}).toString()),
          child: Text(driverText(context, 'Get help with this ride',
              'احصل على مساعدة بشأن هذه الرحلة')),
        ),
        if (receipt != null)
          DriverFinanceCard(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (receipt.isLoading)
                const LinearProgressIndicator()
              else if (evidence != null) ...[
                Text(driverText(context, 'Verified receipt', 'الإيصال المؤكد')),
                SelectableText(evidence.number),
                Text(driverCashLabel(context, evidence.amountFils)),
              ] else
                Text(driverText(
                    context,
                    'Cash receipt unavailable or unverified',
                    'الإيصال النقدي غير متاح أو غير مؤكد')),
              TextButton(
                onPressed: receipt.isLoading
                    ? null
                    : () =>
                        ref.invalidate(driverCashReceiptProvider(trip.tripId)),
                child: Text(
                    driverText(context, 'Check receipt', 'تحقق من الإيصال')),
              ),
            ],
          )),
      ],
    );
  }
}

class _DriverHistoryShell extends StatelessWidget {
  const _DriverHistoryShell({
    required this.child,
    this.title,
    this.backToHistory = false,
  });
  final Widget child;
  final String? title;
  final bool backToHistory;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: HeritageHomePalette.of(context).bg,
        bottomNavigationBar:
            backToHistory ? null : const DriverFinanceNavigation(index: 2),
        appBar: AppBar(
          title: Text(title ?? driverText(context, 'Activity', 'النشاط')),
          leading: IconButton(
            tooltip: backToHistory
                ? driverText(context, 'Trip history', 'سجل الرحلات')
                : driverText(context, 'Driver home', 'صفحة السائق'),
            icon: const Icon(Icons.arrow_back),
            onPressed: () =>
                context.go(backToHistory ? '/history' : '/driver/home'),
          ),
        ),
        body: SafeArea(child: child),
      );
}

class _RetryMessage extends StatelessWidget {
  const _RetryMessage({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            if (onRetry != null)
              TextButton(
                  onPressed: onRetry,
                  child: Text(driverText(context, 'Retry', 'إعادة المحاولة'))),
          ],
        ),
      );
}

class _DriverHistoryCard extends ConsumerWidget {
  const _DriverHistoryCard({required this.trip, super.key});
  final DriverTripHistoryTrip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipt = trip.status == DriverTripLifecycleStatus.completed
        ? ref.watch(driverCashReceiptProvider(trip.tripId))
        : null;
    final evidence = receipt?.isLoading == false ? receipt?.valueOrNull : null;
    final palette = HeritageHomePalette.of(context);
    return DriverFinanceCard(
      onTap: () => context.push('/history/${trip.tripId}'),
      child: Row(
        children: [
          CircleAvatar(
              backgroundColor: palette.chipBg,
              foregroundColor: palette.iris,
              child: const Icon(Icons.directions_car_outlined)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trip.destination.displayValue,
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              Text(trip.pickup.displayValue,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(driverTripStatus(context, trip.status),
                  style: TextStyle(
                    color: trip.status == DriverTripLifecycleStatus.completed
                        ? palette.aqua
                        : palette.secondary,
                  )),
              if (trip.paymentMethod case final method?)
                Text(method == PaymentMethod.cash ? 'Cash' : 'Card'),
            ],
          )),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (trip.cashFareFils case final fare?)
                Text('Trip fare: ${driverCashLabel(context, fare)}'),
              Text(evidence == null
                  ? '—'
                  : driverCashLabel(context, evidence.amountFils)),
              Text(MaterialLocalizations.of(context).formatTimeOfDay(
                  TimeOfDay.fromDateTime(_jordan(trip.createdAt)))),
            ],
          ),
        ],
      ),
    );
  }
}

DateTime _jordan(DateTime date) =>
    date.toUtc().add(DriverEarningsWindow.jordanOffset);

String _dateLabel(DateTime date) {
  final local = _jordan(date);
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day';
}
