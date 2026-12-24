import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/rider_trip_location.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/driver_tracking_providers.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/widgets/google_canonical_driver_map.dart';
import 'package:ridex/features/driver_flow/presentation/providers/canonical_driver_presentation_controller.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_completion_interaction_provider.dart';
import 'package:ridex/features/driver_flow/presentation/providers/staging_driver_trip_runtime.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_active_trip_restoration_provider.dart';
import 'package:ridex/features/driver_flow/presentation/widgets/canonical_driver_reference_panel.dart';
import 'package:ridex/features/trips/presentation/widgets/driver_cash_completion_panel.dart';
import 'package:ridex/features/driver_flow/presentation/widgets/driver_completion_handoff_panel.dart';

/// No route parameter, mock Trip, version or financial authority enters here.
/// The existing session-scoped composition discovers canonical backend context.
class DriverCanonicalTripScreen extends ConsumerStatefulWidget {
  const DriverCanonicalTripScreen({super.key});

  @override
  ConsumerState<DriverCanonicalTripScreen> createState() =>
      _DriverCanonicalTripState();
}

class _DriverCanonicalTripState extends ConsumerState<DriverCanonicalTripScreen>
    with WidgetsBindingObserver {
  StagingDriverTripRuntime? _runtime;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _runtime?.invalidate();
      ref
          .read(driverCompletionInteractionControllerProvider)
          ?.invalidateInteraction();
    } else if (mounted) {
      ref.invalidate(driverActiveTripRestorationProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _runtime?.invalidate(deferNotification: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final restoration = ref.watch(driverActiveTripRestorationProvider);
    final enabled = ref.watch(driverCashRuntimeEnabledProvider);
    final interaction = enabled
        ? ref.watch(driverCompletionInteractionControllerProvider)
        : null;
    final runtime =
        enabled ? ref.watch(stagingDriverTripRuntimeProvider) : null;
    _runtime = runtime;
    if (ModalRoute.of(context)?.isCurrent == false) {
      runtime?.invalidate(deferNotification: true);
      interaction?.invalidateInteraction(deferNotification: true);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Canonical Cash Trip')),
      body: SafeArea(
        child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Canonical active Trip restoration'),
                if (restoration != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _CanonicalDriverTripMap(controller: restoration),
                      CanonicalDriverReferencePanel(controller: restoration),
                    ],
                  )
                else
                  const Text(
                    'Driver restoration authority is not configured. Check the approved backend namespace and retry.',
                  ),
                const SizedBox(height: 24),
                if (enabled && interaction != null) ...[
                  const Text('Isolated test backend'),
                  const SizedBox(height: 12),
                  const Text(
                    'Check your active Cash Trip using backend evidence. '
                    'Reconciliation only reads existing completion records. '
                    'Trip completion does not by itself prove payment or receipt issuance.',
                  ),
                  const SizedBox(height: 24),
                  if (runtime != null) _CanonicalProgression(runtime: runtime),
                  if (runtime != null)
                    _ScopedCashCompletionPanel(runtime: runtime)
                  else
                    const DriverCashCompletionPanel(),
                  const SizedBox(height: 16),
                  const DriverCompletionHandoffPanel(),
                ]
              ],
            )),
      ),
    );
  }
}

class _CanonicalDriverTripMap extends ConsumerStatefulWidget {
  const _CanonicalDriverTripMap({required this.controller});
  final CanonicalDriverPresentationController controller;

  @override
  ConsumerState<_CanonicalDriverTripMap> createState() =>
      _CanonicalDriverTripMapState();
}

