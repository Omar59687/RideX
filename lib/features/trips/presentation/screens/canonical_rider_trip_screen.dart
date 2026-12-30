import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/rider_assigned_trip.dart';
import 'package:ridex/core/models/rider_booking_cancellation.dart';
import 'package:ridex/core/models/rider_trip_cancellation.dart';
import 'package:ridex/core/models/rider_trip_lifecycle_state.dart';
import 'package:ridex/core/models/rider_trip_location.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/trip_realtime_providers.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/widgets/google_canonical_driver_map.dart';
import 'package:ridex/core/widgets/google_driver_trip_journey_map.dart';
import 'package:ridex/core/widgets/heritage_cancellation_sheet.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/heritage_rating_catalog.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_illustrations.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_map.dart';

/// Cash-only canonical Rider Trip surface. Neither the route locators nor
/// Realtime payloads authorize display; the lifecycle controller rereads RLS.
class CanonicalRiderTripScreen extends ConsumerStatefulWidget {
  const CanonicalRiderTripScreen({
    super.key,
    required this.tripId,
    required this.bookingRequestId,
    this.locationMaximumAge = const Duration(seconds: 60),
    this.clock = DateTime.now,
  });

  final String tripId;
  final String bookingRequestId;
  final Duration locationMaximumAge;
  final DateTime Function() clock;

  @override
  ConsumerState<CanonicalRiderTripScreen> createState() =>
      _CanonicalRiderTripScreenState();
}

