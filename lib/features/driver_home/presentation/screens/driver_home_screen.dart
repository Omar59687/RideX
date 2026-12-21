import 'dart:async';
import 'package:ridex/features/driver_flow/presentation/providers/controlled_driver_runtime.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_colors.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/driver_location/driver_tracking_connection.dart';
import 'package:ridex/features/driver_home/presentation/providers/canonical_home_availability.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_active_trip_restoration_provider.dart';
import 'package:ridex/features/driver_flow/presentation/providers/canonical_driver_presentation_controller.dart';
import 'package:ridex/features/driver_flow/presentation/providers/production_driver_offer_runtime_provider.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/driver_tracking_providers.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/errors/driver_location_exception.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';
import 'package:ridex/core/widgets/ride_current_location_map.dart';
import 'package:ridex/core/widgets/status_chip.dart';

class DriverHomeScreen extends ConsumerStatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  ConsumerState<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends ConsumerState<DriverHomeScreen> {
  late final StreamSubscription<DriverTrackingConnectionEvent> _connection;
  late final StreamSubscription<DriverTrackingLifecycleState> _lifecycle;
  Timer? _poll;
  bool _restorationNavigationStarted = false;
  CanonicalDriverPresentationController? _offerController;
  String? _autoOpenedOfferId;
  bool _offerRouteOpen = false;

  bool _needsCanonicalTripRoute(CanonicalDriverPresentationController? owner) =>
      owner?.view.trip != null ||
      (owner?.view.terminalTrip?.status ==
              DriverTripLifecycleStatus.completed &&
          owner?.view.recoveryRequired == true);

  @override
  void initState() {
    super.initState();
    _connection =
        ref.read(driverTrackingConnectionProvider).events.listen((event) {
      if (event.status == DriverTrackingConnectionStatus.subscribed) _refresh();
    });
    _lifecycle =
        ref.read(driverTrackingLifecycleProvider).changes.listen((event) {
      _poll?.cancel();
      if (event == DriverTrackingLifecycleState.foreground) {
        _refresh();
        _startPolling();
      }
    });
    _startPolling();
  }