class _CanonicalDriverTripMapState
    extends ConsumerState<_CanonicalDriverTripMap> {
  bool _permissionRequestRunning = false;
  String? _sharingMessage;

  Future<void> _startSharing() async {
    if (_permissionRequestRunning) return;
    setState(() {
      _permissionRequestRunning = true;
      _sharingMessage = null;
    });
    final location =
        await ref.read(locationRepositoryProvider).requestPermissionAndLocate();
    if (!mounted) return;
    setState(() => _permissionRequestRunning = false);
    if (location.permission != LocationPermissionStatus.granted) {
      setState(() => _sharingMessage = switch (location.failure) {
            LocationFailure.permissionDenied =>
              'Location permission was denied. Allow it to start sharing.',
            LocationFailure.permissionPermanentlyDenied =>
              'Location permission is blocked. Enable it in Settings.',
            LocationFailure.serviceDisabled =>
              'Device location services are off. Turn them on and retry.',
            LocationFailure.locationNotFound =>
              'Current location was not found. Move to an open area and retry.',
            _ => 'Foreground location is unavailable. Check device settings.',
          });
      return;
    }
    await ref.read(driverTrackingControllerProvider.notifier).start();
  }

  @override
  Widget build(BuildContext context) {
    final configured =
        ref.watch(mapConfigurationProvider).valueOrNull == true &&
            ref.watch(mapPlatformSupportedProvider);
    final tracking = ref.watch(driverTrackingControllerProvider);
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final trip = widget.controller.view.trip;
        if (trip == null ||
            trip.status == DriverTripLifecycleStatus.completed ||
            trip.status == DriverTripLifecycleStatus.cancelledByRider ||
            trip.status == DriverTripLifecycleStatus.cancelledByDriver ||
            trip.status == DriverTripLifecycleStatus.cancelledByAdmin ||
            trip.status == DriverTripLifecycleStatus.failed) {
          return const SizedBox.shrink();
        }
        final saved = tracking.status == DriverTrackingStatus.sharing
            ? tracking.latestConfirmedLocation
            : null;
        RiderTripLocation? location;
        if (saved != null &&
            saved.tripId?.toLowerCase() == trip.id.toLowerCase()) {
          location = RiderTripLocation(
            tripId: trip.id,
            driverId: trip.driverId,
            sequence: saved.sequence,
            point: saved.point,
            recordedAt: saved.recordedAt,
            receivedAt: saved.receivedAt,
            headingDegrees: saved.headingDegrees,
            speedMetersPerSecond: saved.speedMetersPerSecond,
          );
        }
        final request = RouteRequest(
          origin: trip.pickupPoint,
          destination: trip.destinationPoint,
          intermediatePoints: [for (final stop in trip.stops) stop.point],
        );
        final firstUnreached = trip.stops.indexWhere((stop) => !stop.reached);
        return Consumer(
          builder: (context, ref, _) {
            final route =
                ref.watch(canonicalTripRouteProvider(request)).valueOrNull;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GoogleCanonicalDriverMap(
                  key: ValueKey('driver-trip-map-${trip.id}'),
                  configured: configured,
                  location: location,
                  waypoints: [
                    CanonicalTripMapWaypoint(
                        id: 'pickup',
                        title: 'Pickup',
                        point: trip.pickupPoint,
                        reached: true),
                    for (var i = 0; i < trip.stops.length; i++)
                      CanonicalTripMapWaypoint(
                        id: 'stop-${i + 1}',
                        title:
                            'Stop ${i + 1}${trip.stops[i].label == null ? '' : ': ${trip.stops[i].label}'}',
                        point: trip.stops[i].point,
                        reached: trip.stops[i].reached,
                        isNext: i == firstUnreached,
                      ),
                    CanonicalTripMapWaypoint(
                      id: 'destination',
                      title: 'Destination',
                      point: trip.destinationPoint,
                      isNext: firstUnreached < 0,
                    ),
                  ],
                  routeGeometry: route?.geometry ?? const [],
                ),
                const SizedBox(height: 8),
                if (tracking.status == DriverTrackingStatus.sharing)
                  OutlinedButton(
                    onPressed: () => ref
                        .read(driverTrackingControllerProvider.notifier)
                        .stop(),
                    child: const Text('Stop sharing live location'),
                  )
                else
                  OutlinedButton(
                    onPressed: _permissionRequestRunning ? null : _startSharing,
                    child: Text(_permissionRequestRunning
                        ? 'Checking location permission...'
                        : 'Share my live location'),
                  ),
                if (_sharingMessage != null) Text(_sharingMessage!),
                if (tracking.status == DriverTrackingStatus.unavailable)
                  const Text(
                      'Live location is unavailable. Check permission, GPS and network, then retry.'),
                const SizedBox(height: 16),
              ],
            );
          },
        );
      },
    );
  }
}

class _ScopedCashCompletionPanel extends StatelessWidget {
  const _ScopedCashCompletionPanel({required this.runtime});

  final StagingDriverTripRuntime runtime;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: runtime.progression,
        builder: (context, _) => DriverCashCompletionPanel(
          tripId: runtime.progression.trip?.id,
        ),
      );
}

class _CanonicalProgression extends StatelessWidget {
  const _CanonicalProgression({required this.runtime});
  final StagingDriverTripRuntime runtime;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: runtime.connected,
        builder: (context, connected, _) => ListenableBuilder(
          listenable: runtime.progression,
          builder: (context, _) {
            final progression = runtime.progression;
            final trip = progression.trip;
            final label = switch (progression.nextStatus) {
              DriverTripLifecycleStatus.driverArriving => 'Head to pickup',
              DriverTripLifecycleStatus.driverArrived => 'Mark arrived',
              DriverTripLifecycleStatus.inProgress => 'Start trip',
              _ => null,
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!connected)
                  const Text('Trip connection unavailable. Reopen to retry.')
                else if (progression.unverified)
                  const Text('Trip action unverified. Check the Trip status.')
                else if (trip == null)
                  const Text('No verified active Cash Trip.')
                else ...[
                  Text('Trip ID: ${trip.id}'),
                  Text('Trip status: ${trip.status.backendValue}'),
                ],
                if (label != null)
                  FilledButton(
                    onPressed:
                        progression.canAdvance ? progression.advance : null,
                    child: Text(label),
                  ),
                TextButton(
                  onPressed:
                      progression.canRefresh ? progression.refresh : null,
                  child: const Text('Check assigned Trip'),
                ),
                const Divider(),
              ],
            );
          },
        ),
      );
}
