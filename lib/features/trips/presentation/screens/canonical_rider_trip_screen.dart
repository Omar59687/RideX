import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/rider_trip_cancellation.dart';
import 'package:ridex/core/models/rider_trip_lifecycle_state.dart';
import 'package:ridex/core/models/rider_trip_location.dart';
import 'package:ridex/core/models/rider_assigned_trip.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/trip_realtime_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_dialog.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/google_canonical_driver_map.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';

/// Cash-only canonical Rider Trip surface. Neither the route locators nor
/// Realtime payloads authorize display; the lifecycle controller rereads RLS.
class CanonicalRiderTripScreen extends ConsumerStatefulWidget {
  const CanonicalRiderTripScreen({
    super.key,
    required this.tripId,
    required this.bookingRequestId,
    this.restored = false,
  });

  final String tripId;
  final String bookingRequestId;
  final bool restored;

  @override
  ConsumerState<CanonicalRiderTripScreen> createState() =>
      _CanonicalRiderTripScreenState();
}

class _CanonicalRiderTripScreenState
    extends ConsumerState<CanonicalRiderTripScreen>
    with WidgetsBindingObserver {
  Stream<RiderTripLocationUpdate>? _locationStream;
  String? _locationStreamKey;
  Timer? _pollTimer;
  bool _foreground = true;
  int _foregroundEpoch = 0;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) async {
      if (!_foreground ||
          _polling ||
          !mounted ||
          !isCanonicalTripId(widget.tripId) ||
          !isCanonicalTripId(widget.bookingRequestId)) {
        return;
      }
      final request = RiderTripLifecycleRequest(
        tripId: widget.tripId,
        bookingRequestId: widget.bookingRequestId,
      );
      if (ref
              .read(riderTripLifecycleControllerProvider(request))
              .trip
              ?.isTerminal ==
          true) {
        return;
      }
      _polling = true;
      try {
        await ref
            .read(riderTripLifecycleControllerProvider(request).notifier)
            .refreshCanonically();
      } finally {
        _polling = false;
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.resumed) {
      // A backgrounded app may never build the paused state, leaving the old
      // stream key in place. Force a fresh canonical location watch on resume
      // so a closed or expired stream cannot become permanent.
      _foregroundEpoch++;
      _locationStream = null;
      _locationStreamKey = null;
    }
    setState(() => _foreground = state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _cancelling = false;
  bool _rechecking = false;

  @override
  Widget build(BuildContext context) {
    if (!isCanonicalTripId(widget.tripId) ||
        !isCanonicalTripId(widget.bookingRequestId)) {
      return AppScaffold(
        title: 'Trip tracking',
        body: const Center(child: Text('Trip could not be verified.')),
      );
    }
    final request = RiderTripLifecycleRequest(
      tripId: widget.tripId,
      bookingRequestId: widget.bookingRequestId,
    );
    final state = ref.watch(riderTripLifecycleControllerProvider(request));
    final adapter = ref.watch(riderTripLocationAdapterProvider);
    final session = ref.watch(sessionControllerProvider);
    final mapConfigured =
        ref.watch(mapConfigurationProvider).valueOrNull == true &&
            ref.watch(mapPlatformSupportedProvider);
    final streamKey = _foreground &&
            state.phase == RiderTripLifecyclePhase.verified &&
            state.trip != null &&
            adapter != null &&
            state.trip!.riderId.toLowerCase() == session.user?.id.toLowerCase()
        ? '$_foregroundEpoch:${widget.tripId}:${state.trip!.driver.driverId}:${identityHashCode(adapter)}:${identityHashCode(session)}'
        : null;
    if (streamKey != _locationStreamKey) {
      _locationStreamKey = streamKey;
      _locationStream = streamKey == null || adapter == null
          ? null
          : adapter.watchTrip(
              widget.tripId,
              pollInterval: const Duration(seconds: 10),
              isForeground: () => mounted && _foreground,
            );
    }

    final trip = state.trip;
    return AppScaffold(
      title: 'Trip tracking',
      body: ListView(
        children: [
          const SizedBox(height: AppSpacing.lg),
          if (widget.restored)
            const Text('Recovered active Trip',
                key: ValueKey('recovered-trip-label')),
          Text(_lifecycleCopy(state)),
          if (state.phase == RiderTripLifecyclePhase.stale ||
              state.phase == RiderTripLifecyclePhase.unavailable)
            AppButton(
              label:
                  _rechecking ? 'Checking Trip status...' : 'Check Trip status',
              onPressed: _rechecking ? null : () => _recheck(request),
            ),
          if (trip != null && state.isVerified) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Trip ID: ${trip.tripId}',
              key: ValueKey('canonical-trip-verified-${trip.tripId}'),
            ),
            Text('Trip status: ${trip.status.backendValue}'),
            Text('Cash booking: ${trip.bookingRequestId}'),
            Text('Trip version: ${trip.version}'),
            if (trip.status == DriverTripLifecycleStatus.accepted ||
                trip.status == DriverTripLifecycleStatus.driverArriving ||
                trip.status == DriverTripLifecycleStatus.driverArrived)
              const Text('Meet at pickup'),
            if (trip.status == DriverTripLifecycleStatus.driverArriving) ...[
              const SizedBox(height: AppSpacing.sm),
              const Text('Arrival ETA'),
              const Text('Calculating'),
            ],
            _TripRouteSummary(trip: trip),
            if (!trip.isTerminal) ...[
              const SizedBox(height: AppSpacing.sm),
              _CanonicalRiderTripMap(
                trip: trip,
                riderId: session.user?.id,
                configured: mapConfigured,
                locationStream: _locationStream,
                mapKey: 'rider:${trip.tripId}:${trip.driver.driverId}',
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            if (trip.status == DriverTripLifecycleStatus.accepted ||
                trip.status == DriverTripLifecycleStatus.driverArriving ||
                trip.status == DriverTripLifecycleStatus.driverArrived)
              AppButton(
                key: const ValueKey('canonical-trip-cancel'),
                label: _cancelling ? 'Cancelling trip' : 'Cancel trip',
                destructive: true,
                onPressed:
                    _cancelling ? null : () => _cancel(request, trip.version),
              ),
            if (trip.status == DriverTripLifecycleStatus.completed) ...[
              AppButton(
                key: const ValueKey('canonical-trip-history-receipt'),
                label: 'View Trip and receipt',
                variant: AppButtonVariant.secondary,
                onPressed: () => context.push('/history/${trip.tripId}'),
              ),
              AppButton(
                key: const ValueKey('canonical-trip-rate-driver'),
                label: 'Rate driver',
                onPressed: () => context.push(
                  '/rider/rating/${Uri.encodeComponent(trip.tripId)}',
                ),
              ),
            ],
          ],
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: 'Return to Rider home',
            variant: AppButtonVariant.secondary,
            onPressed: () => context.go('/rider/home'),
          ),
        ],
      ),
    );
  }

  Future<void> _recheck(RiderTripLifecycleRequest request) async {
    if (_rechecking) return;
    setState(() => _rechecking = true);
    try {
      await ref
          .read(riderTripLifecycleControllerProvider(request).notifier)
          .refreshCanonically();
    } finally {
      if (mounted) setState(() => _rechecking = false);
    }
  }

  Future<void> _cancel(RiderTripLifecycleRequest request, int version) async {
    final confirmed = await showAppDialog(
      context: context,
      title: 'Cancel this trip?',
      message:
          'The assigned Trip will be cancelled through its canonical operation.',
      icon: Icons.warning_amber_rounded,
      confirmLabel: 'Cancel trip',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    final tripId = widget.tripId;
    setState(() => _cancelling = true);
    final repository = ref.read(riderTripCancellationRepositoryProvider);
    final result = repository == null
        ? const RiderTripCancellationUnknown()
        : await repository.cancelTrip(
            tripId: tripId,
            expectedVersion: version,
            reasonCode: 'Changed my mind',
          );
    if (!mounted) return;
    setState(() => _cancelling = false);
    // Always reconcile canonical state after the RPC, including unknown races.
    ref.invalidate(riderTripLifecycleControllerProvider(request));
    if (result is RiderTripCancellationAccepted) {
      setState(() => _locationStream = null);
    }
  }
}

class _CanonicalRiderTripMap extends ConsumerWidget {
  const _CanonicalRiderTripMap({
    required this.trip,
    required this.riderId,
    required this.configured,
    required this.locationStream,
    required this.mapKey,
  });

  final RiderAssignedTrip trip;
  final String? riderId;
  final bool configured;
  final Stream<RiderTripLocationUpdate>? locationStream;
  final String mapKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = RouteRequest(
      origin: trip.pickup.point,
      destination: trip.destination.point,
      intermediatePoints: [for (final stop in trip.stops) stop.point],
    );
    final route = ref.watch(canonicalTripRouteProvider(request)).valueOrNull;
    final firstUnreached = trip.stops.indexWhere((stop) => !stop.reached);
    final waypoints = <CanonicalTripMapWaypoint>[
      CanonicalTripMapWaypoint(
        id: 'pickup',
        title: 'Pickup',
        point: trip.pickup.point,
        reached: true,
      ),
      for (var index = 0; index < trip.stops.length; index++)
        CanonicalTripMapWaypoint(
          id: 'stop-${index + 1}',
          title:
              'Stop ${index + 1}${trip.stops[index].label == null ? '' : ': ${trip.stops[index].label}'}',
          point: trip.stops[index].point,
          reached: trip.stops[index].reached,
          isNext: index == firstUnreached,
        ),
      CanonicalTripMapWaypoint(
        id: 'destination',
        title: 'Destination',
        point: trip.destination.point,
        isNext: firstUnreached < 0,
      ),
    ];

    Widget map(RiderTripLocation? location) {
      final authorized = _authorizedLocation(location);
      final child = GoogleCanonicalDriverMap(
        key: ValueKey(mapKey),
        configured: configured,
        location: authorized,
        waypoints: waypoints,
        routeGeometry: route?.geometry ?? const [],
      );
      if (authorized == null) return child;
      return KeyedSubtree(
        key: ValueKey(
          'verified-driver-map-${trip.tripId}-${trip.driver.driverId}',
        ),
        child: child,
      );
    }

    if (locationStream == null) return map(null);
    return StreamBuilder<RiderTripLocationUpdate>(
      key: ValueKey('driver-location-$mapKey'),
      stream: locationStream,
      builder: (context, snapshot) => map(
        snapshot.hasError || snapshot.data is! RiderTripLocationSnapshot
            ? null
            : (snapshot.data as RiderTripLocationSnapshot).location,
      ),
    );
  }

  RiderTripLocation? _authorizedLocation(RiderTripLocation? location) {
    if (location == null ||
        location.tripId.toLowerCase() != trip.tripId.toLowerCase() ||
        location.driverId.toLowerCase() != trip.driver.driverId.toLowerCase() ||
        riderId == null ||
        trip.riderId.toLowerCase() != riderId!.toLowerCase()) {
      return null;
    }
    return location;
  }
}