  // Tracking may be disconnected while sharing is off.
  void _startPolling() {
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  void _refresh() {
    if (mounted) {
      unawaited(ref.read(homeAvailabilityProvider.notifier).refresh());
    }
  }

  Future<void> _openTripFlow(String path) async {
    await context.push<void>(path);
    _refresh();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _offerController?.removeListener(_onOfferControllerChanged);
    unawaited(_connection.cancel());
    unawaited(_lifecycle.cancel());
    super.dispose();
  }

  bool _permissionRequestRunning = false;
  String? _permissionMessage;

  Future<void> _startSharing() async {
    if (_permissionRequestRunning) return;
    setState(() {
      _permissionRequestRunning = true;
      _permissionMessage = null;
    });
    final location =
        await ref.read(locationRepositoryProvider).requestPermissionAndLocate();
    if (!mounted) return;
    setState(() => _permissionRequestRunning = false);
    if (location.permission != LocationPermissionStatus.granted) {
      setState(() => _permissionMessage = _permissionFailureMessage(location));
      return;
    }
    await ref.read(driverTrackingControllerProvider.notifier).start();
  }

  String _permissionFailureMessage(CurrentLocationState location) {
    return switch (location.failure) {
      LocationFailure.permissionPermanentlyDenied =>
        'Location permission is blocked. Enable it in Settings to share your location.',
      LocationFailure.permissionDenied =>
        'Location permission was denied. Allow it to start sharing.',
      LocationFailure.serviceDisabled =>
        'Device location services are off. Turn them on and retry.',
      LocationFailure.locationNotFound =>
        'Current location was not found. Move to an open area and retry.',
      LocationFailure.gpsUnavailable =>
        'GPS is unavailable. Check device settings and retry.',
      _ =>
        'Foreground location is unavailable. Check device settings and retry.',
    };
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionControllerProvider, (previous, next) {
      if (previous?.user?.id != next.user?.id) {
        _restorationNavigationStarted = false;
        _autoOpenedOfferId = null;
      }
    });
    ref.listen(driverActiveTripRestorationProvider, (_, next) {
      if (!mounted ||
          _restorationNavigationStarted ||
          !_needsCanonicalTripRoute(next)) {
        return;
      }
      _restorationNavigationStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/driver/canonical-trip');
      });
    });
    final restoration = ref.watch(driverActiveTripRestorationProvider);
    final offerRuntime = ref.watch(driverCanonicalOfferRuntimeProvider);
    _bindOfferController(offerRuntime?.controller);
    if (_needsCanonicalTripRoute(restoration) &&
        !_restorationNavigationStarted) {
      _restorationNavigationStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/driver/canonical-trip');
      });
    }
    final availability = ref.watch(homeAvailabilityProvider);
    final ready = availability.phase == HomeAvailabilityPhase.ready;
    final online =
        ready && availability.state == DriverAvailabilityState.available;
    final label = switch (availability.state) {
      DriverAvailabilityState.available => 'Available',
      DriverAvailabilityState.offline => 'Offline',
      DriverAvailabilityState.reserved => 'Reserved',
      DriverAvailabilityState.onTrip => 'On trip',
      null => 'Unverified',
    };
    final headline = switch (availability.state) {
      DriverAvailabilityState.available => 'You are online',
      DriverAvailabilityState.offline => 'You are offline',
      DriverAvailabilityState.reserved => 'Booking reserved',
      DriverAvailabilityState.onTrip => 'Trip in progress',
      null => 'Availability',
    };
    return AppScaffold(
      title: 'Driver mode',
      bottomNavigationBar: const RideXBottomNavigation(
        currentIndex: 0,
        role: RideRole.driver,
      ),
      actions: [
        if (ref.watch(controlledDriverRuntimeEnabledProvider))
          IconButton(
              tooltip: 'Controlled Driver discovery',
              onPressed: () => _openTripFlow('/driver/canonical-discovery'),
              icon: const Icon(Icons.manage_search)),
        IconButton(
            tooltip: 'Driver workspace',
            onPressed: () => context.push('/driver/admin'),
            icon: const Icon(Icons.dashboard_outlined)),
        IconButton(
            tooltip: 'Persistent notifications',
            onPressed: () => context.push('/driver/notifications'),
            icon: const Icon(Icons.notifications_active_outlined)),
        IconButton(
            tooltip: 'Trip rating history',
            onPressed: () => context.push('/driver/ratings'),
            icon: const Icon(Icons.star_outline)),
      ],
      body: ListView(
        children: [
          const SizedBox(height: AppSpacing.md),
          if (ref.watch(driverCashRuntimeEnabledProvider)) ...[
            AppButton(
                key: const ValueKey('driver-canonical-trip-button'),
                label: 'Canonical Cash Trip (test backend)',
                variant: AppButtonVariant.secondary,
                onPressed: () => _openTripFlow('/driver/canonical-trip')),
            const SizedBox(height: AppSpacing.md),
          ],
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
                color: context.rideXTheme.brandedPanel,
                borderRadius: BorderRadius.circular(28)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                        child: Text(headline,
                            style: Theme.of(context)
                                .textTheme
                                .headlineLarge
                                ?.copyWith(
                                    color: context
                                        .rideXTheme.brandedPanelForeground))),
                    StatusChip(
                        label: label,
                        color: online ? AppColors.accent : AppColors.warning),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                const SizedBox(height: AppSpacing.md),
                TextButton.icon(
                  key: const ValueKey('driver-canonical-active-vehicle'),
                  onPressed: () => context.push('/driver/admin'),
                  icon: const Icon(Icons.directions_car_outlined),
                  label: Text(availability.vehicleId == null
                      ? 'View verified vehicle details'
                      : 'View active vehicle details'),
                  style: TextButton.styleFrom(
                    foregroundColor: context.rideXTheme.brandedPanelForeground,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: SwitchListTile.adaptive(
              value: availability.state == DriverAvailabilityState.available,
              title: const Text('Accept incoming requests'),
              subtitle: Text(availability.reason ??
                  (ready
                      ? 'Backend availability is authoritative.'
                      : 'Checking availability...')),
              onChanged: ready &&
                      availability.state != DriverAvailabilityState.reserved &&
                      availability.state != DriverAvailabilityState.onTrip
                  ? ref.read(homeAvailabilityProvider.notifier).setOnline
                  : null,
            ),
          ),
          if (availability.reason != null)
            TextButton(
              onPressed: _refresh,
              child: const Text('Check availability'),
            ),
          const SizedBox(height: AppSpacing.md),
          _DriverLocationSharingCardConsumer(
            permissionRequestRunning: _permissionRequestRunning,
            permissionMessage: _permissionMessage,
            onStart: _startSharing,
          ),
          const SizedBox(height: AppSpacing.lg),
          const RideCurrentLocationMap(
            height: 220,
            semanticLabel: 'Driver map showing current location',
          ),
          const SizedBox(height: AppSpacing.lg),
          _incomingOffersCard(offerRuntime),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
              label: 'View driver application',
              variant: AppButtonVariant.secondary,
              onPressed: () => context.push('/driver/application')),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                  child: AppButton(
                      label: 'History',
                      variant: AppButtonVariant.secondary,
                      onPressed: () => context.push('/history'))),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                  child: AppButton(
                      label: 'Profile',
                      variant: AppButtonVariant.secondary,
                      onPressed: () => context.push('/driver/profile'))),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
              label: 'Settings',
              variant: AppButtonVariant.text,
              onPressed: () => context.push('/settings')),
          const SizedBox(height: 92),
        ],
      ),
    );
  }

  void _bindOfferController(CanonicalDriverPresentationController? next) {
    if (identical(_offerController, next)) return;
    _offerController?.removeListener(_onOfferControllerChanged);
    _offerController = next;
    _offerController?.addListener(_onOfferControllerChanged);
    if (next != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_offerController, next)) {
          _onOfferControllerChanged();
        }
      });
    }
  }

  void _onOfferControllerChanged() {
    if (!mounted) return;
    final controller = _offerController;
    if (controller == null) return;
    final view = controller.view;
    final trip = view.trip;
    if (view.offer != null || trip != null) _refresh();
    if (trip != null && !_restorationNavigationStarted) {
      _restorationNavigationStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/driver/canonical-trip');
      });
      return;
    }
    final offer = view.offer;
    if (offer == null) _autoOpenedOfferId = null;
    if (offer != null &&
        view.phase == CanonicalDriverPresentationPhase.offer &&
        offer.id != _autoOpenedOfferId &&
        !_offerRouteOpen &&
        ModalRoute.of(context)?.isCurrent == true) {
      _autoOpenedOfferId = offer.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_offerRouteOpen) unawaited(_openOfferRequest());
      });
    }
    setState(() {});
  }

  Future<void> _openOfferRequest() async {
    if (_offerRouteOpen) return;
    _offerRouteOpen = true;
    await context.push<void>('/driver/request');
    if (!mounted) return;
    _offerRouteOpen = false;
    setState(() {});
  }

  Widget _incomingOffersCard(ProductionDriverOfferRuntime? runtime) {
    final view = runtime?.controller.view;
    final offerReady = view?.phase == CanonicalDriverPresentationPhase.offer &&
        view?.offer != null;
    final title = offerReady ? 'Incoming offer ready' : 'Incoming offers';
    final subtitle = offerReady
        ? 'Review the authorized route and canonical fare.'
        : runtime == null
            ? 'Offers require a verified, approved Driver session.'
            : switch (view?.phase) {
                CanonicalDriverPresentationPhase.disconnected ||
                CanonicalDriverPresentationPhase.unavailable =>
                  'Discovery is reconnecting. Actionable offers stay hidden.',
                CanonicalDriverPresentationPhase.unauthorized =>
                  'Driver authorization could not be verified.',
                _ => 'Waiting for a canonical offer while eligible and online.',
              };
    return Card(
      child: ListTile(
        leading: const Icon(Icons.inbox_outlined),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: offerReady
            ? TextButton(
                onPressed: _openOfferRequest,
                child: const Text('Review offer'),
              )
            : null,
        onTap: offerReady ? _openOfferRequest : null,
      ),
    );
  }
}

