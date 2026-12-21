import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/history/history_page_size.dart';
import 'package:ridex/features/history/presentation/providers/driver_trip_history_provider.dart';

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
          !identical(ref.read(sessionControllerProvider), owner)) {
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
      return const _DriverHistoryShell(
        child: Center(child: Text('Sign in as the owning Driver to continue.')),
      );
    }
    if (repository == null) {
      return const _DriverHistoryShell(
        child: Center(child: Text('Trip history could not be verified.')),
      );
    }
    if (_owner != null && !identical(_owner, owner)) {
      return const _DriverHistoryShell(
        child: Center(child: Text('Refreshing Driver history.')),
      );
    }
    return _DriverHistoryShell(
      child: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _failed && _trips.isEmpty
              ? _RetryMessage(
                  message: 'Driver trips could not be verified.',
                  onRetry: _loading ? null : () => _load(reset: true),
                )
              : _trips.isEmpty
                  ? const Center(child: Text('No trips found.'))
                  : ListView.builder(
                      itemCount:
                          _trips.length + (_cursor != null || _failed ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == _trips.length) {
                          return Center(
                            child: TextButton(
                              onPressed:
                                  _loading ? null : () => _load(reset: false),
                              child: Text(_failed ? 'Retry' : 'Load more'),
                            ),
                          );
                        }
                        final trip = _trips[index];
                        return ListTile(
                          key: ValueKey('driver-history-${trip.tripId}'),
                          title: Text(_statusLabel(trip.status)),
                          subtitle: Text(
                            '${trip.pickup.displayValue} → '
                            '${trip.destination.displayValue}'
                            '${trip.currentFareFils == null ? '' : '\nTrip fare: ${_formatFare(trip.currentFareFils!)} JOD'}'
                            '${trip.paymentMethod == null ? '' : ' · ${_paymentLabel(trip.paymentMethod!)}'}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Text(_dateLabel(trip.createdAt)),
                          onTap: () => context.push('/history/${trip.tripId}'),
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

  Future<void> _load() async {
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
        _failed = trip == null;
      });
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
        title: 'Trip details',
        backToHistory: true,
        child: const Center(child: Text('Trip access could not be verified.')),
      );
    }
    if (_owner != null && !identical(_owner, owner)) {
      return const _DriverHistoryShell(
        title: 'Trip details',
        backToHistory: true,
        child: Center(child: Text('Refreshing Trip details.')),
      );
    }
    return _DriverHistoryShell(
      title: 'Trip details',
      backToHistory: true,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed || _trip == null
              ? _RetryMessage(
                  message:
                      'Trip details could not be verified for this account.',
                  onRetry: _loading ? null : _load,
                )
              : _DriverTripDetailContent(trip: _trip!),
    );
  }
}

class _DriverTripDetailContent extends StatelessWidget {
  const _DriverTripDetailContent({required this.trip});
  final DriverTripHistoryTrip trip;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Trip ID: ${trip.tripId}'),
          Text('Trip status: ${_statusLabel(trip.status)}'),
          const SizedBox(height: 12),
          Text('Created: ${_dateLabel(trip.createdAt)}'),
          if (trip.paymentMethod != null) ...[
            const SizedBox(height: 12),
            Text('Payment method: ${_paymentLabel(trip.paymentMethod!)}'),
          ],
          if (trip.lockedFareFils != null) ...[
            const SizedBox(height: 12),
            Text('Locked Trip fare: ${_formatFare(trip.lockedFareFils!)} JOD'),
          ],
          if (trip.currentFareFils != null &&
              trip.currentFareFils != trip.lockedFareFils) ...[
            const SizedBox(height: 8),
            Text('Final Trip fare: ${_formatFare(trip.currentFareFils!)} JOD'),
          ],
          if (trip.currentFareFils != null &&
              trip.status == DriverTripLifecycleStatus.completed) ...[
            const SizedBox(height: 8),
            const Text('Trip fare is not a Driver payout.'),
          ],
          const SizedBox(height: 8),
          const Text(
              'Cash settlement and receipt details are unavailable to Drivers.'),
          const SizedBox(height: 24),
          const Text('Pickup'),
          SelectableText(trip.pickup.displayValue),
          if (trip.stops.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Text('Stops'),
            for (final stop in trip.stops) ...[
              const SizedBox(height: 8),
              Text('Stop ${stop.sequence}'),
              SelectableText(stop.location.displayValue),
            ],
          ],
          const SizedBox(height: 24),
          const Text('Destination'),
          SelectableText(trip.destination.displayValue),
        ],
      );
}

class _DriverHistoryShell extends StatelessWidget {
  const _DriverHistoryShell({
    required this.child,
    this.title = 'Trip history',
    this.backToHistory = false,
  });
  final Widget child;
  final String title;
  final bool backToHistory;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(title),
          leading: IconButton(
            tooltip: backToHistory ? 'Trip history' : 'Driver home',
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
              TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      );
}

String _statusLabel(DriverTripLifecycleStatus status) => switch (status) {
      DriverTripLifecycleStatus.accepted => 'Accepted',
      DriverTripLifecycleStatus.driverArriving => 'Driver arriving',
      DriverTripLifecycleStatus.driverArrived => 'Driver arrived',
      DriverTripLifecycleStatus.inProgress => 'In progress',
      DriverTripLifecycleStatus.completed => 'Completed',
      DriverTripLifecycleStatus.cancelledByRider => 'Cancelled by Rider',
      DriverTripLifecycleStatus.cancelledByDriver => 'Cancelled by Driver',
      DriverTripLifecycleStatus.cancelledByAdmin => 'Cancelled by Admin',
      DriverTripLifecycleStatus.failed => 'Failed',
    };

String _dateLabel(DateTime date) {
  final local = date.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day';
}

String _paymentLabel(PaymentMethod method) => switch (method) {
      PaymentMethod.cash => 'Cash',
      PaymentMethod.card => 'Card',
    };

String _formatFare(int fils) => (fils / 1000).toStringAsFixed(3);