class _TripRouteSummary extends StatelessWidget {
  const _TripRouteSummary({required this.trip});
  final RiderAssignedTrip trip;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Pickup: ${_placeText(trip.pickup)}'),
          for (var index = 0; index < trip.stops.length; index++)
            _stopLine(trip.stops[index], index),
          Text('Destination: ${_placeText(trip.destination)}'),
        ],
      );

  Widget _stopLine(RiderTripPlace stop, int index) => Text(
        'Stop ${stop.sequence ?? index + 1}: ${_placeText(stop)}'
        '${stop.reached ? ' · reached' : ' · next'}',
      );

  String _placeText(RiderTripPlace place) =>
      place.label ??
      '${place.point.latitude.toStringAsFixed(5)}, '
          '${place.point.longitude.toStringAsFixed(5)}';
}

String _lifecycleCopy(RiderTripLifecycleState state) => switch (state.phase) {
      RiderTripLifecyclePhase.loading => 'Verifying your assigned Trip.',
      RiderTripLifecyclePhase.verified => 'Trip state is canonically verified.',
      RiderTripLifecyclePhase.stale =>
        'Trip state is being rechecked. Location is withheld.',
      RiderTripLifecyclePhase.unavailable =>
        'This Trip is unavailable or could not be authorized.',
      RiderTripLifecyclePhase.terminal =>
        'This Trip has ended. Driver location is cleared.',
    };