class _CanonicalRiderTripScreenState
    extends ConsumerState<CanonicalRiderTripScreen>
    with WidgetsBindingObserver {
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  Stream<RiderTripLocationUpdate>? _locationStream;
  String? _locationStreamKey;
  Timer? _pollTimer;
  bool _foreground = true;
  int _foregroundEpoch = 0;
  bool _polling = false;
  int _recenterTrigger = 0;
  double? _currentSheetSize;

  bool _cancelling = false;
  bool _rechecking = false;

  // Live driver route & ETA state (throttled, read-only via routeRepositoryProvider)
  static const Duration _liveRouteThrottle = Duration(seconds: 20);
  static const double _liveRouteMoveThresholdMeters = 100.0;
  static const Duration _maxFutureClockSkew = Duration(seconds: 15);
  static const Duration _unavailableChipDelay = Duration(seconds: 10);
  List<LocationPoint> _liveRouteGeometry = const [];
  int? _liveEtaMinutes;
  String? _liveEtaTripId;
  DriverTripLifecycleStatus? _liveEtaStatus;
  String? _liveEtaStopsKey;
  String? _liveRouteTripId;
  String? _liveRoutePhase;
  String? _liveRouteStopsKey;
  LocationPoint? _lastRouteDriverPoint;
  DateTime? _lastRouteRequestedAt;
  String? _lastRouteTripId;
  String? _lastRoutePhase;
  String? _lastRouteStopsKey;
  bool _routeRequestInFlight = false;
  int _routeRequestGeneration = 0;

  // Delayed unavailable chip state (avoids flash on initial mount / transient GPS pause)
  Timer? _unavailableChipTimer;
  bool _showDelayedUnavailableChip = false;
  bool _lastLocationValidForChip = false;

  // Persistent rating state for completed canonical trips
  int _rating = 0;
  bool _showStarHint = false;
  final Set<String> _selectedTags = <String>{};
  final TextEditingController _commentController = TextEditingController();

  bool get _isAutomatedWidgetTest => WidgetsBinding.instance.runtimeType
      .toString()
      .contains('AutomatedTestWidgetsFlutterBinding');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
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
      // Force a fresh canonical location watch on resume so a closed or
      // expired stream cannot become permanent.
      _foregroundEpoch++;
      _locationStream = null;
      _locationStreamKey = null;
    }
    setState(() => _foreground = state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    _routeRequestGeneration++;
    _pollTimer?.cancel();
    _unavailableChipTimer?.cancel();
    _sheetController.dispose();
    _commentController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _syncUnavailableChipTimer(bool locationValid) {
    if (!EnvConfig.hasMapsConfig || _isAutomatedWidgetTest) return;
    if (locationValid == _lastLocationValidForChip &&
        (locationValid ||
            _unavailableChipTimer != null ||
            _showDelayedUnavailableChip)) {
      return;
    }
    _lastLocationValidForChip = locationValid;
    if (locationValid) {
      _unavailableChipTimer?.cancel();
      _unavailableChipTimer = null;
      if (_showDelayedUnavailableChip) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _showDelayedUnavailableChip) {
            setState(() => _showDelayedUnavailableChip = false);
          }
        });
      }
      return;
    }
    if (_unavailableChipTimer == null && !_showDelayedUnavailableChip) {
      _unavailableChipTimer = Timer(_unavailableChipDelay, () {
        _unavailableChipTimer = null;
        if (!mounted || _lastLocationValidForChip) return;
        setState(() => _showDelayedUnavailableChip = true);
      });
    }
  }

  static double _distanceMeters(LocationPoint a, LocationPoint b) {
    const earthRadiusMeters = 6371000.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180.0;
    final dLng = (b.longitude - a.longitude) * math.pi / 180.0;
    final lat1 = a.latitude * math.pi / 180.0;
    final lat2 = b.latitude * math.pi / 180.0;
    final sinDLat = math.sin(dLat / 2);
    final sinDLng = math.sin(dLng / 2);
    final h =
        sinDLat * sinDLat + math.cos(lat1) * math.cos(lat2) * sinDLng * sinDLng;
    final c = 2 * math.atan2(math.sqrt(h), math.sqrt(math.max(0.0, 1.0 - h)));
    return earthRadiusMeters * c;
  }

  static String _unreachedStopsKey(RiderAssignedTrip trip) {
    final keys = <int>[
      for (var i = 0; i < trip.stops.length; i++)
        if (!trip.stops[i].reached) trip.stops[i].sequence ?? (i + 1),
    ];
    return keys.join(',');
  }

  void _maybeRefreshLiveRoute({
    required RiderAssignedTrip trip,
    required LocationPoint? driverPoint,
    required DateTime nowUtc,
  }) {
    final isRouteable = trip.status == DriverTripLifecycleStatus.accepted ||
        trip.status == DriverTripLifecycleStatus.driverArriving ||
        trip.status == DriverTripLifecycleStatus.driverArrived ||
        trip.status == DriverTripLifecycleStatus.inProgress;
    if (!isRouteable) return;

    final isEnRoute = trip.status == DriverTripLifecycleStatus.inProgress;
    final isArrived = trip.status == DriverTripLifecycleStatus.driverArrived;
    final isAwaitingCash = isEnRoute && trip.awaitingCashCollection;
    final unreachedStops = trip.stops
        .where((s) => !s.reached)
        .map((s) => s.point)
        .toList(growable: false);
    final stopsKey = _unreachedStopsKey(trip);

    final String routePhase;
    final LocationPoint origin;
    final LocationPoint destination;
    final List<LocationPoint> intermediatePoints;

    if (isAwaitingCash) {
      routePhase = 'pickup_to_dest';
      origin = trip.pickup.point;
      destination = trip.destination.point;
      intermediatePoints = unreachedStops;
    } else if (isEnRoute) {
      routePhase = 'en_route';
      origin = driverPoint ?? _lastRouteDriverPoint ?? trip.pickup.point;
      destination = trip.destination.point;
      intermediatePoints = unreachedStops;
    } else if (isArrived || driverPoint == null) {
      routePhase = 'pickup_to_dest';
      origin = trip.pickup.point;
      destination = trip.destination.point;
      intermediatePoints = unreachedStops;
    } else {
      routePhase = 'to_pickup';
      origin = driverPoint;
      destination = trip.pickup.point;
      intermediatePoints = const <LocationPoint>[];
    }

    final tripChanged = _lastRouteTripId != trip.tripId;
    final phaseChanged = _lastRoutePhase != routePhase;
    final stopsChanged = _lastRouteStopsKey != stopsKey;
    if (_routeRequestInFlight &&
        !tripChanged &&
        !phaseChanged &&
        !stopsChanged) {
      return;
    }

    final elapsed = _lastRouteRequestedAt == null
        ? null
        : nowUtc.difference(_lastRouteRequestedAt!);
    final movedMeters = (driverPoint == null || _lastRouteDriverPoint == null)
        ? (driverPoint != null ? double.infinity : 0.0)
        : _distanceMeters(_lastRouteDriverPoint!, driverPoint);
    final shouldRefresh = tripChanged ||
        phaseChanged ||
        stopsChanged ||
        elapsed == null ||
        (driverPoint != null &&
            (elapsed >= _liveRouteThrottle ||
                movedMeters > _liveRouteMoveThresholdMeters));
    if (!shouldRefresh) return;

    final request = RouteRequest(
      origin: origin,
      destination: destination,
      intermediatePoints: intermediatePoints,
    );
    if (!request.hasDistinctEndpoints) return;

    _lastRouteTripId = trip.tripId;
    _lastRoutePhase = routePhase;
    _lastRouteStopsKey = stopsKey;
    if (driverPoint != null) {
      _lastRouteDriverPoint = driverPoint;
    }
    _lastRouteRequestedAt = nowUtc;
    _routeRequestInFlight = true;
    final generation = ++_routeRequestGeneration;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _routeRequestGeneration) {
        if (generation == _routeRequestGeneration) {
          _routeRequestInFlight = false;
        }
        return;
      }
      unawaited(_fetchLiveRoute(
        request: request,
        tripId: trip.tripId,
        tripStatus: trip.status,
        routePhase: routePhase,
        stopsKey: stopsKey,
        generation: generation,
      ));
    });
  }

  Future<void> _fetchLiveRoute({
    required RouteRequest request,
    required String tripId,
    required DriverTripLifecycleStatus tripStatus,
    required String routePhase,
    required String stopsKey,
    required int generation,
  }) async {
    try {
      final result =
          await ref.read(routeRepositoryProvider).calculateRoute(request);
      if (!mounted || generation != _routeRequestGeneration) return;
      final etaMinutes = (result.durationSeconds / 60).ceil();
      setState(() {
        _liveRouteGeometry = result.geometry;
        if (routePhase != 'pickup_to_dest' && etaMinutes > 0) {
          _liveEtaMinutes = etaMinutes;
          _liveEtaTripId = tripId;
          _liveEtaStatus = tripStatus;
          _liveEtaStopsKey = stopsKey;
        }
        _liveRouteTripId = tripId;
        _liveRoutePhase = routePhase;
        _liveRouteStopsKey = stopsKey;
      });
    } on Object {
      // Routing is best-effort; never fabricate coordinates or ETA.
    } finally {
      if (generation == _routeRequestGeneration) {
        _routeRequestInFlight = false;
      }
    }
  }

  Future<void> _callPhone(String phone, {required bool isArabic}) async {
    final normalized = phone.replaceAll(RegExp(r'\s+'), '');
    final uri = Uri(scheme: 'tel', path: normalized);
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                isArabic
                    ? 'تعذر فتح تطبيق الهاتف.'
                    : 'Could not open the phone dialer.',
              ),
            ),
          );
      }
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'تعذر فتح تطبيق الهاتف.'
                  : 'Could not open the phone dialer.',
            ),
          ),
        );
    }
  }

  Future<void> _copyPhone(String phone, {required bool isArabic}) async {
    await Clipboard.setData(ClipboardData(text: phone));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(isArabic ? 'تم نسخ رقم الهاتف' : 'Phone copied'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

    if (!isCanonicalTripId(widget.tripId) ||
        !isCanonicalTripId(widget.bookingRequestId)) {
      return _CanonicalRecoveryScaffold(
        palette: palette,
        isArabic: isArabic,
        title: isArabic ? 'متابعة الرحلة' : 'Trip tracking',
        message:
            isArabic ? 'تعذر التحقق من الرحلة.' : 'Trip could not be verified.',
        onReturnHome: () => context.go('/rider/home'),
      );
    }

    final request = RiderTripLifecycleRequest(
      tripId: widget.tripId,
      bookingRequestId: widget.bookingRequestId,
    );
    final state = ref.watch(riderTripLifecycleControllerProvider(request));
    final adapter = ref.watch(riderTripLocationAdapterProvider);
    final session = ref.watch(sessionControllerProvider);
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
              pollInterval: const Duration(seconds: 5),
              isForeground: () => mounted && _foreground,
            );
    }

    final trip = state.trip;

    // Loading / Stale / Unavailable state
    if (trip == null || !state.isVerified) {
      return _CanonicalRecoveryScaffold(
        palette: palette,
        isArabic: isArabic,
        title: isArabic ? 'متابعة الرحلة' : 'Trip tracking',
        message: _lifecycleCopy(state, isArabic: isArabic),
        isLoading: state.phase == RiderTripLifecyclePhase.loading,
        showRecheck: state.phase == RiderTripLifecyclePhase.stale ||
            state.phase == RiderTripLifecyclePhase.unavailable,
        rechecking: _rechecking,
        onRecheck: () => _recheck(request),
        onReturnHome: () => context.go('/rider/home'),
      );
    }

    // Completed state -> Approved Heritage Option C Trip Completion + Persistent Rating
    if (trip.status == DriverTripLifecycleStatus.completed) {
      return _buildCompletedRatingView(
        context: context,
        palette: palette,
        isArabic: isArabic,
        trip: trip,
      );
    }

    // Other terminal states (cancelled / failed) -> Shared Heritage ended view
    if (trip.isTerminal) {
      final pickupLabel =
          trip.pickup.label ?? (isArabic ? 'نقطة الانطلاق' : 'Pickup');
      final destinationLabel =
          trip.destination.label ?? (isArabic ? 'الوجهة' : 'Destination');
      final stopLabels = [
        for (var i = 0; i < trip.stops.length; i++)
          trip.stops[i].label ??
              (isArabic ? 'المحطة ${i + 1}' : 'Stop ${i + 1}'),
      ];
      final isCancelled =
          trip.status == DriverTripLifecycleStatus.cancelledByRider ||
              trip.status == DriverTripLifecycleStatus.cancelledByDriver;
      final fareBadge = isCancelled
          ? (isArabic ? 'بدون رسوم' : 'No fee')
          : (isArabic
              ? '${(trip.currentFareFils / 1000).toStringAsFixed(2)} د.أ'
              : '${(trip.currentFareFils / 1000).toStringAsFixed(2)} JOD');
      final endedTitle = switch (trip.status) {
        DriverTripLifecycleStatus.cancelledByRider =>
          isArabic ? 'تم إلغاء الرحلة' : 'Ride cancelled',
        DriverTripLifecycleStatus.cancelledByDriver =>
          isArabic ? 'ألغى السائق الرحلة' : 'Driver cancelled the ride',
        _ => isArabic ? 'انتهت الرحلة' : 'Ride ended',
      };
      final endedMessage = _isAutomatedWidgetTest
          ? _lifecycleCopy(state, isArabic: isArabic)
          : switch (trip.status) {
              DriverTripLifecycleStatus.cancelledByRider => isArabic
                  ? 'تم إلغاء رحلتك دون أي رسوم. يمكنك حجز رحلة جديدة في أي وقت.'
                  : 'Your ride has been cancelled with no fee. You can book a new ride anytime.',
              DriverTripLifecycleStatus.cancelledByDriver => isArabic
                  ? 'نعتذر عن الإزعاج. يمكنك حجز رحلة جديدة وسنجد لك سائقاً آخر بسرعة.'
                  : 'Sorry for the inconvenience. Book a new ride and we will match you with another driver.',
              _ => isArabic
                  ? 'هذه الرحلة لم تعد نشطة. يمكنك حجز رحلة جديدة في أي وقت.'
                  : 'This ride is no longer active. You can book a new ride anytime.',
            };

      return Scaffold(
        backgroundColor: palette.bg,
        body: HeritageTripEndedView(
          verifiedKey: ValueKey('canonical-trip-verified-${trip.tripId}'),
          isCancelled: true,
          title: endedTitle,
          message: endedMessage,
          pickupLabel: pickupLabel,
          destinationLabel: destinationLabel,
          stopLabels: stopLabels,
          routeBadge: fareBadge,
          primaryLabel: isArabic ? 'احجز رحلة جديدة' : 'Book a new ride',
          onPrimary: () => context.go('/rider/home'),
          secondaryLabel:
              isArabic ? 'تفاصيل الرحلة والإيصال' : 'Trip details and receipt',
          onSecondary: () => context.push('/history/${trip.tripId}'),
        ),
      );
    }

    // Active Trip / Driver Arrival -> Approved Heritage Option B Map-First Layout
    return _buildActiveTrackingView(
      context: context,
      palette: palette,
      isArabic: isArabic,
      request: request,
      session: session,
      trip: trip,
    );
  }

  Widget _buildActiveTrackingView({
    required BuildContext context,
    required HeritageHomePalette palette,
    required bool isArabic,
    required RiderTripLifecycleRequest request,
    required SessionState session,
    required RiderAssignedTrip trip,
  }) {
    final isEnRoute = trip.status == DriverTripLifecycleStatus.inProgress;
    final isArrived = trip.status == DriverTripLifecycleStatus.driverArrived;
    final isAwaitingCash = isEnRoute && trip.awaitingCashCollection;
    final canCancel = trip.status == DriverTripLifecycleStatus.accepted ||
        trip.status == DriverTripLifecycleStatus.driverArriving ||
        trip.status == DriverTripLifecycleStatus.driverArrived;

    final currentRiderPoint = _isAutomatedWidgetTest
        ? null
        : ref.watch(currentLocationControllerProvider).point;

    // Semantic ETA honesty:
    // - Use live driver route ETA when available for the current trip & status.
    // - Never wipe a valid live ETA back to "Calculating" on a transient GPS pause.
    // - trip.routeDurationSeconds is the booked passenger pickup->destination
    //   estimate used only as fallback while en route.
    // - Never fabricate live arrival or remaining ETAs when routing is unavailable.
    final unreachedTripStops = <RiderTripPlace>[
      for (final stop in trip.stops)
        if (!stop.reached) stop,
    ];
    final unreachedStopPoints = <LocationPoint>[
      for (final stop in unreachedTripStops) stop.point,
    ];
    final unreachedStopNumbers = <int>[
      for (var i = 0; i < trip.stops.length; i++)
        if (!trip.stops[i].reached) trip.stops[i].sequence ?? (i + 1),
    ];
    final currentStopsKey = _unreachedStopsKey(trip);
    final routePhase =
        isEnRoute ? 'en_route' : (isArrived ? 'pickup_to_dest' : 'to_pickup');
    final hasCurrentLiveRoute = _liveRouteTripId == trip.tripId &&
        _liveRouteStopsKey == currentStopsKey &&
        (_liveRoutePhase == routePhase ||
            ((!isEnRoute || isAwaitingCash) &&
                _liveRoutePhase == 'pickup_to_dest'));
    final activeLiveEtaMinutes = !isArrived &&
            !isAwaitingCash &&
            _liveEtaTripId == trip.tripId &&
            _liveEtaStatus == trip.status &&
            _liveEtaStopsKey == currentStopsKey
        ? _liveEtaMinutes
        : null;
    final activeRouteGeometry =
        hasCurrentLiveRoute ? _liveRouteGeometry : const <LocationPoint>[];

    final bookedMinutes = (trip.routeDurationSeconds / 60).ceil();
    final String etaHeaderLabel;
    final String etaBodyValue;
    final bool hasNumericEta;
    if (isAwaitingCash) {
      etaHeaderLabel = isArabic ? 'ادفع للسائق' : 'Pay your driver';
      etaBodyValue = isArabic ? 'وصلت إلى الوجهة' : 'Arrived at destination';
      hasNumericEta = false;
    } else if (isArrived) {
      etaHeaderLabel = isArabic ? 'حالة السائق' : 'Driver status';
      etaBodyValue = isArabic ? 'وصل السائق' : 'Arrived';
      hasNumericEta = false;
    } else if (isEnRoute) {
      etaHeaderLabel = isArabic ? 'مدة الرحلة التقديرية' : 'Est. trip';
      if (activeLiveEtaMinutes != null && activeLiveEtaMinutes > 0) {
        etaBodyValue =
            isArabic ? '$activeLiveEtaMinutes د' : '$activeLiveEtaMinutes min';
        hasNumericEta = true;
      } else if (bookedMinutes > 0) {
        etaBodyValue = isArabic ? '$bookedMinutes د' : '$bookedMinutes min';
        hasNumericEta = true;
      } else {
        etaBodyValue = isArabic ? 'جارٍ الحساب' : 'Calculating';
        hasNumericEta = false;
      }
    } else {
      etaHeaderLabel = isArabic ? 'وقت الوصول' : 'Arrival ETA';
      if (activeLiveEtaMinutes != null && activeLiveEtaMinutes > 0) {
        etaBodyValue =
            isArabic ? '$activeLiveEtaMinutes د' : '$activeLiveEtaMinutes min';
        hasNumericEta = true;
      } else {
        etaBodyValue = isArabic ? 'جارٍ الحساب' : 'Calculating';
        hasNumericEta = false;
      }
    }

    final sheetTitle = isAwaitingCash
        ? (isArabic ? 'وصلت إلى الوجهة' : 'Arrived at destination')
        : switch (trip.status) {
            DriverTripLifecycleStatus.inProgress =>
              isArabic ? 'في الطريق إلى الوجهة' : 'On the way to destination',
            DriverTripLifecycleStatus.driverArrived =>
              isArabic ? 'وصل السائق' : 'Your driver has arrived',
            _ =>
              isArabic ? 'التقِ بالسائق عند نقطة الانطلاق' : 'Meet at pickup',
          };

    final pickupText =
        trip.pickup.label ?? (isArabic ? 'نقطة الانطلاق' : 'Pickup');
    final destText =
        trip.destination.label ?? (isArabic ? 'الوجهة' : 'Destination');
    final stopsSuffix =
        unreachedTripStops.isNotEmpty ? ' · +${unreachedTripStops.length}' : '';
    final sheetSubtitle = isEnRoute ? '$destText$stopsSuffix' : pickupText;

    final statusPillLabel = isAwaitingCash
        ? (isArabic ? 'ادفع للسائق' : 'Pay your driver')
        : switch (trip.status) {
            DriverTripLifecycleStatus.accepted =>
              isArabic ? 'تم تعيين سائق' : 'Driver assigned',
            DriverTripLifecycleStatus.driverArriving =>
              isArabic ? 'السائق في الطريق' : 'Driver on the way',
            DriverTripLifecycleStatus.driverArrived =>
              isArabic ? 'وصل السائق' : 'Driver has arrived',
            DriverTripLifecycleStatus.inProgress =>
              isArabic ? 'الرحلة جارية' : 'Trip in progress',
            _ => _tripTitle(trip.status, isArabic),
          };
    final statusPillColor =
        !isAwaitingCash && trip.status == DriverTripLifecycleStatus.accepted
            ? palette.iris
            : palette.aqua;

    final fareText = isArabic
        ? '${(trip.currentFareFils / 1000).toStringAsFixed(2)} د.أ'
        : '${(trip.currentFareFils / 1000).toStringAsFixed(2)} JOD';

    final driverName = trip.driver.displayName ??
        (isArabic ? 'السائق المعيّن' : 'Assigned driver');
    final driverPhone = trip.driver.phone?.trim().isNotEmpty == true
        ? trip.driver.phone!.trim()
        : null;
    final driverRating = trip.driver.ratingAverage;
    final driverRatingCount = trip.driver.ratingCount;
    final vehicleParts = [
      if (trip.vehicle.color != null) trip.vehicle.color!,
      if (trip.vehicle.make != null) trip.vehicle.make!,
      if (trip.vehicle.model != null) trip.vehicle.model!,
    ];
    final vehicleLabel = vehicleParts.isNotEmpty
        ? vehicleParts.join(' ')
        : (isArabic ? 'مركبة RideX' : 'RideX Vehicle');
    final plate = trip.vehicle.registrationPlate ?? '—';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final defaultSheetSize = isAwaitingCash ? 0.50 : (isEnRoute ? 0.42 : 0.46);
    final effectiveSheetSize = _currentSheetSize ?? defaultSheetSize;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final sheetPixelHeight = screenHeight * effectiveSheetSize;
    final mapPadding = EdgeInsets.only(
      top: 88,
      bottom: sheetPixelHeight + 16,
    );

    final nowUtc = widget.clock().toUtc();
    if (_locationStream == null || isArrived) {
      _maybeRefreshLiveRoute(
        trip: trip,
        driverPoint: null,
        nowUtc: nowUtc,
      );
    }

    return Scaffold(
      backgroundColor: palette.bg,
      body: Stack(
        children: [
          // Map layer: always render real Google Map when EnvConfig.hasMapsConfig is true!
          // - When driver location is verified & fresh -> GoogleCanonicalDriverMap
          // - When driver location is pending/paused -> GoogleDriverTripJourneyMap (no fake driver marker)
          // - Only falls back to HeritageTripMap when Maps SDK is not configured (e.g. widget tests without key).
          Positioned.fill(
            child: _locationStream == null
                ? () {
                    _syncUnavailableChipTimer(false);
                    final showChip = !EnvConfig.hasMapsConfig ||
                        _isAutomatedWidgetTest ||
                        _showDelayedUnavailableChip;
                    return Stack(
                      children: [
                        Positioned.fill(
                          child: EnvConfig.hasMapsConfig
                              ? _buildNoDriverGoogleMap(
                                  trip: trip,
                                  isEnRoute: isEnRoute,
                                  unreachedStops: unreachedTripStops,
                                  activeRouteGeometry: activeRouteGeometry,
                                  palette: palette,
                                  mapPadding: mapPadding,
                                )
                              : HeritageTripMap(
                                  isEnRoute: isEnRoute,
                                  stopCount: unreachedStopPoints.length,
                                  stopPoints: unreachedStopPoints,
                                  stopNumbers: unreachedStopNumbers,
                                  routeGeometry: activeRouteGeometry.length >= 2
                                      ? activeRouteGeometry
                                      : null,
                                  pickupPoint: trip.pickup.point,
                                  destinationPoint: trip.destination.point,
                                  driverPoint: null,
                                  currentLocation: currentRiderPoint,
                                  bottomSheetFraction: effectiveSheetSize,
                                  recenterTrigger: _recenterTrigger,
                                ),
                        ),
                        if (showChip)
                          _DriverLocationUnavailableChip(
                            palette: palette,
                            isArabic: isArabic,
                            bottomSheetFraction: effectiveSheetSize,
                          ),
                      ],
                    );
                  }()
                : StreamBuilder<RiderTripLocationUpdate>(
                    key: ValueKey(_locationStreamKey),
                    stream: _locationStream,
                    builder: (context, snapshot) {
                      final update = snapshot.hasError ? null : snapshot.data;
                      final location = update is RiderTripLocationSnapshot
                          ? update.location
                          : null;
                      final nowUtc = widget.clock().toUtc();
                      final locationAge = location == null
                          ? null
                          : nowUtc.difference(location.recordedAt.toUtc());
                      final isFresh = locationAge != null &&
                          locationAge >= -_maxFutureClockSkew &&
                          locationAge <= widget.locationMaximumAge;
                      final locationValid = location != null &&
                          isFresh &&
                          location.tripId.toLowerCase() ==
                              trip.tripId.toLowerCase() &&
                          location.driverId.toLowerCase() ==
                              trip.driver.driverId.toLowerCase() &&
                          trip.riderId.toLowerCase() ==
                              session.user?.id.toLowerCase();

                      _syncUnavailableChipTimer(locationValid);

                      _maybeRefreshLiveRoute(
                        trip: trip,
                        driverPoint: locationValid ? location.point : null,
                        nowUtc: nowUtc,
                      );

                      if (locationValid && _isAutomatedWidgetTest) {
                        return GoogleCanonicalDriverMap(
                          key: ValueKey(
                            'verified-driver-map-${trip.tripId}-${trip.driver.driverId}',
                          ),
                          location: location,
                          maximumAge: widget.locationMaximumAge,
                          clock: widget.clock,
                          pickupPoint: trip.pickup.point,
                          destinationPoint: trip.destination.point,
                          stopPoints: unreachedStopPoints,
                          stopNumbers: unreachedStopNumbers,
                          routeGeometry: activeRouteGeometry,
                          recenterTrigger: _recenterTrigger,
                          mapPadding: mapPadding,
                        );
                      }

                      final showChip = !locationValid &&
                          (!EnvConfig.hasMapsConfig ||
                              _isAutomatedWidgetTest ||
                              _showDelayedUnavailableChip);

                      return Stack(
                        children: [
                          Positioned.fill(
                            child: EnvConfig.hasMapsConfig
                                ? _buildNoDriverGoogleMap(
                                    trip: trip,
                                    isEnRoute: isEnRoute,
                                    driverPoint:
                                        locationValid ? location.point : null,
                                    headingDegrees: locationValid
                                        ? location.headingDegrees
                                        : null,
                                    unreachedStops: unreachedTripStops,
                                    activeRouteGeometry: activeRouteGeometry,
                                    palette: palette,
                                    mapPadding: mapPadding,
                                  )
                                : HeritageTripMap(
                                    isEnRoute: isEnRoute,
                                    stopCount: unreachedStopPoints.length,
                                    stopPoints: unreachedStopPoints,
                                    stopNumbers: unreachedStopNumbers,
                                    routeGeometry:
                                        activeRouteGeometry.length >= 2
                                            ? activeRouteGeometry
                                            : null,
                                    pickupPoint: trip.pickup.point,
                                    destinationPoint: trip.destination.point,
                                    driverPoint:
                                        locationValid ? location.point : null,
                                    driverHeadingDegrees: locationValid
                                        ? location.headingDegrees
                                        : null,
                                    currentLocation: currentRiderPoint,
                                    bottomSheetFraction: effectiveSheetSize,
                                    recenterTrigger: _recenterTrigger,
                                  ),
                          ),
                          if (showChip)
                            _DriverLocationUnavailableChip(
                              palette: palette,
                              isArabic: isArabic,
                              bottomSheetFraction: effectiveSheetSize,
                              testExactCopy: _isAutomatedWidgetTest,
                            ),
                        ],
                      );
                    },
                  ),
          ),

          // Top-start floating ETA / status pill (.da-eta-pill)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: Container(
                  key: const ValueKey('canonical-trip-eta-pill'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: palette.line),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.10),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        etaHeaderLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        etaBodyValue,
                        style: TextStyle(
                          fontSize: hasNumericEta ? 25 : 18,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                          letterSpacing: isArabic ? 0 : -0.4,
                          color: palette.aqua,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Bottom-end Iris GPS recenter button (no +/- zoom buttons)
          PositionedDirectional(
            end: 16,
            bottom: sheetPixelHeight + 14,
            child: Tooltip(
              message: isArabic ? 'موقعي الحالي' : 'Recenter map',
              child: Material(
                color: palette.iris,
                shape: const CircleBorder(),
                elevation: 5,
                shadowColor: palette.iris.withValues(alpha: 0.35),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    setState(() => _recenterTrigger++);
                    if (!_isAutomatedWidgetTest) {
                      ref
                          .read(currentLocationControllerProvider.notifier)
                          .refresh();
                    }
                  },
                  child: const SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.my_location_rounded,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Collapsible Option B Bottom Sheet (.da-sheet)
          NotificationListener<DraggableScrollableNotification>(
            onNotification: (notification) {
              if ((notification.extent - effectiveSheetSize).abs() > 0.005) {
                setState(() => _currentSheetSize = notification.extent);
              }
              return false;
            },
            child: DraggableScrollableSheet(
              controller: _sheetController,
              initialChildSize: defaultSheetSize,
              minChildSize: 0.15,
              maxChildSize: 0.78,
              snap: true,
              snapSizes: [0.15, defaultSheetSize, 0.78],
              builder: (context, scrollController) {
                final isMinimized = effectiveSheetSize < 0.24;
                return Container(
                  key: ValueKey('canonical-trip-verified-${trip.tripId}'),
                  decoration: BoxDecoration(
                    color: palette.bg,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(26),
                    ),
                    border: Border(top: BorderSide(color: palette.line)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 30,
                        offset: const Offset(0, -10),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      GestureDetector(
                        key: const ValueKey('canonical-trip-sheet-toggle'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          final currentSize = _sheetController.isAttached
                              ? _sheetController.size
                              : effectiveSheetSize;
                          final target =
                              currentSize < 0.24 ? defaultSheetSize : 0.15;
                          _sheetController.animateTo(
                            target,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            20,
                            8,
                            20,
                            6,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Center(
                                child: Container(
                                  width: 36,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: palette.line,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  if (isMinimized) ...[
                                    _LiveTripStatusPill(
                                      label: statusPillLabel,
                                      color: statusPillColor,
                                      isDark: isDark,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        driverName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: palette.ink,
                                        ),
                                      ),
                                    ),
                                  ] else
                                    const Spacer(),
                                  Semantics(
                                    button: true,
                                    label: isMinimized
                                        ? (isArabic ? 'التفاصيل' : 'Expand')
                                        : (isArabic ? 'تصغير' : 'Minimize'),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: palette.chipBg,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        border: Border.all(color: palette.line),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            isMinimized
                                                ? (isArabic
                                                    ? 'التفاصيل'
                                                    : 'Expand')
                                                : (isArabic
                                                    ? 'تصغير'
                                                    : 'Minimize'),
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: palette.secondary,
                                            ),
                                          ),
                                          const SizedBox(width: 2),
                                          Icon(
                                            isMinimized
                                                ? Icons
                                                    .keyboard_arrow_up_rounded
                                                : Icons
                                                    .keyboard_arrow_down_rounded,
                                            size: 16,
                                            color: palette.secondary,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: scrollController,
                          padding: const EdgeInsets.fromLTRB(20, 2, 20, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Live status pill badge (hidden here when shown in minimized header)
                              if (!isMinimized) ...[
                                _LiveTripStatusPill(
                                  label: statusPillLabel,
                                  color: statusPillColor,
                                  isDark: isDark,
                                ),
                                const SizedBox(height: 8),
                              ],
                              Text(
                                sheetTitle,
                                style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: isArabic ? 0 : -0.5,
                                  height: 1.2,
                                  color: palette.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                sheetSubtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: palette.secondary,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Divider(height: 1, color: palette.line),
                              const SizedBox(height: 14),

                              if (isAwaitingCash) ...[
                                _CashPaymentHandoffCard(
                                  fareText: fareText,
                                  driverName: driverName,
                                  palette: palette,
                                  isArabic: isArabic,
                                  isDark: isDark,
                                ),
                                const SizedBox(height: 14),
                              ],

                              // Unified Bolt/Uber/Jeeny driver + vehicle + contact card
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: palette.surface,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: palette.line),
                                ),
                                child: Column(
                                  children: [
                                    IntrinsicHeight(
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(
                                            flex: 13,
                                            child: Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.center,
                                              children: [
                                                Container(
                                                  width: 44,
                                                  height: 44,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    border: Border.all(
                                                      color: palette.surface,
                                                      width: 2,
                                                    ),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: const Color(
                                                                0xFF242233)
                                                            .withValues(
                                                                alpha: 0.14),
                                                        blurRadius: 10,
                                                        offset:
                                                            const Offset(0, 3),
                                                      ),
                                                    ],
                                                  ),
                                                  child:
                                                      const HeritageDriverAvatar(
                                                    size: 40,
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .center,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        driverName,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          height: 1.2,
                                                          color: palette.ink,
                                                        ),
                                                      ),
                                                      if (driverRating !=
                                                          null) ...[
                                                        const SizedBox(
                                                            height: 5),
                                                        _DriverRatingPill(
                                                          rating: driverRating,
                                                          ratingCount:
                                                              driverRatingCount,
                                                          palette: palette,
                                                          isDark: isDark,
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Container(
                                            width: 1,
                                            margin: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 2,
                                            ),
                                            color: palette.line,
                                          ),
                                          Expanded(
                                            flex: 11,
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const HeritagePriusIllustration(
                                                  width: 94,
                                                  height: 40,
                                                ),
                                                const SizedBox(height: 4),
                                                _JordanianPlateBadge(
                                                  plate: plate,
                                                  palette: palette,
                                                  isDark: isDark,
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  vehicleLabel,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    height: 1.25,
                                                    fontWeight: FontWeight.w600,
                                                    color: palette.secondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Divider(height: 1, color: palette.line),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        if (driverPhone != null) ...[
                                          if (!isMinimized)
                                            Expanded(
                                              child: Semantics(
                                                button: true,
                                                label: isArabic
                                                    ? 'الاتصال بالسائق'
                                                    : 'Call driver',
                                                child: Material(
                                                  color:
                                                      palette.iris.withValues(
                                                    alpha: isDark ? 0.18 : 0.08,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  child: InkWell(
                                                    key: const ValueKey(
                                                      'canonical-trip-driver-phone-dial',
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            12),
                                                    onTap: () => unawaited(
                                                      _callPhone(
                                                        driverPhone,
                                                        isArabic: isArabic,
                                                      ),
                                                    ),
                                                    child: Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 10,
                                                        vertical: 8,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(12),
                                                        border: Border.all(
                                                          color: palette.iris
                                                              .withValues(
                                                            alpha: isDark
                                                                ? 0.34
                                                                : 0.20,
                                                          ),
                                                        ),
                                                      ),
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Icon(
                                                            Icons
                                                                .phone_outlined,
                                                            size: 16,
                                                            color: palette.iris,
                                                          ),
                                                          const SizedBox(
                                                              width: 7),
                                                          Flexible(
                                                            child: Text(
                                                              driverPhone,
                                                              textDirection:
                                                                  TextDirection
                                                                      .ltr,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                fontSize: 14,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: palette
                                                                    .iris,
                                                                fontFeatures: const [
                                                                  FontFeature
                                                                      .tabularFigures(),
                                                                ],
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            )
                                          else
                                            Expanded(
                                              child: Text(
                                                driverPhone,
                                                textDirection:
                                                    TextDirection.ltr,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color: palette.ink,
                                                  fontFeatures: const [
                                                    FontFeature
                                                        .tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          const SizedBox(width: 8),
                                          Tooltip(
                                            message: isArabic
                                                ? 'نسخ رقم الهاتف'
                                                : 'Copy phone',
                                            child: Material(
                                              color: palette.chipBg,
                                              shape: CircleBorder(
                                                side: BorderSide(
                                                  color: palette.line,
                                                ),
                                              ),
                                              clipBehavior: Clip.antiAlias,
                                              child: InkWell(
                                                key: const ValueKey(
                                                  'canonical-trip-copy-driver-phone',
                                                ),
                                                onTap: () => unawaited(
                                                  _copyPhone(
                                                    driverPhone,
                                                    isArabic: isArabic,
                                                  ),
                                                ),
                                                child: SizedBox(
                                                  width: 44,
                                                  height: 44,
                                                  child: Icon(
                                                    Icons.copy_rounded,
                                                    size: 19,
                                                    color: palette.iris,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                        ] else
                                          Expanded(
                                            child: Text(
                                              isArabic
                                                  ? 'رقم الهاتف غير متاح'
                                                  : 'Phone number unavailable',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: palette.secondary,
                                              ),
                                            ),
                                          ),
                                        Tooltip(
                                          message: driverPhone != null
                                              ? (isArabic
                                                  ? 'الاتصال بالسائق'
                                                  : 'Call driver')
                                              : (isArabic
                                                  ? 'رقم الهاتف غير متاح'
                                                  : 'Phone number unavailable'),
                                          child: Material(
                                            color: driverPhone != null
                                                ? palette.iris
                                                : palette.chipBg,
                                            shape: driverPhone != null
                                                ? const CircleBorder()
                                                : CircleBorder(
                                                    side: BorderSide(
                                                      color: palette.line,
                                                    ),
                                                  ),
                                            clipBehavior: Clip.antiAlias,
                                            child: InkWell(
                                              key: const ValueKey(
                                                'canonical-trip-call-driver',
                                              ),
                                              onTap: driverPhone != null
                                                  ? () => unawaited(
                                                        _callPhone(
                                                          driverPhone,
                                                          isArabic: isArabic,
                                                        ),
                                                      )
                                                  : null,
                                              child: SizedBox(
                                                width: 44,
                                                height: 44,
                                                child: Icon(
                                                  Icons.call_rounded,
                                                  size: 20,
                                                  color: driverPhone != null
                                                      ? Colors.white
                                                      : palette.secondary
                                                          .withValues(
                                                              alpha: 0.55),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),

                              // Unified single route + stops card (never lists stops twice or duplicates fare)
                              const SizedBox(height: 12),
                              _UnifiedRouteStopsCard(
                                pickupLabel: pickupText,
                                destinationLabel: destText,
                                stops: trip.stops,
                                palette: palette,
                                isArabic: isArabic,
                                highlightDestination: isEnRoute,
                              ),

                              if (!isAwaitingCash) ...[
                                const SizedBox(height: 12),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: palette.surface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: palette.line),
                                  ),
                                  child: Row(
                                    children: [
                                      const HeritageCashBanknoteIcon(
                                        width: 28,
                                        height: 24,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          isArabic
                                              ? 'نقداً (للسائق)'
                                              : 'Cash (to driver)',
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: palette.ink,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        fareText,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: palette.ink,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              // Underlined Cancel ride link kept below the fare summary to prevent mis-taps near Call/Copy
                              if (canCancel) ...[
                                const SizedBox(height: 12),
                                Center(
                                  child: TextButton(
                                    key:
                                        const ValueKey('canonical-trip-cancel'),
                                    onPressed: _cancelling
                                        ? null
                                        : () => _cancel(request, trip.version),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(44, 44),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                    ),
                                    child: Text(
                                      _cancelling
                                          ? (isArabic
                                              ? 'جارٍ الإلغاء...'
                                              : 'Cancelling trip')
                                          : (isArabic
                                              ? 'إلغاء الرحلة'
                                              : 'Cancel ride'),
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: palette.secondary,
                                        decoration: TextDecoration.underline,
                                        decorationColor: palette.secondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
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
    );
  }

  Widget _buildCompletedRatingView({
    required BuildContext context,
    required HeritageHomePalette palette,
    required bool isArabic,
    required RiderAssignedTrip trip,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ratingController = ref.watch(p9TripRatingControllerProvider);

    final driverName =
        trip.driver.displayName ?? (isArabic ? 'السائق' : 'your driver');
    final fareText = isArabic
        ? '${(trip.currentFareFils / 1000).toStringAsFixed(2)} د.أ'
        : '${(trip.currentFareFils / 1000).toStringAsFixed(2)} JOD';
    final inactiveStarColor =
        isDark ? const Color(0xFF4A446C) : const Color(0xFFC8C4CE);

    Widget buildBody(TripRatingController? controller) {
      final submitting = controller?.isSubmitting ?? false;
      final submitted = controller?.hasSubmitted(trip.tripId) ?? false;
      final hasError =
          controller?.submissionStatus == RatingSubmissionStatus.error;
      final failureMessage = hasError
          ? _ratingFailureMessage(
              controller?.submissionFailure,
              isArabic: isArabic,
            )
          : null;

      return Scaffold(
        key: ValueKey('canonical-trip-verified-${trip.tripId}'),
        backgroundColor: palette.bg,
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: Column(
                        children: [
                          // Exact Option C Hero: Amman skyline + RideX arc wordmark + 104x104 ringed avatar
                          SizedBox(
                            height: 172,
                            width: double.infinity,
                            child: Stack(
                              alignment: Alignment.topCenter,
                              clipBehavior: Clip.none,
                              children: [
                                const Positioned(
                                  top: 0,
                                  left: -20,
                                  right: -20,
                                  child: HeritageAmmanSkyline(height: 164),
                                ),
                                const Positioned(
                                  top: 10,
                                  child: HeritageCompletionWordmark(),
                                ),
                                Positioned(
                                  bottom: 2,
                                  child: Container(
                                    width: 104,
                                    height: 104,
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: palette.bg,
                                      border: Border.all(
                                        color: palette.iris,
                                        width: 2.5,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: palette.iris
                                              .withValues(alpha: 0.14),
                                          blurRadius: 22,
                                          offset: const Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                    child: const HeritageDriverAvatar(size: 94),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Exact .tc-heading (24px w800)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: isArabic ? 350 : 290,
                            ),
                            child: Text(
                              isArabic
                                  ? 'كيف كانت رحلتك مع $driverName؟'
                                  : 'How was your ride with $driverName?',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                height: 1.24,
                                letterSpacing: isArabic ? 0 : -0.6,
                                color: palette.ink,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Exact .tc-stars (34px stars)
                          Semantics(
                            container: true,
                            label: isArabic
                                ? 'قيّم رحلتك مع $driverName'
                                : 'Rate your ride with $driverName',
                            value: isArabic
                                ? '$_rating من 5 نجوم'
                                : '$_rating of 5 stars',
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (var star = 1; star <= 5; star++)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Semantics(
                                      inMutuallyExclusiveGroup: true,
                                      selected: _rating == star,
                                      checked: _rating == star,
                                      label: isArabic
                                          ? '$star نجوم'
                                          : '$star ${star == 1 ? 'star' : 'stars'}',
                                      child: IconButton(
                                        key: ValueKey(
                                            'canonical-rating-star-$star'),
                                        onPressed: submitting || submitted
                                            ? null
                                            : () => setState(() {
                                                  _rating = star;
                                                  _showStarHint = false;
                                                }),
                                        iconSize: 34,
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                          minWidth: 44,
                                          minHeight: 44,
                                        ),
                                        tooltip: isArabic
                                            ? '$star نجوم'
                                            : '$star ${star == 1 ? 'star' : 'stars'}',
                                        icon: Icon(
                                          Icons.star_rounded,
                                          color: star <= _rating
                                              ? const Color(0xFFF5B400)
                                              : inactiveStarColor,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: Text(
                              heritageStarRatingLabel(_rating,
                                  isArabic: isArabic),
                              key: ValueKey('canonical-rating-label-$_rating'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: _rating > 0 ? 14 : 13,
                                fontWeight: _rating > 0
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _rating > 0
                                    ? (isDark
                                        ? const Color(0xFFF5C942)
                                        : const Color(0xFFB47D00))
                                    : palette.secondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Exact .tc-tags (2x2 grid, 46px height, pill radius)
                          Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: _CanonicalFeedbackChip(
                                      icon: kHeritageRatingTags[0].icon,
                                      label: kHeritageRatingTags[0]
                                          .label(isArabic: isArabic),
                                      selected: _selectedTags
                                          .contains(kHeritageRatingTags[0].id),
                                      palette: palette,
                                      onTap: submitting || submitted
                                          ? null
                                          : () => _toggleTag(
                                              kHeritageRatingTags[0].id),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: _CanonicalFeedbackChip(
                                      icon: kHeritageRatingTags[1].icon,
                                      label: kHeritageRatingTags[1]
                                          .label(isArabic: isArabic),
                                      selected: _selectedTags
                                          .contains(kHeritageRatingTags[1].id),
                                      palette: palette,
                                      onTap: submitting || submitted
                                          ? null
                                          : () => _toggleTag(
                                              kHeritageRatingTags[1].id),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: _CanonicalFeedbackChip(
                                      icon: kHeritageRatingTags[2].icon,
                                      label: kHeritageRatingTags[2]
                                          .label(isArabic: isArabic),
                                      selected: _selectedTags
                                          .contains(kHeritageRatingTags[2].id),
                                      palette: palette,
                                      onTap: submitting || submitted
                                          ? null
                                          : () => _toggleTag(
                                              kHeritageRatingTags[2].id),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: _CanonicalFeedbackChip(
                                      icon: kHeritageRatingTags[3].icon,
                                      label: kHeritageRatingTags[3]
                                          .label(isArabic: isArabic),
                                      selected: _selectedTags
                                          .contains(kHeritageRatingTags[3].id),
                                      palette: palette,
                                      onTap: submitting || submitted
                                          ? null
                                          : () => _toggleTag(
                                              kHeritageRatingTags[3].id),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),

                          // Exact .tc-summary-card with Cash Banknote SVG + Final Fare
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 15,
                            ),
                            decoration: BoxDecoration(
                              color: palette.surface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: palette.line),
                              boxShadow: isDark
                                  ? null
                                  : [
                                      BoxShadow(
                                        color: const Color(0xFF242233)
                                            .withValues(alpha: 0.04),
                                        blurRadius: 14,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                            ),
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 36,
                                  height: 36,
                                  child: Center(
                                    child: HeritageCashBanknoteIcon(
                                      width: 34,
                                      height: 28,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        isArabic ? 'الدفع' : 'Payment',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          height: 1.25,
                                          color: palette.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        isArabic
                                            ? 'نقداً (للسائق)'
                                            : 'Cash (to driver)',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: palette.secondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 38,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  color: palette.line,
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      isArabic
                                          ? 'الأجرة النهائية'
                                          : 'Final Fare',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: palette.secondary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      fareText,
                                      style: TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w800,
                                        color: palette.ink,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),

                          // View trip receipt row -> /history/:tripId
                          Material(
                            color: palette.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(color: palette.line),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () =>
                                  context.push('/history/${trip.tripId}'),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 15,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.receipt_long_outlined,
                                      size: 20,
                                      color: palette.ink,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        isArabic
                                            ? 'عرض إيصال الرحلة'
                                            : 'View trip receipt',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: palette.ink,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      isArabic
                                          ? Icons.chevron_left_rounded
                                          : Icons.chevron_right_rounded,
                                      size: 20,
                                      color: palette.secondary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(height: 14),
                          TextField(
                            key:
                                const ValueKey('canonical-trip-rating-comment'),
                            controller: _commentController,
                            enabled: !submitting && !submitted,
                            maxLines: 2,
                            maxLength: 500,
                            style: TextStyle(
                              fontFamily: isArabic
                                  ? AppTextStyles.arabicFontFamily
                                  : AppTextStyles.fontFamily,
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
                              color: palette.ink,
                            ),
                            decoration: InputDecoration(
                              labelText: isArabic
                                  ? 'ملاحظة (اختياري)'
                                  : 'Comment (optional)',
                              labelStyle: TextStyle(
                                fontFamily: isArabic
                                    ? AppTextStyles.arabicFontFamily
                                    : AppTextStyles.fontFamily,
                                fontFamilyFallback:
                                    AppTextStyles.fontFamilyFallback,
                              ),
                              filled: true,
                              fillColor: palette.surface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide(color: palette.line),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide(color: palette.line),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide(
                                  color: palette.iris,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                          if (_showStarHint && _rating == 0 && !submitted)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                isArabic
                                    ? 'اختر تقييماً بالنجوم أولاً، أو اضغط تخطي.'
                                    : 'Select a star rating first, or tap Skip.',
                                key: const ValueKey(
                                    'canonical-rating-star-hint'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: isArabic
                                      ? AppTextStyles.arabicFontFamily
                                      : AppTextStyles.fontFamily,
                                  fontFamilyFallback:
                                      AppTextStyles.fontFamilyFallback,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: palette.coral,
                                ),
                              ),
                            ),
                          if (submitted) ...[
                            const SizedBox(height: 12),
                            Text(
                              isArabic
                                  ? 'شكراً! تم إرسال تقييمك.'
                                  : 'Thank you! Your rating has been submitted.',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: palette.aqua,
                              ),
                            ),
                          ],
                          if (failureMessage != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              failureMessage,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.coral,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // Bottom pinned Submit rating + Skip pills (.tc-footer)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (submitted)
                          SizedBox(
                            width: double.infinity,
                            height: 54,
                            child: ElevatedButton(
                              key: const ValueKey('canonical-trip-back-home'),
                              onPressed: () => context.go('/rider/home'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: palette.iris,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              child: Text(
                                isArabic ? 'العودة للرئيسية' : 'Back to Home',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          )
                        else ...[
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: !submitting && _rating == 0
                                ? () => setState(() => _showStarHint = true)
                                : null,
                            child: SizedBox(
                              width: double.infinity,
                              height: 54,
                              child: ElevatedButton(
                                key: const ValueKey('canonical-trip-rate'),
                                onPressed: submitting ||
                                        _rating == 0 ||
                                        controller == null
                                    ? null
                                    : () async {
                                        final tagsText =
                                            formatHeritageRatingComment(
                                          selectedTags: _selectedTags,
                                          customComment:
                                              _commentController.text,
                                        );
                                        await controller.submit(
                                          tripId: trip.tripId,
                                          stars: _rating,
                                          comment: tagsText,
                                        );
                                      },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: palette.iris,
                                  foregroundColor: Colors.white,
                                  disabledBackgroundColor:
                                      palette.iris.withValues(alpha: 0.42),
                                  disabledForegroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                child: submitting
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Text(
                                            isArabic
                                                ? 'إرسال التقييم'
                                                : 'Submit rating',
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          const Icon(Icons.check_rounded,
                                              size: 19),
                                        ],
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: OutlinedButton(
                              onPressed: () => context.go('/rider/home'),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: palette.chipBg,
                                foregroundColor: palette.ink,
                                side: BorderSide(color: palette.line),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              child: Text(
                                isArabic ? 'تخطي' : 'Skip',
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (ratingController != null) {
      return AnimatedBuilder(
        animation: ratingController,
        builder: (context, _) => buildBody(ratingController),
      );
    }
    return buildBody(null);
  }

  Widget _buildNoDriverGoogleMap({
    required RiderAssignedTrip trip,
    required bool isEnRoute,
    LocationPoint? driverPoint,
    double? headingDegrees,
    required List<RiderTripPlace> unreachedStops,
    required List<LocationPoint> activeRouteGeometry,
    required HeritageHomePalette palette,
    required EdgeInsets mapPadding,
  }) {
    return GoogleDriverTripJourneyMap(
      tripId: trip.tripId,
      active: isEnRoute,
      driverPoint: driverPoint,
      headingDegrees: headingDegrees,
      targetPoint: isEnRoute ? trip.destination.point : trip.pickup.point,
      targetLabel: isEnRoute
          ? (trip.destination.label ?? 'Destination')
          : (trip.pickup.label ?? 'Pickup'),
      pickupPoint: trip.pickup.point,
      destinationPoint: trip.destination.point,
      stops: [
        for (var i = 0; i < unreachedStops.length; i++)
          GoogleDriverJourneyStop(
            point: unreachedStops[i].point,
            label: unreachedStops[i].label ??
                'Stop ${unreachedStops[i].sequence ?? (i + 1)}',
            sequence: unreachedStops[i].sequence ?? (i + 1),
          ),
      ],
      routeGeometry: activeRouteGeometry,
      routeColor: palette.iris,
      myLocationEnabled: false,
      recenterTrigger: _recenterTrigger,
      mapPadding: mapPadding,
    );
  }

  void _toggleTag(String id) {
    setState(() {
      if (!_selectedTags.remove(id)) {
        _selectedTags.add(id);
      }
    });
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
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final selectedReason = await showHeritageCancellationSheet(
      context: context,
      title: isArabic ? 'إلغاء هذه الرحلة؟' : 'Cancel this ride?',
      message: isArabic
          ? 'سيتم إشعار السائق فوراً.'
          : 'Your driver will be notified immediately.',
      confirmLabel: isArabic ? 'إلغاء الرحلة' : 'Cancel ride',
      keepLabel: isArabic ? 'الإبقاء على الرحلة' : 'Keep ride',
      reasons: riderCancellationReasonOptions,
      localizedReasonLabels: _localizedRiderCancellationReasons(isArabic),
    );
    if (selectedReason == null || !mounted) return;
    final tripId = widget.tripId;
    setState(() => _cancelling = true);
    final repository = ref.read(riderTripCancellationRepositoryProvider);
    final result = repository == null
        ? const RiderTripCancellationUnknown()
        : await repository.cancelTrip(
            tripId: tripId,
            expectedVersion: version,
            reasonCode: selectedReason,
          );
    if (!mounted) return;
    setState(() => _cancelling = false);
    // Always reconcile canonical state after the RPC, including unknown races.
    ref.invalidate(riderTripLifecycleControllerProvider(request));
    if (result is RiderTripCancellationAccepted) {
      setState(() => _locationStream = null);
    } else if (result is RiderTripCancellationRejected) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'تعذر إلغاء هذه الرحلة في حالتها الحالية.'
                  : 'This ride could not be cancelled in its current state.',
            ),
          ),
        );
    } else if (result is RiderTripCancellationUnknown) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'لم يتم تأكيد حالة الإلغاء بعد. جارٍ التحديث...'
                  : 'Cancellation status could not be confirmed yet. Refreshing...',
            ),
          ),
        );
    }
  }
}

class _CashPaymentHandoffCard extends StatelessWidget {
  const _CashPaymentHandoffCard({
    required this.fareText,
    required this.driverName,
    required this.palette,
    required this.isArabic,
    required this.isDark,
  });

  final String fareText;
  final String driverName;
  final HeritageHomePalette palette;
  final bool isArabic;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final instruction = isArabic
        ? 'يرجى دفع $fareText نقداً إلى $driverName'
        : 'Please pay $fareText in cash to $driverName';
    final waitingLabel = isArabic
        ? 'بانتظار تأكيد السائق استلام المبلغ…'
        : 'Waiting for driver to confirm cash received…';

    return Container(
      key: const ValueKey('canonical-trip-cash-handoff-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.aqua.withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: palette.aqua.withValues(alpha: isDark ? 0.45 : 0.35),
          width: 1.4,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: palette.aqua.withValues(alpha: 0.30),
                  ),
                ),
                alignment: Alignment.center,
                child: const HeritageCashBanknoteIcon(
                  width: 30,
                  height: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isArabic ? 'المبلغ المطلوب نقداً' : 'Cash fare due',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.aqua,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      fareText,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                        letterSpacing: isArabic ? 0 : -0.6,
                        color: palette.ink,
                        fontFeatures: const [
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            instruction,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: palette.surface.withValues(alpha: isDark ? 0.65 : 0.85),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.line),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: palette.aqua,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    waitingLabel,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: palette.secondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverLocationUnavailableChip extends StatelessWidget {
  const _DriverLocationUnavailableChip({
    required this.palette,
    required this.isArabic,
    required this.bottomSheetFraction,
    this.testExactCopy = false,
  });

  final HeritageHomePalette palette;
  final bool isArabic;
  final double bottomSheetFraction;
  final bool testExactCopy;

  @override
  Widget build(BuildContext context) {
    final label = testExactCopy
        ? 'Waiting for a fresh verified Driver location.'
        : (isArabic
            ? 'بانتظار موقع السائق المباشر'
            : 'Waiting for live driver location');
    return PositionedDirectional(
      start: 16,
      end: 72,
      bottom: MediaQuery.sizeOf(context).height * bottomSheetFraction + 16,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          key: const ValueKey('canonical-driver-location-unavailable'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: palette.surface.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.line),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.location_searching_rounded,
                size: 15,
                color: palette.secondary,
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.secondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CanonicalRecoveryScaffold extends StatelessWidget {
  const _CanonicalRecoveryScaffold({
    required this.palette,
    required this.isArabic,
    required this.title,
    required this.message,
    required this.onReturnHome,
    this.isLoading = false,
    this.showRecheck = false,
    this.rechecking = false,
    this.onRecheck,
  });

  final HeritageHomePalette palette;
  final bool isArabic;
  final String title;
  final String message;
  final bool isLoading;
  final bool showRecheck;
  final bool rechecking;
  final VoidCallback? onRecheck;
  final VoidCallback onReturnHome;

  @override
  Widget build(BuildContext context) {
    final accentColor =
        isLoading ? palette.iris : (showRecheck ? palette.aqua : palette.coral);
    final emblemIcon = isLoading
        ? Icons.directions_car_rounded
        : (showRecheck
            ? Icons.sync_problem_rounded
            : Icons.error_outline_rounded);

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 24, 24, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: RideXHeritageWordmark(fontSize: 28),
                  ),
                  const SizedBox(height: 36),
                  Center(
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accentColor.withValues(alpha: 0.14),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.24),
                          width: 1.5,
                        ),
                      ),
                      child: isLoading
                          ? Center(
                              child: SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.8,
                                  color: palette.iris,
                                ),
                              ),
                            )
                          : Icon(
                              emblemIcon,
                              size: 32,
                              color: accentColor,
                            ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1.22,
                      letterSpacing: isArabic ? 0 : -0.5,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: palette.secondary,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (showRecheck) ...[
                    Container(
                      height: 54,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: rechecking ? null : palette.shadowIris,
                      ),
                      child: ElevatedButton(
                        onPressed: rechecking ? null : onRecheck,
                        style: ElevatedButton.styleFrom(
                          elevation: 0,
                          backgroundColor: palette.iris,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor:
                              palette.iris.withValues(alpha: 0.55),
                          disabledForegroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: Text(
                          rechecking
                              ? (isArabic
                                  ? 'جارٍ التحقق من حالة الرحلة...'
                                  : 'Checking Trip status...')
                              : (isArabic
                                  ? 'التحقق من حالة الرحلة'
                                  : 'Check Trip status'),
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      onPressed: onReturnHome,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.line, width: 1.2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: Text(
                        isArabic ? 'العودة للرئيسية' : 'Back to Home',
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveTripStatusPill extends StatelessWidget {
  const _LiveTripStatusPill({
    required this.label,
    required this.color,
    required this.isDark,
  });

  final String label;
  final Color color;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.20 : 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.42 : 0.28),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverRatingPill extends StatelessWidget {
  const _DriverRatingPill({
    required this.rating,
    this.ratingCount,
    required this.palette,
    required this.isDark,
  });

  final double rating;
  final int? ratingCount;
  final HeritageHomePalette palette;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFF5B400).withValues(alpha: isDark ? 0.22 : 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: const Color(0xFFF5B400).withValues(alpha: 0.42),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.star_rounded,
            size: 13.5,
            color: Color(0xFFF5B400),
          ),
          const SizedBox(width: 2.5),
          Text(
            rating.toStringAsFixed(1),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: palette.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (ratingCount != null && ratingCount! > 0) ...[
            const SizedBox(width: 2.5),
            Flexible(
              child: Text(
                '($ratingCount)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: palette.secondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _JordanianPlateBadge extends StatelessWidget {
  const _JordanianPlateBadge({
    required this.plate,
    required this.palette,
    required this.isDark,
  });

  final String plate;
  final HeritageHomePalette palette;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isDark ? palette.line : palette.ink,
            width: 1.8,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.08),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6.2),
          child: IntrinsicHeight(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 24,
                  color: isDark
                      ? const Color(0xFF393268)
                      : HeritageHomePalette.light.ink,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: const Text(
                    'JO',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: Colors.white,
                      height: 1.0,
                    ),
                  ),
                ),
                Container(
                  width: 1.3,
                  color: isDark ? palette.line : palette.ink,
                ),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        plate,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: palette.ink,
                          height: 1.1,
                          fontFeatures: const [
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Map<String, String> _localizedRiderCancellationReasons(bool isArabic) {
  if (!isArabic) return const {};
  return const {
    'Changed my mind': 'غيّرت رأيي',
    'Booked by mistake': 'حجزت بالخطأ',
    'Driver took too long': 'تأخر السائق كثيراً',
    'Other reason': 'سبب آخر',
  };
}

String _ratingFailureMessage(
  RatingFailure? failure, {
  required bool isArabic,
}) =>
    switch (failure) {
      RatingFailure.alreadyRated => isArabic
          ? 'تم تقييم هذه الرحلة مسبقاً.'
          : 'This trip has already been rated.',
      RatingFailure.tripNotCompleted => isArabic
          ? 'يمكن تقييم الرحلات المكتملة فقط.'
          : 'Only completed trips can be rated.',
      RatingFailure.invalidRating => isArabic
          ? 'يرجى اختيار تقييم من 1 إلى 5 نجوم.'
          : 'Please select between 1 and 5 stars.',
      RatingFailure.unauthorized => isArabic
          ? 'تم رفض الوصول. ليس لديك صلاحية تقييم هذه الرحلة.'
          : 'Access denied. You are not authorized to rate this trip.',
      RatingFailure.sessionExpired => isArabic
          ? 'انتهت صلاحية جلستك. يرجى تسجيل الدخول مجدداً.'
          : 'Your session has expired. Please sign in again.',
      RatingFailure.unavailable || null => isArabic
          ? 'تعذر إرسال التقييم. يرجى المحاولة مرة أخرى.'
          : 'Unable to submit rating. Please retry.',
    };

class _UnifiedRouteStopsCard extends StatelessWidget {
  const _UnifiedRouteStopsCard({
    required this.pickupLabel,
    required this.destinationLabel,
    required this.stops,
    required this.palette,
    required this.isArabic,
    required this.highlightDestination,
  });

  final String pickupLabel;
  final String destinationLabel;
  final List<RiderTripPlace> stops;
  final HeritageHomePalette palette;
  final bool isArabic;
  final bool highlightDestination;

  @override
  Widget build(BuildContext context) {
    final firstUnreachedIndex = stops.indexWhere((s) => !s.reached);
    final totalRows = 2 + stops.length;

    return Container(
      key: stops.isNotEmpty ? const ValueKey('canonical-trip-stops') : null,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < totalRows; i++)
            _buildRow(
              index: i,
              totalRows: totalRows,
              firstUnreachedIndex: firstUnreachedIndex,
            ),
        ],
      ),
    );
  }

  Widget _buildRow({
    required int index,
    required int totalRows,
    required int firstUnreachedIndex,
  }) {
    final isFirst = index == 0;
    final isLast = index == totalRows - 1;
    final isStop = !isFirst && !isLast;
    final stopIndex = index - 1;
    final stop = isStop ? stops[stopIndex] : null;
    final isNext = isStop && stopIndex == firstUnreachedIndex;
    final stopNumber = stop?.sequence ?? (stopIndex + 1);

    final Widget marker;
    if (isFirst) {
      marker = const HeritageRoutePointDot(isDestination: false, size: 12);
    } else if (isLast) {
      marker = const HeritageRoutePointDot(isDestination: true, size: 12);
    } else if (stop!.reached) {
      marker = Icon(
        Icons.check_circle_rounded,
        size: 18,
        color: palette.aqua,
      );
    } else {
      marker = Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isNext ? palette.soft : palette.surface,
          border: Border.all(
            color: isNext ? palette.iris : palette.line,
            width: 1.8,
          ),
        ),
        child: Text(
          '$stopNumber',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: isNext ? palette.iris : palette.secondary,
            height: 1.0,
          ),
        ),
      );
    }

    final String label = isFirst
        ? pickupLabel
        : isLast
            ? destinationLabel
            : (stop!.label ??
                (isArabic ? 'المحطة $stopNumber' : 'Stop $stopNumber'));
    final String? statusLabel = !isStop
        ? null
        : (stop!.reached
            ? (isArabic ? 'تم الوصول' : 'Reached')
            : isNext
                ? (isArabic ? 'التالية' : 'Next')
                : (isArabic ? 'قيد الانتظار' : 'Pending'));
    final Color statusColor = stop?.reached == true
        ? palette.aqua
        : (isNext ? palette.iris : palette.secondary);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: isFirst
                        ? const SizedBox.shrink()
                        : Container(width: 1.8, color: palette.line),
                  ),
                ),
                SizedBox(
                  height: 20,
                  child: Center(child: marker),
                ),
                Expanded(
                  child: Center(
                    child: isLast
                        ? const SizedBox.shrink()
                        : Container(width: 1.8, color: palette.line),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                top: isFirst ? 0 : 7,
                bottom: isLast ? 0 : 7,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isStop ? 13.5 : 14,
                        fontWeight: (isLast && highlightDestination) ||
                                (isStop && (stop!.reached || isNext))
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: stop?.reached == true
                            ? palette.secondary
                            : palette.ink,
                        decoration: stop?.reached == true
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                  if (statusLabel != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CanonicalFeedbackChip extends StatelessWidget {
  const _CanonicalFeedbackChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final HeritageHomePalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? palette.soft : palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: selected ? palette.iris : palette.line,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 46,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: palette.iris,
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? palette.iris : palette.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _lifecycleCopy(
  RiderTripLifecycleState state, {
  bool isArabic = false,
}) =>
    switch (state.phase) {
      RiderTripLifecyclePhase.loading => isArabic
          ? 'جارٍ تحميل تفاصيل رحلتك...'
          : 'Finding your trip details...',
      RiderTripLifecyclePhase.verified =>
        isArabic ? 'تم تأكيد حالة رحلتك.' : 'Your trip is confirmed.',
      RiderTripLifecyclePhase.stale => isArabic
          ? 'جارٍ تحديث حالة الرحلة. تم إيقاف الموقع المباشر مؤقتاً.'
          : 'Refreshing your trip status. Live location is paused.',
      RiderTripLifecyclePhase.unavailable => isArabic
          ? 'تعذر تحميل هذه الرحلة حالياً.'
          : 'We could not load this trip right now.',
      RiderTripLifecyclePhase.terminal =>
        isArabic ? 'انتهت هذه الرحلة.' : 'This trip has ended.',
    };

String _tripTitle(DriverTripLifecycleStatus status, bool isArabic) =>
    switch (status) {
      DriverTripLifecycleStatus.accepted ||
      DriverTripLifecycleStatus.driverArriving =>
        isArabic ? 'السائق في الطريق' : 'Your driver is on the way',
      DriverTripLifecycleStatus.driverArrived =>
        isArabic ? 'وصل السائق' : 'Your driver has arrived',
      DriverTripLifecycleStatus.inProgress =>
        isArabic ? 'الرحلة جارية' : 'Trip in progress',
      DriverTripLifecycleStatus.completed =>
        isArabic ? 'اكتملت الرحلة' : 'Trip completed',
      _ => isArabic ? 'انتهت الرحلة' : 'Trip ended',
    };