class _DriverLocationSharingCardConsumer extends ConsumerStatefulWidget {
  const _DriverLocationSharingCardConsumer({
    required this.permissionRequestRunning,
    required this.permissionMessage,
    required this.onStart,
  });

  final bool permissionRequestRunning;
  final String? permissionMessage;
  final VoidCallback onStart;

  @override
  ConsumerState<_DriverLocationSharingCardConsumer> createState() =>
      _SharingCardState();
}

class _SharingCardState
    extends ConsumerState<_DriverLocationSharingCardConsumer>
    with WidgetsBindingObserver {
  Timer? _ticker;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) _startTicker();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startTicker();
      if (mounted) setState(() {});
    } else {
      _ticker?.cancel();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracking = ref.watch(driverTrackingControllerProvider);
    return _DriverLocationSharingCard(
      state: tracking,
      permissionRequestRunning: widget.permissionRequestRunning,
      permissionMessage: widget.permissionMessage,
      onStart: widget.onStart,
      now: ref.watch(driverTrackingClockProvider)().toUtc(),
      onStop: () => ref.read(driverTrackingControllerProvider.notifier).stop(),
    );
  }
}

class _DriverLocationSharingCard extends StatelessWidget {
  const _DriverLocationSharingCard({
    required this.state,
    required this.permissionRequestRunning,
    required this.permissionMessage,
    required this.onStart,
    required this.onStop,
    required this.now,
  });

  final DriverTrackingState state;
  final bool permissionRequestRunning;
  final String? permissionMessage;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final isActive = state.status == DriverTrackingStatus.sharing ||
        state.status == DriverTrackingStatus.starting;
    final canStop = isActive || state.status == DriverTrackingStatus.paused;
    final status = switch (state.status) {
      DriverTrackingStatus.stopped => 'Stopped',
      DriverTrackingStatus.paused => 'Paused',
      DriverTrackingStatus.starting => 'Starting',
      DriverTrackingStatus.sharing =>
        state.hasMatchingQualityAt(now) ? 'Sharing' : _qualityLabel,
      DriverTrackingStatus.unavailable => 'UNAVAILABLE',
    };
    return Card(
      key: const ValueKey('driver-location-sharing-card'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.location_on_outlined),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Driver location sharing',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                StatusChip(
                  label: status,
                  color: isActive ? AppColors.accent : AppColors.warning,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(_description),
            const SizedBox(height: AppSpacing.sm),
            Text(
              _lastConfirmedLabel,
              key: const ValueKey('driver-location-last-confirmed'),
            ),
            if (state.latestConfirmedLocation case final location?)
              Text('Device observation: ${_ageLabel(location.recordedAt)}',
                  key: const ValueKey('driver-location-recorded-age')),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              key: ValueKey(
                canStop ? 'driver-location-stop' : 'driver-location-start',
              ),
              label: canStop ? 'Stop sharing' : 'Start sharing',
              icon: canStop ? Icons.stop_circle_outlined : Icons.play_arrow,
              onPressed: permissionRequestRunning
                  ? null
                  : canStop
                      ? onStop
                      : onStart,
            ),
          ],
        ),
      ),
    );
  }

  String get _description {
    if (permissionRequestRunning) {
      return 'Checking foreground location access...';
    }
    if (permissionMessage case final message?) return message;
    if (state.status == DriverTrackingStatus.starting) {
      return 'Preparing foreground GPS sharing.';
    }
    if (state.status == DriverTrackingStatus.paused) {
      return 'Sharing is paused while RideX is in the background. It will resume in the foreground.';
    }
    if (state.status == DriverTrackingStatus.sharing) {
      if (!state.hasMatchingQualityAt(now)) {
        return '$_qualityLabel: waiting for a fresh, accurate server-confirmed location. Matching eligibility is unavailable.';
      }
      return 'Your current position is being shared securely.';
    }
    if (state.status == DriverTrackingStatus.unavailable) {
      return switch (state.failure) {
        DriverLocationFailure.ineligible =>
          'Location sharing needs an approved vehicle and active availability.',
        DriverLocationFailure.unauthorized =>
          'Your session cannot share location. Sign in again and retry.',
        DriverLocationFailure.staleSequence =>
          'Location sharing needs to resync. Try starting again.',
        DriverLocationFailure.networkFailure =>
          'Network connection was lost. Your last confirmed location is safe; retry when connected.',
        DriverLocationFailure.gpsUnavailable =>
          'GPS is unavailable. Check device location and retry.',
        _ => 'Location sharing is unavailable. Please retry.',
      };
    }
    return 'Share foreground GPS only when Driver operations require it.';
  }

  String get _qualityLabel {
    final location = state.latestConfirmedLocation;
    if (location == null) return 'UNAVAILABLE';
    if (now.difference(location.recordedAt) > const Duration(seconds: 60) ||
        now.difference(location.receivedAt) > const Duration(seconds: 60)) {
      return 'STALE';
    }
    return 'UNAVAILABLE';
  }

  String _ageLabel(DateTime value) {
    final age = now.difference(value.toUtc());
    final safe = age.isNegative ? Duration.zero : age;
    return safe.inSeconds < 60
        ? '${safe.inSeconds}s ago'
        : '${safe.inMinutes}m ago';
  }

  String get _lastConfirmedLabel {
    final confirmedAt = state.latestConfirmedAt;
    if (confirmedAt == null) return 'No server-confirmed location yet.';
    final age = now.difference(confirmedAt.toUtc());
    final safeAge = age.isNegative ? Duration.zero : age;
    if (safeAge.inSeconds < 60) {
      return 'Last server-confirmed location: ${safeAge.inSeconds}s ago';
    }
    return 'Last server-confirmed location: ${safeAge.inMinutes}m ago';
  }
}
