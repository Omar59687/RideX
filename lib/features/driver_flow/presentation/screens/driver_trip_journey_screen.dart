import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/models/driver_location.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/driver_tracking_providers.dart';
import 'package:ridex/core/widgets/google_driver_trip_journey_map.dart';
import 'package:ridex/core/widgets/heritage_cancellation_sheet.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_map.dart';
import '../../data/canonical_driver_repository.dart';
import '../../data/driver_trip_journey_port.dart';
import '../providers/driver_trip_journey_provider.dart';

/// Route data may restrict the completion screen to a trip, never authorize it.
final class DriverCompletionHandoff {
  const DriverCompletionHandoff(this.tripId);
  final String tripId;
}

/// Builds a Google Maps turn-by-turn directions URL with optional ordered
/// intermediate [waypoints] formatted as `lat,lng|lat,lng`.
@visibleForTesting
Uri buildDriverExternalNavigationUri({
  required LocationPoint destination,
  List<LocationPoint> waypoints = const [],
}) {
  final queryParameters = <String, String>{
    'api': '1',
    'destination': '${destination.latitude},${destination.longitude}',
    'travelmode': 'driving',
    if (waypoints.isNotEmpty)
      'waypoints': waypoints
          .map((stop) => '${stop.latitude},${stop.longitude}')
          .join('|'),
  };
  return Uri.https('www.google.com', '/maps/dir/', queryParameters);
}

class DriverTripJourneyScreen extends ConsumerStatefulWidget {
  const DriverTripJourneyScreen({super.key});

  @override
  ConsumerState<DriverTripJourneyScreen> createState() => _JourneyState();
}

class _JourneyState extends ConsumerState<DriverTripJourneyScreen>
    with WidgetsBindingObserver {
  late final Timer _clock;
  bool _foreground = true;
  bool _collapsed = false;
  int _recenter = 0;
  DriverTripJourney? _routeOwner;
  (String, DriverTripLifecycleStatus, String, bool)? _routeTrip;
  DateTime? _routingAt;
  RouteResult? _route;
  bool _routing = false;
  bool _confirmingCancellation = false;
  bool _confirmingStop = false;
  bool _stopUnverified = false;
  int _stopKeyCounter = 0;
  bool _requestingGps = false;
  (DriverTripJourney, String, DriverTripLifecycleStatus)? _trackingStage;

  String _t(String en, String ar) =>
      Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

  bool get _isArabic => Localizations.localeOf(context).languageCode == 'ar';

  String get _fontFamily =>
      _isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_foreground || !mounted) return;
      final journey = ref.read(driverTripJourneyProvider(true));
      if (journey?.progression.trip?.status ==
          DriverTripLifecycleStatus.driverArrived) {
        setState(() {});
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    setState(() => _foreground = state == AppLifecycleState.resumed);
    if (_foreground) {
      unawaited(ref.read(currentLocationControllerProvider.notifier).refresh());
    }
  }

  @override
  void dispose() {
    _clock.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _current(DriverTripJourney owner) =>
      mounted &&
      _foreground &&
      ModalRoute.isCurrentOf(context) != false &&
      identical(ref.read(driverTripJourneyProvider(true)), owner) &&
      owner.progression.isCurrent();

  SavedDriverLocation? _ownedFix(
    DriverTrackingState tracking,
    CanonicalDriverTrip? trip,
    DateTime now,
  ) {
    final fix = tracking.latestConfirmedLocation;
    return trip != null &&
            fix?.tripId == trip.id &&
            tracking.status == DriverTrackingStatus.sharing &&
            tracking.hasMatchingQualityAt(now)
        ? fix
        : null;
  }

  /// Returns a verified display origin for live map rendering & routing right
  /// after accepting a trip, without weakening canonical trip-bound publishing
  /// (`_ownedFix`). Never fabricates coordinates and never exposes stale or
  /// foreign-trip confirmed fixes.
  ({LocationPoint point, double? headingDegrees})? _displayOrigin(
    DriverTrackingState tracking,
    CurrentLocationState gps,
    CanonicalDriverTrip? trip,
    SavedDriverLocation? ownedFix,
    DateTime now,
  ) {
    if (ownedFix != null) {
      return (point: ownedFix.point, headingDegrees: ownedFix.headingDegrees);
    }
    if (trip == null) return null;
    if (gps.permission == LocationPermissionStatus.granted &&
        gps.point != null) {
      return (point: gps.point!, headingDegrees: null);
    }
    final confirmed = tracking.latestConfirmedLocation;
    if (confirmed != null &&
        (confirmed.tripId == null || confirmed.tripId == trip.id) &&
        tracking.hasMatchingQualityAt(now)) {
      return (point: confirmed.point, headingDegrees: confirmed.headingDegrees);
    }
    return null;
  }

  void _scheduleRoute(
    DriverTripJourney? journey,
    CanonicalDriverTrip? trip,
    DriverJourneyDetails? details,
    LocationPoint? originPoint,
    List<({int sequence, LocationPoint point, String label})> remainingStops,
    DateTime now,
  ) {
    final remainingStopKey = remainingStops.map((s) => s.sequence).join(',');
    final hasOrigin = originPoint != null;
    final key = trip == null
        ? null
        : (trip.id, trip.status, remainingStopKey, hasOrigin);
    final sameTripId = identical(journey, _routeOwner) &&
        key != null &&
        _routeTrip != null &&
        key.$1 == _routeTrip!.$1;
    if (!identical(journey, _routeOwner) || key != _routeTrip) {
      _routeOwner = journey;
      _routeTrip = key;
      _routingAt = null;
      _routing = false;
      // Preserve the last valid polyline during same-trip leg/stop updates so
      // it never blinks off while the replacement route is in flight.
      if (!sameTripId) {
        _route = null;
      }
    }
    if (journey == null || trip == null || details == null) {
      return;
    }
    final active = trip.status == DriverTripLifecycleStatus.inProgress;
    final waiting = trip.status == DriverTripLifecycleStatus.driverArrived;
    final fallbackPickupToDest = !active && !waiting && originPoint == null;
    final routeOrigin =
        (waiting || fallbackPickupToDest) ? details.pickup.point : originPoint;
    if (routeOrigin == null ||
        _routing ||
        (_routingAt != null &&
            now.difference(_routingAt!) < const Duration(seconds: 20))) {
      return;
    }
    final useDestinationTarget = active || waiting || fallbackPickupToDest;
    final request = RouteRequest(
      origin: routeOrigin,
      destination: useDestinationTarget
          ? details.destination.point
          : details.pickup.point,
      intermediatePoints: useDestinationTarget
          ? [for (final stop in remainingStops) stop.point]
          : const [],
    );
    if (!request.hasDistinctEndpoints) return;
    _routing = true;
    _routingAt = now;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      var didSucceed = false;
      try {
        if (!_current(journey) || key != _routeTrip) return;
        final read = ref.read(driverJourneyRouteReaderProvider);
        final result = await read(request).timeout(const Duration(seconds: 12));
        if (_current(journey) &&
            key == _routeTrip &&
            journey.progression.trip?.status == trip.status) {
          if (result != null && result.request == request) {
            didSucceed = true;
            setState(() => _route = result);
          }
        }
      } on Object {
        // Keep the last valid route rendered when a background refresh fails,
        // and clear _routingAt below so the next tick retries promptly.
      } finally {
        if (mounted && identical(_routeOwner, journey) && key == _routeTrip) {
          _routing = false;
          if (!didSucceed) {
            _routingAt = null;
          }
        }
      }
    });
  }

  Future<void> _cancel(DriverTripJourney journey) async {
    final displayed = journey.progression.trip;
    final confirmed = await showHeritageCancellationSheet(
      context: context,
      title: _t('Cancel this trip?', 'إلغاء هذه الرحلة؟'),
      message: _t(
        "The passenger will be notified. Go back online on Home when you're ready for new requests.",
        'سيتم إشعار الراكب. عد للاتصال من الصفحة الرئيسية عندما تكون جاهزاً لطلبات جديدة.',
      ),
      confirmLabel: _t('Yes, cancel trip', 'نعم، إلغاء الرحلة'),
      keepLabel: _t('Keep ride', 'متابعة الرحلة'),
    );
    final current = journey.progression.trip;
    if (confirmed != null &&
        _current(journey) &&
        displayed != null &&
        current?.id == displayed.id &&
        current?.version == displayed.version) {
      await journey.progression.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    // A confirmation dialog overlays the page. Keep its route owner alive
    // while the dialog is open, but _current still guards dispatch.
    final foreground = _foreground &&
        (ModalRoute.isCurrentOf(context) != false || _confirmingCancellation);
    final journey = ref.watch(driverTripJourneyProvider(foreground));
    final progression = journey?.progression;
    final trip = progression?.trip;
    final status = trip?.status;
    final path = status == null ? null : driverJourneyPath(status);
    final details = path == null ? null : journey?.details;
    final active = status == DriverTripLifecycleStatus.inProgress;
    final waiting = status == DriverTripLifecycleStatus.driverArrived;
    final canonicalStops = trip?.stops ?? const <CanonicalTripStop>[];
    final unreachedCanonicalStops = [
      for (final stop in canonicalStops)
        if (!stop.reached) stop,
    ];
    final remainingStops = canonicalStops.isNotEmpty
        ? [
            for (final stop in unreachedCanonicalStops)
              (
                sequence: stop.sequence,
                point: stop.point,
                label: stop.label?.isNotEmpty == true
                    ? stop.label!
                    : _t('Stop ${stop.sequence}', 'المحطة ${stop.sequence}'),
              ),
          ]
        : [
            for (var i = 0; i < (details?.stops.length ?? 0); i++)
              (
                sequence: i + 1,
                point: details!.stops[i].point,
                label: details.stops[i].label.isNotEmpty
                    ? details.stops[i].label
                    : _t('Stop ${i + 1}', 'المحطة ${i + 1}'),
              ),
          ];
    CanonicalTripStop? nextStop;
    if (active && unreachedCanonicalStops.isNotEmpty) {
      nextStop = unreachedCanonicalStops.first;
    }
    final now = DateTime.now().toUtc();
    final tracking = ref.watch(driverTrackingControllerProvider);
    final gps = ref.watch(currentLocationControllerProvider);
    if (journey != null &&
        trip != null &&
        (path == null || gps.permission == LocationPermissionStatus.granted) &&
        _trackingStage != (journey, trip.id, trip.status)) {
      _trackingStage = (journey, trip.id, trip.status);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_current(journey)) {
          final currentTracking = ref.read(driverTrackingControllerProvider);
          final publisher = ref.read(driverTrackingControllerProvider.notifier);
          unawaited(path != null &&
                  currentTracking.status == DriverTrackingStatus.stopped
              ? publisher.start()
              : publisher.synchronizeCanonicalState());
        }
      });
    }
    final fix = gps.permission == LocationPermissionStatus.granted
        ? _ownedFix(tracking, path == null ? null : trip, now)
        : null;
    final displayOrigin =
        _displayOrigin(tracking, gps, path == null ? null : trip, fix, now);
    final cashEnabled = active && ref.watch(driverCashRuntimeEnabledProvider);
    final palette = HeritageHomePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (journey != null &&
        trip != null &&
        path != null &&
        GoRouterState.of(context).uri.path != path) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_current(journey) && identical(journey.progression.trip, trip)) {
          context.go(path);
        }
      });
    }
    _scheduleRoute(
      journey,
      path == null ? null : trip,
      details,
      displayOrigin?.point,
      remainingStops,
      now,
    );
    final route = (displayOrigin != null ||
            waiting ||
            status == DriverTripLifecycleStatus.accepted ||
            status == DriverTripLifecycleStatus.driverArriving)
        ? _route
        : null;
    final arrival = details?.arrivedAt;
    final elapsed = waiting && arrival != null && !arrival.isAfter(now)
        ? now.difference(arrival)
        : null;
    final place = active ? details?.destination : details?.pickup;
    final action = switch (status) {
      DriverTripLifecycleStatus.accepted =>
        _t('Head to pickup', 'التوجه لنقطة الانطلاق'),
      DriverTripLifecycleStatus.driverArriving =>
        _t('I’ve arrived', 'لقد وصلت'),
      DriverTripLifecycleStatus.driverArrived => _t('Start trip', 'بدء الرحلة'),
      DriverTripLifecycleStatus.inProgress =>
        _t('Complete trip', 'إنهاء الرحلة'),
      _ => null,
    };
    final headline = waiting
        ? _t('Waiting for passenger', 'بانتظار الراكب')
        : active
            ? _t('Trip in progress', 'الرحلة جارية')
            : status == DriverTripLifecycleStatus.accepted
                ? _t('Trip accepted · Ready to head to pickup',
                    'تم قبول الرحلة · جاهز للتوجه للراكب')
                : status == DriverTripLifecycleStatus.driverArriving
                    ? _t('Heading to pickup', 'في الطريق لنقطة الانطلاق')
                    : path != null
                        ? _t('Navigate to pickup', 'التوجه لنقطة الانطلاق')
                        : _t('Assigned trip', 'الرحلة المعينة');
    final useGoogleMap = EnvConfig.googleMapsEnabled;
    final targetPoint =
        active ? details?.destination.point : details?.pickup.point;
    final useDestinationNavigation = active || waiting;
    final navigationTarget = useDestinationNavigation
        ? details?.destination.point
        : details?.pickup.point;
    final navigationWaypoints = useDestinationNavigation && details != null
        ? [for (final stop in remainingStops) stop.point]
        : const <LocationPoint>[];
    final passengerName = _nonEmpty(details?.passengerName);
    final passengerPhone = _nonEmpty(details?.passengerPhone);
    final hasAnyPassengerInfo = passengerName != null || passengerPhone != null;
    final etaClock = route == null
        ? null
        : _formatClockTime(
            now.toLocal().add(Duration(seconds: route.durationSeconds)),
          );
    final metrics = route == null
        ? null
        : _t(
            '${(route.durationSeconds / 60).ceil()} min · ${(route.distanceMeters / 1000).toStringAsFixed(1)} km · $etaClock',
            '${(route.durationSeconds / 60).ceil()} د · ${(route.distanceMeters / 1000).toStringAsFixed(1)} كم · $etaClock',
          );

    final isTerminalEnded = path == null &&
        journey?.checked == true &&
        progression?.unverified != true;
    if (isTerminalEnded) {
      final isCompleted = status == DriverTripLifecycleStatus.completed;
      return Scaffold(
        backgroundColor: palette.bg,
        body: HeritageTripEndedView(
          title: _terminalTitle(status),
          message: _terminalMessage(status),
          primaryLabel: _t('Driver Home', 'الصفحة الرئيسية للسائق'),
          onPrimary: () => context.go('/driver/home'),
          isCancelled: !isCompleted,
          icon: switch (status) {
            DriverTripLifecycleStatus.completed =>
              Icons.check_circle_outline_rounded,
            DriverTripLifecycleStatus.cancelledByRider ||
            DriverTripLifecycleStatus.cancelledByDriver ||
            DriverTripLifecycleStatus.cancelledByAdmin =>
              Icons.cancel_outlined,
            _ => Icons.info_outline_rounded,
          },
        ),
      );
    }

    final aquaText = isDark ? palette.aqua : const Color(0xFF146B70);
    final showStopPrimary = active &&
        nextStop != null &&
        journey != null &&
        journey.port is CanonicalTripStopCommandPort;
    final showFooter = (action != null && journey != null) || path == null;
    final bannerAccent = waiting || active ? palette.aqua : palette.iris;
    final bannerBg = isDark ? const Color(0xFF1E1B34) : const Color(0xFF242233);
    final fareFils = details?.currentFareFils;
    final fareBadgeText = fareFils != null && fareFils > 0
        ? _formatFareFils(fareFils)
        : _t('Cash ride', 'رحلة نقدية');
    final primaryEnabled = active
        ? cashEnabled &&
            progression != null &&
            !progression.unverified &&
            !progression.busy &&
            trip != null
        : progression?.canAdvance == true;
    final permissionDenied =
        gps.permission == LocationPermissionStatus.denied ||
            gps.permission == LocationPermissionStatus.permanentlyDenied;
    final showGpsRetry =
        permissionDenied || (fix == null && displayOrigin == null);

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (useGoogleMap)
                    GoogleDriverTripJourneyMap(
                      tripId: trip?.id ?? '',
                      active: active,
                      driverPoint: displayOrigin?.point,
                      headingDegrees: displayOrigin?.headingDegrees,
                      targetPoint: targetPoint,
                      targetLabel: place?.label ??
                          _t(
                            active ? 'Destination' : 'Pickup',
                            active ? 'الوجهة' : 'نقطة الانطلاق',
                          ),
                      pickupPoint: details?.pickup.point,
                      destinationPoint: details?.destination.point,
                      stops: (active || waiting) && details != null
                          ? [
                              for (final stop in remainingStops)
                                GoogleDriverJourneyStop(
                                  sequence: stop.sequence,
                                  point: stop.point,
                                  label: stop.label,
                                ),
                            ]
                          : const [],
                      routeGeometry: route?.geometry ?? const [],
                      routeColor: palette.iris,
                      myLocationEnabled:
                          gps.permission == LocationPermissionStatus.granted,
                      recenterTrigger: _recenter,
                      driverLabel: _t('Your location', 'موقعك'),
                      pickupLabel: _t('Pickup', 'نقطة الانطلاق'),
                      destinationLabel: _t('Destination', 'الوجهة'),
                      mapPadding: EdgeInsets.only(
                        top: 88,
                        bottom: _collapsed ? 16 : 24,
                      ),
                    )
                  else
                    HeritageTripMap(
                      isEnRoute: active,
                      showSchematicLabels: false,
                      animateDriverPosition: false,
                      pickupPoint: details?.pickup.point,
                      destinationPoint: details?.destination.point,
                      stopPoints: (active || waiting) && details != null
                          ? [for (final stop in remainingStops) stop.point]
                          : const [],
                      stopNumbers: (active || waiting) && details != null
                          ? [for (final stop in remainingStops) stop.sequence]
                          : null,
                      routeGeometry: route?.geometry,
                      driverPoint: displayOrigin?.point,
                      driverHeadingDegrees: displayOrigin?.headingDegrees,
                      bottomSheetFraction: 0,
                      recenterTrigger: _recenter,
                    ),
                  PositionedDirectional(
                    top: 12,
                    start: 14,
                    end: 14,
                    child: Semantics(
                      liveRegion: waiting,
                      child: Container(
                        decoration: BoxDecoration(
                          color: bannerBg,
                          borderRadius: BorderRadius.circular(20),
                          border:
                              isDark ? Border.all(color: palette.line) : null,
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x42141224),
                              offset: Offset(0, 10),
                              blurRadius: 28,
                            ),
                          ],
                        ),
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          14,
                          13,
                          14,
                          13,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: bannerAccent.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                waiting
                                    ? Icons.person_pin_circle_rounded
                                    : active
                                        ? Icons.navigation_rounded
                                        : status ==
                                                DriverTripLifecycleStatus
                                                    .accepted
                                            ? Icons.flag_rounded
                                            : Icons.directions_car_rounded,
                                size: 22,
                                color: waiting || active
                                    ? HeritageHomePalette.dark.aqua
                                    : HeritageHomePalette.dark.iris,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      _StatusGlowDot(
                                        color: waiting || active
                                            ? HeritageHomePalette.dark.aqua
                                            : HeritageHomePalette.dark.iris,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          headline,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: _fontFamily,
                                            fontFamilyFallback: AppTextStyles
                                                .fontFamilyFallback,
                                            color: const Color(0xFFF8F5F0),
                                            fontSize: 17,
                                            fontWeight: FontWeight.w800,
                                            height: 1.2,
                                            letterSpacing: _isArabic ? 0 : -0.2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!waiting && metrics != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      metrics,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: _fontFamily,
                                        fontFamilyFallback:
                                            AppTextStyles.fontFamilyFallback,
                                        color: const Color(0xFFF8F5F0)
                                            .withValues(alpha: 0.88),
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (elapsed != null) ...[
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: HeritageHomePalette.light.aqua
                                      .withValues(alpha: 0.24),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: HeritageHomePalette.dark.aqua
                                        .withValues(alpha: 0.36),
                                  ),
                                ),
                                child: Text(
                                  '${elapsed.inMinutes.toString().padLeft(2, '0')}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}',
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(
                                    fontFamily: AppTextStyles.fontFamily,
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!useGoogleMap)
                    PositionedDirectional(
                      start: 14,
                      bottom: 14,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: palette.line),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 5),
                          child: Text(
                            _t('Schematic map', 'خريطة توضيحية'),
                            style: TextStyle(
                              fontFamily: _fontFamily,
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
                              color: palette.secondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (navigationTarget != null ||
                      displayOrigin != null ||
                      (useGoogleMap &&
                          (details?.pickup.point != null ||
                              details?.destination.point != null ||
                              targetPoint != null)))
                    PositionedDirectional(
                      end: 14,
                      bottom: 12,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (navigationTarget != null) ...[
                            Material(
                              color: palette.surface,
                              borderRadius: BorderRadius.circular(999),
                              elevation: 2,
                              child: InkWell(
                                key: const ValueKey('driver-journey-navigate'),
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => unawaited(
                                  _openExternalNavigation(
                                    navigationTarget,
                                    waypoints: navigationWaypoints,
                                  ),
                                ),
                                child: Container(
                                  height: 44,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: palette.line),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.navigation_rounded,
                                        size: 18,
                                        color: palette.iris,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        _t('Navigate', 'الملاحة'),
                                        style: TextStyle(
                                          fontFamily: _fontFamily,
                                          fontFamilyFallback:
                                              AppTextStyles.fontFamilyFallback,
                                          color: palette.ink,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          if (displayOrigin != null ||
                              (useGoogleMap &&
                                  (details?.pickup.point != null ||
                                      details?.destination.point != null ||
                                      targetPoint != null)))
                            Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                boxShadow: palette.shadowIris,
                              ),
                              child: Material(
                                color: palette.iris,
                                shape: const CircleBorder(),
                                child: IconButton(
                                  tooltip: _t('Recenter', 'توسيط الخريطة'),
                                  onPressed: () => setState(() => _recenter++),
                                  icon: const Icon(
                                    Icons.my_location_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .52,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: palette.bg,
                  border: Border(top: BorderSide(color: palette.line)),
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(26)),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? const Color(0x66080614)
                          : const Color(0x1F242233),
                      offset: const Offset(0, -10),
                      blurRadius: 30,
                    ),
                  ],
                ),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragEnd: (details) {
                          final velocity = details.primaryVelocity ?? 0;
                          if (velocity > 150 && !_collapsed) {
                            setState(() => _collapsed = true);
                          } else if (velocity < -150 && _collapsed) {
                            setState(() => _collapsed = false);
                          }
                        },
                        onTap: () => setState(() => _collapsed = !_collapsed),
                        child: Padding(
                          padding: _collapsed
                              ? const EdgeInsetsDirectional.fromSTEB(
                                  16, 6, 16, 8)
                              : const EdgeInsetsDirectional.fromSTEB(
                                  20, 8, 20, 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 36,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: palette.line,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              const SizedBox(height: 6),
                              if (_collapsed)
                                Row(
                                  children: [
                                    if (path != null) ...[
                                      Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: palette.soft,
                                          border: Border.all(
                                            color: palette.iris
                                                .withValues(alpha: 0.16),
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: passengerName != null
                                            ? Text(
                                                _initials(passengerName),
                                                style: TextStyle(
                                                  fontFamily: _fontFamily,
                                                  fontFamilyFallback:
                                                      AppTextStyles
                                                          .fontFamilyFallback,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: palette.iris,
                                                ),
                                              )
                                            : Icon(
                                                Icons.person_outline_rounded,
                                                size: 16,
                                                color: palette.iris,
                                              ),
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Text(
                                          passengerName ??
                                              _t('Passenger', 'الراكب'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: _fontFamily,
                                            fontFamilyFallback: AppTextStyles
                                                .fontFamilyFallback,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: palette.ink,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: palette.aqua.withValues(
                                            alpha: isDark ? 0.18 : 0.13,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: palette.aqua
                                                .withValues(alpha: 0.24),
                                          ),
                                        ),
                                        child: Text(
                                          fareBadgeText,
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontFamily: _fontFamily,
                                            fontFamilyFallback: AppTextStyles
                                                .fontFamilyFallback,
                                            color: aquaText,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                    ] else
                                      const Spacer(),
                                    Semantics(
                                      button: true,
                                      label: _t('Expand ride options',
                                          'عرض خيارات الرحلة'),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: palette.chipBg,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border:
                                              Border.all(color: palette.line),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              _t('Expand', 'التفاصيل'),
                                              style: TextStyle(
                                                fontFamily: _fontFamily,
                                                fontFamilyFallback:
                                                    AppTextStyles
                                                        .fontFamilyFallback,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: palette.secondary,
                                              ),
                                            ),
                                            const SizedBox(width: 2),
                                            Icon(
                                              Icons.keyboard_arrow_up_rounded,
                                              size: 16,
                                              color: palette.secondary,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              else
                                Row(
                                  children: [
                                    Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 18,
                                      color: palette.secondary,
                                    ),
                                    const SizedBox(width: 4),
                                    Semantics(
                                      button: true,
                                      label: _t('Collapse ride options',
                                          'طي خيارات الرحلة'),
                                      child: Text(
                                        _t('Hide details', 'إخفاء التفاصيل'),
                                        style: TextStyle(
                                          fontFamily: _fontFamily,
                                          fontFamilyFallback:
                                              AppTextStyles.fontFamilyFallback,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: palette.secondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (!_collapsed)
                        Flexible(
                          child: SingleChildScrollView(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                                20, 4, 20, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (path != null) ...[
                                  // Passenger Header Row (.drv-passenger-row)
                                  Container(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    margin: const EdgeInsets.only(bottom: 12),
                                    decoration: BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(color: palette.line),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              width: 46,
                                              height: 46,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: palette.soft,
                                                border: Border.all(
                                                  color: palette.iris
                                                      .withValues(alpha: 0.16),
                                                ),
                                              ),
                                              alignment: Alignment.center,
                                              child: passengerName != null
                                                  ? Text(
                                                      _initials(passengerName),
                                                      style: TextStyle(
                                                        fontFamily: _fontFamily,
                                                        fontFamilyFallback:
                                                            AppTextStyles
                                                                .fontFamilyFallback,
                                                        fontSize: 16,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: palette.iris,
                                                      ),
                                                    )
                                                  : Icon(
                                                      Icons
                                                          .person_outline_rounded,
                                                      size: 22,
                                                      color: palette.iris,
                                                    ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: hasAnyPassengerInfo
                                                  ? Text(
                                                      passengerName ??
                                                          _t('Passenger',
                                                              'الراكب'),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontFamily: _fontFamily,
                                                        fontFamilyFallback:
                                                            AppTextStyles
                                                                .fontFamilyFallback,
                                                        fontSize: 16,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: palette.ink,
                                                      ),
                                                    )
                                                  : Text(
                                                      _t(
                                                        'Passenger details unavailable',
                                                        'بيانات الراكب غير متاحة',
                                                      ),
                                                      style: TextStyle(
                                                        fontFamily: _fontFamily,
                                                        fontFamilyFallback:
                                                            AppTextStyles
                                                                .fontFamilyFallback,
                                                        fontSize: 13.5,
                                                        color:
                                                            palette.secondary,
                                                      ),
                                                    ),
                                            ),
                                            const SizedBox(width: 10),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 7,
                                              ),
                                              decoration: BoxDecoration(
                                                color: palette.aqua.withValues(
                                                  alpha: isDark ? 0.18 : 0.13,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                border: Border.all(
                                                  color: palette.aqua
                                                      .withValues(alpha: 0.24),
                                                ),
                                              ),
                                              child: Text(
                                                fareBadgeText,
                                                maxLines: 1,
                                                style: TextStyle(
                                                  fontFamily: _fontFamily,
                                                  fontFamilyFallback:
                                                      AppTextStyles
                                                          .fontFamilyFallback,
                                                  color: aquaText,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (passengerPhone != null) ...[
                                          const SizedBox(height: 10),
                                          _contactRow(
                                            palette,
                                            isDark,
                                            passengerPhone,
                                            tooltip: _t(
                                              'Copy phone',
                                              'نسخ رقم الهاتف',
                                            ),
                                            copiedMessage: _t(
                                              'Phone copied',
                                              'تم نسخ رقم الهاتف',
                                            ),
                                            callPhone: passengerPhone,
                                            callTooltip: _t(
                                              'Call passenger',
                                              'الاتصال بالراكب',
                                            ),
                                          ),
                                        ] else ...[
                                          const SizedBox(height: 8),
                                          Text(
                                            _t(
                                              'Phone number unavailable',
                                              'رقم الهاتف غير متاح',
                                            ),
                                            style: TextStyle(
                                              fontFamily: _fontFamily,
                                              fontFamilyFallback: AppTextStyles
                                                  .fontFamilyFallback,
                                              fontSize: 13,
                                              color: palette.secondary,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  // Aqua arrival notice (.drv-arrived-notice)
                                  if (waiting) ...[
                                    Container(
                                      padding:
                                          const EdgeInsetsDirectional.fromSTEB(
                                        13,
                                        11,
                                        13,
                                        11,
                                      ),
                                      margin: const EdgeInsets.only(bottom: 12),
                                      decoration: BoxDecoration(
                                        color: palette.aqua.withValues(
                                          alpha: isDark ? 0.18 : 0.13,
                                        ),
                                        borderRadius: BorderRadius.circular(13),
                                        border: Border.all(
                                          color: palette.aqua
                                              .withValues(alpha: 0.24),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.check_circle_outline_rounded,
                                            size: 18,
                                            color: palette.aqua,
                                          ),
                                          const SizedBox(width: 9),
                                          Expanded(
                                            child: Text(
                                              _t(
                                                'Passenger notified of your arrival',
                                                'تم إشعار الراكب بوصولك',
                                              ),
                                              style: TextStyle(
                                                fontFamily: _fontFamily,
                                                fontFamilyFallback:
                                                    AppTextStyles
                                                        .fontFamilyFallback,
                                                color: aquaText,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (elapsed == null)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 8),
                                        child: Text(
                                          _t(
                                            'Arrival time unavailable',
                                            'وقت الوصول غير متاح',
                                          ),
                                          style: TextStyle(
                                            fontFamily: _fontFamily,
                                            fontFamilyFallback: AppTextStyles
                                                .fontFamilyFallback,
                                            color: palette.secondary,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ),
                                  ],
                                  // Unified 2-color Heritage Route Card
                                  if (details != null) ...[
                                    HeritageRouteSummaryCard(
                                      pickupLabel:
                                          details.pickup.label.isNotEmpty
                                              ? details.pickup.label
                                              : _t('Pickup unavailable',
                                                  'نقطة الانطلاق غير متاحة'),
                                      destinationLabel:
                                          details.destination.label.isNotEmpty
                                              ? details.destination.label
                                              : _t('Destination unavailable',
                                                  'الوجهة غير متاحة'),
                                      stopLabels: active &&
                                              canonicalStops.isNotEmpty
                                          ? const []
                                          : [
                                              for (final stop in details.stops)
                                                stop.label.isNotEmpty
                                                    ? stop.label
                                                    : _t('Intermediate stop',
                                                        'محطة وسيطة'),
                                            ],
                                      highlightDestination: active,
                                    ),
                                    if (active &&
                                        canonicalStops.isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsetsDirectional
                                            .fromSTEB(
                                          12,
                                          6,
                                          12,
                                          8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: palette.surface,
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          border:
                                              Border.all(color: palette.line),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            for (var i = 0;
                                                i < canonicalStops.length;
                                                i++) ...[
                                              if (i > 0)
                                                Divider(
                                                    height: 1,
                                                    color: palette.line),
                                              _stopRow(
                                                palette,
                                                canonicalStops[i],
                                                isNext: nextStop?.sequence ==
                                                    canonicalStops[i].sequence,
                                                aquaText: aquaText,
                                              ),
                                            ],
                                            if (_stopUnverified)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 6),
                                                child: Text(
                                                  _t(
                                                    'Stop confirmation could not be verified. Check trip status before retrying.',
                                                    'تعذر التحقق من تأكيد المحطة. تحقق من حالة الرحلة قبل إعادة المحاولة.',
                                                  ),
                                                  style: TextStyle(
                                                    fontFamily: _fontFamily,
                                                    fontFamilyFallback:
                                                        AppTextStyles
                                                            .fontFamilyFallback,
                                                    color: palette.coral,
                                                    fontSize: 12.5,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                  if (showGpsRetry)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: TextButton.icon(
                                        onPressed: _requestingGps
                                            ? null
                                            : () =>
                                                unawaited(_enableGps(journey)),
                                        icon: Icon(
                                          permissionDenied
                                              ? Icons.location_off_rounded
                                              : Icons.gps_not_fixed_rounded,
                                          size: 17,
                                          color: permissionDenied
                                              ? palette.coral
                                              : palette.secondary,
                                        ),
                                        label: Text(
                                          permissionDenied
                                              ? _t('Location permission denied',
                                                  'إذن الموقع مرفوض')
                                              : _t(
                                                  'No current GPS fix · Retry sharing',
                                                  'لا يوجد موقع حالي · إعادة محاولة المشاركة',
                                                ),
                                          style: TextStyle(
                                            fontFamily: _fontFamily,
                                            fontFamilyFallback: AppTextStyles
                                                .fontFamilyFallback,
                                            color: permissionDenied
                                                ? palette.coral
                                                : palette.secondary,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                                if (journey != null && !journey.checked)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    child: LinearProgressIndicator(
                                      color: palette.iris,
                                      backgroundColor: palette.soft,
                                    ),
                                  )
                                else if (progression?.unverified == true) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    padding:
                                        const EdgeInsetsDirectional.fromSTEB(
                                      14,
                                      12,
                                      14,
                                      12,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          palette.coral.withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: palette.coral
                                            .withValues(alpha: 0.25),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Text(
                                          _t('Trip status could not be confirmed.',
                                              'تعذر التحقق من حالة الرحلة.'),
                                          style: TextStyle(
                                            fontFamily: _fontFamily,
                                            fontFamilyFallback: AppTextStyles
                                                .fontFamilyFallback,
                                            color: palette.coral,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Align(
                                          alignment:
                                              AlignmentDirectional.centerStart,
                                          child: TextButton(
                                            onPressed: progression?.refresh,
                                            style: TextButton.styleFrom(
                                              foregroundColor: palette.iris,
                                              padding: EdgeInsets.zero,
                                              minimumSize: const Size(0, 34),
                                            ),
                                            child: Text(
                                              _t('Check trip status',
                                                  'تحقق من حالة الرحلة'),
                                              style: TextStyle(
                                                fontFamily: _fontFamily,
                                                fontFamilyFallback:
                                                    AppTextStyles
                                                        .fontFamilyFallback,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      if (showFooter)
                        Container(
                          padding: _collapsed
                              ? const EdgeInsetsDirectional.fromSTEB(
                                  16, 0, 16, 12)
                              : const EdgeInsetsDirectional.fromSTEB(
                                  20, 10, 20, 14),
                          decoration: BoxDecoration(
                            color: palette.bg,
                            border: _collapsed
                                ? null
                                : Border(top: BorderSide(color: palette.line)),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (showStopPrimary) ...[
                                Container(
                                  height: _collapsed ? 50 : 54,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    boxShadow: !_confirmingStop &&
                                            progression?.busy != true &&
                                            progression?.unverified != true
                                        ? palette.shadowIris
                                        : null,
                                  ),
                                  child: FilledButton.icon(
                                    key: const ValueKey(
                                      'driver-journey-confirm-stop',
                                    ),
                                    onPressed: _confirmingStop ||
                                            progression?.busy == true ||
                                            progression?.unverified == true
                                        ? null
                                        : () => unawaited(
                                              _confirmStopReached(
                                                journey,
                                                trip!,
                                                nextStop!,
                                              ),
                                            ),
                                    style: FilledButton.styleFrom(
                                      minimumSize:
                                          Size(0, _collapsed ? 50 : 54),
                                      elevation: 0,
                                      backgroundColor: palette.iris,
                                      disabledBackgroundColor:
                                          palette.iris.withValues(alpha: 0.45),
                                      foregroundColor: Colors.white,
                                      disabledForegroundColor:
                                          Colors.white.withValues(alpha: 0.85),
                                      shape: const StadiumBorder(),
                                    ),
                                    icon: _confirmingStop
                                        ? const SizedBox.square(
                                            dimension: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.check_circle_outline_rounded,
                                            size: 20,
                                          ),
                                    label: Text(
                                      _t(
                                        'Confirm stop ${nextStop.sequence} reached',
                                        'تأكيد الوصول للمحطة ${nextStop.sequence}',
                                      ),
                                      style: TextStyle(
                                        fontFamily: _fontFamily,
                                        fontFamilyFallback:
                                            AppTextStyles.fontFamilyFallback,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                if (!_collapsed) const SizedBox(height: 8),
                              ],
                              if (action != null && journey != null) ...[
                                if (showStopPrimary) ...[
                                  if (!_collapsed)
                                    OutlinedButton(
                                      key: const ValueKey(
                                          'driver-journey-primary'),
                                      onPressed: active &&
                                              cashEnabled &&
                                              progression != null &&
                                              !progression.unverified &&
                                              !progression.busy &&
                                              trip != null
                                          ? () {
                                              if (_current(journey)) {
                                                context.push(
                                                  '/driver/canonical-trip',
                                                  extra:
                                                      DriverCompletionHandoff(
                                                          trip.id),
                                                );
                                              }
                                            }
                                          : null,
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 46),
                                        foregroundColor: palette.ink,
                                        backgroundColor: palette.surface,
                                        side: BorderSide(color: palette.line),
                                        shape: const StadiumBorder(),
                                      ),
                                      child: Text(
                                        action,
                                        style: TextStyle(
                                          fontFamily: _fontFamily,
                                          fontFamilyFallback:
                                              AppTextStyles.fontFamilyFallback,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                ] else
                                  Container(
                                    height: _collapsed ? 50 : 54,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      boxShadow: primaryEnabled
                                          ? palette.shadowIris
                                          : null,
                                    ),
                                    child: FilledButton(
                                      key: const ValueKey(
                                          'driver-journey-primary'),
                                      onPressed: active
                                          ? cashEnabled &&
                                                  progression != null &&
                                                  !progression.unverified &&
                                                  !progression.busy &&
                                                  trip != null
                                              ? () {
                                                  if (_current(journey)) {
                                                    context.push(
                                                      '/driver/canonical-trip',
                                                      extra:
                                                          DriverCompletionHandoff(
                                                        trip.id,
                                                      ),
                                                    );
                                                  }
                                                }
                                              : null
                                          : progression?.canAdvance == true
                                              ? () {
                                                  if (_current(journey)) {
                                                    unawaited(
                                                        progression!.advance());
                                                  }
                                                }
                                              : null,
                                      style: FilledButton.styleFrom(
                                        minimumSize:
                                            Size(0, _collapsed ? 50 : 54),
                                        elevation: 0,
                                        backgroundColor: palette.iris,
                                        disabledBackgroundColor: palette.iris
                                            .withValues(alpha: 0.45),
                                        foregroundColor: Colors.white,
                                        disabledForegroundColor: Colors.white
                                            .withValues(alpha: 0.85),
                                        shape: const StadiumBorder(),
                                      ),
                                      child: progression?.busy == true
                                          ? Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const SizedBox.square(
                                                  dimension: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Flexible(
                                                  child: Text(
                                                    action,
                                                    style: TextStyle(
                                                      fontFamily: _fontFamily,
                                                      fontFamilyFallback:
                                                          AppTextStyles
                                                              .fontFamilyFallback,
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            )
                                          : Text(
                                              action,
                                              style: TextStyle(
                                                fontFamily: _fontFamily,
                                                fontFamilyFallback:
                                                    AppTextStyles
                                                        .fontFamilyFallback,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                    ),
                                  ),
                                if (active && !cashEnabled)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                      _t(
                                        'Cash completion is unavailable in this environment.',
                                        'إنهاء الرحلة النقدية غير متاح في هذه البيئة.',
                                      ),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily: _fontFamily,
                                        fontFamilyFallback:
                                            AppTextStyles.fontFamilyFallback,
                                        fontSize: 12.5,
                                        color: palette.secondary,
                                      ),
                                    ),
                                  ),
                                if (!_collapsed && active)
                                  TextButton.icon(
                                    key: const ValueKey(
                                      'driver-journey-safety-support',
                                    ),
                                    style: TextButton.styleFrom(
                                      foregroundColor: palette.secondary,
                                      minimumSize: const Size(0, 42),
                                    ),
                                    onPressed: () =>
                                        context.push('/driver/support'),
                                    icon: Icon(
                                      Icons.shield_outlined,
                                      size: 18,
                                      color: palette.iris,
                                    ),
                                    label: Text(
                                      _t('Safety & support', 'السلامة والدعم'),
                                      style: TextStyle(
                                        fontFamily: _fontFamily,
                                        fontFamilyFallback:
                                            AppTextStyles.fontFamilyFallback,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                if (!_collapsed &&
                                    !active &&
                                    progression?.canCancel == true)
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      foregroundColor: palette.coral,
                                      minimumSize: const Size(0, 42),
                                    ),
                                    onPressed: _confirmingCancellation ||
                                            progression?.busy == true
                                        ? null
                                        : () async {
                                            setState(
                                              () => _confirmingCancellation =
                                                  true,
                                            );
                                            try {
                                              await _cancel(journey);
                                            } finally {
                                              if (mounted) {
                                                setState(
                                                  () =>
                                                      _confirmingCancellation =
                                                          false,
                                                );
                                              }
                                            }
                                          },
                                    child: Text(
                                      _t('Cancel ride', 'إلغاء الرحلة'),
                                      style: TextStyle(
                                        fontFamily: _fontFamily,
                                        fontFamilyFallback:
                                            AppTextStyles.fontFamilyFallback,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                              if (path == null)
                                TextButton(
                                  onPressed: () => context.go('/driver/home'),
                                  child: Text(
                                    _t('Driver Home', 'الصفحة الرئيسية للسائق'),
                                    style: TextStyle(
                                      fontFamily: _fontFamily,
                                      fontFamilyFallback:
                                          AppTextStyles.fontFamilyFallback,
                                      fontWeight: FontWeight.w700,
                                      color: palette.iris,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _enableGps(DriverTripJourney? journey) async {
    if (_requestingGps || journey == null || !_current(journey)) return;
    setState(() => _requestingGps = true);
    try {
      final location = ref.read(currentLocationControllerProvider.notifier);
      final current = ref.read(currentLocationControllerProvider);
      if (current.permission == LocationPermissionStatus.permanentlyDenied) {
        await location.openAppSettings();
        return;
      }
      await location.requestPermission();
      if (_current(journey) &&
          ref.read(currentLocationControllerProvider).permission ==
              LocationPermissionStatus.granted) {
        await ref.read(driverTrackingControllerProvider.notifier).start();
      }
    } finally {
      if (mounted) setState(() => _requestingGps = false);
    }
  }

  String _terminalTitle(DriverTripLifecycleStatus? status) => switch (status) {
        DriverTripLifecycleStatus.cancelledByRider =>
          _t('Passenger cancelled the trip', 'ألغى الراكب الرحلة'),
        DriverTripLifecycleStatus.cancelledByDriver =>
          _t('You cancelled the trip', 'ألغيتَ الرحلة'),
        DriverTripLifecycleStatus.cancelledByAdmin =>
          _t('Trip cancelled', 'أُلغيت الرحلة'),
        DriverTripLifecycleStatus.completed =>
          _t('Trip completed', 'اكتملت الرحلة'),
        _ => _t('No active trip', 'لا توجد رحلة نشطة'),
      };

  String _terminalMessage(DriverTripLifecycleStatus? status) =>
      switch (status) {
        DriverTripLifecycleStatus.cancelledByRider =>
          _t('The passenger cancelled the trip.', 'ألغى الراكب الرحلة.'),
        DriverTripLifecycleStatus.cancelledByDriver ||
        DriverTripLifecycleStatus.cancelledByAdmin =>
          _t('The trip was cancelled.', 'أُلغيت الرحلة.'),
        DriverTripLifecycleStatus.completed =>
          _t('This trip is no longer active.', 'هذه الرحلة لم تعد نشطة.'),
        _ => _t('No verified assignment is available.',
            'لا توجد رحلة معينة ومؤكدة.'),
      };

  static String _formatClockTime(DateTime dateTime) {
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _formatFareFils(int fils) {
    final decimals = fils % 10 == 0 ? 2 : 3;
    return '${(fils / 1000).toStringAsFixed(decimals)} ${_t('JOD', 'د.أ')}';
  }

  static String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.characters.take(2).toString().toUpperCase();
    }
    return '${parts.first.characters.first}${parts.last.characters.first}'
        .toUpperCase();
  }

  Future<void> _confirmStopReached(
    DriverTripJourney journey,
    CanonicalDriverTrip trip,
    CanonicalTripStop stop,
  ) async {
    if (_confirmingStop || !_current(journey)) return;
    final port = journey.port;
    if (port is! CanonicalTripStopCommandPort) return;
    final stopPort = port as CanonicalTripStopCommandPort;
    final key =
        'stop-${trip.id}-${stop.sequence}-${trip.version}-${++_stopKeyCounter}';
    setState(() {
      _confirmingStop = true;
      _stopUnverified = false;
    });
    try {
      await stopPort
          .reachTripStop(trip.id, stop.sequence, trip.version, key)
          .timeout(const Duration(seconds: 15));
    } on Object {
      // A response can be lost after commit; reconcile canonically without replay.
    }
    if (!_current(journey)) {
      if (mounted) setState(() => _confirmingStop = false);
      return;
    }
    await journey.progression.refresh();
    if (!mounted) return;
    final updated = journey.progression.trip;
    final confirmed = updated != null &&
        updated.stops.any((s) => s.sequence == stop.sequence && s.reached);
    setState(() {
      _confirmingStop = false;
      _stopUnverified = !confirmed;
    });
  }

  Widget _stopRow(
    HeritageHomePalette palette,
    CanonicalTripStop stop, {
    required bool isNext,
    required Color aquaText,
  }) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(
          stop.reached
              ? Icons.check_circle_rounded
              : Icons.radio_button_unchecked_rounded,
          size: 18,
          color: stop.reached
              ? palette.aqua
              : isNext
                  ? palette.iris
                  : palette.secondary,
        ),
        title: Text(
          stop.label?.isNotEmpty == true
              ? stop.label!
              : _t('Stop ${stop.sequence}', 'المحطة ${stop.sequence}'),
          style: TextStyle(
            fontFamily: _fontFamily,
            fontFamilyFallback: AppTextStyles.fontFamilyFallback,
            fontWeight:
                stop.reached || isNext ? FontWeight.w700 : FontWeight.w500,
            decoration: stop.reached ? TextDecoration.lineThrough : null,
            color: stop.reached ? palette.secondary : palette.ink,
          ),
        ),
        trailing: Text(
          stop.reached
              ? _t('Reached', 'تم الوصول')
              : isNext
                  ? _t('Next', 'التالية')
                  : _t('Pending', 'قيد الانتظار'),
          style: TextStyle(
            fontFamily: _fontFamily,
            fontFamilyFallback: AppTextStyles.fontFamilyFallback,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: stop.reached
                ? aquaText
                : isNext
                    ? palette.iris
                    : palette.secondary,
          ),
        ),
      );

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Widget _contactRow(
    HeritageHomePalette palette,
    bool isDark,
    String value, {
    required String tooltip,
    required String copiedMessage,
    String? callPhone,
    String? callTooltip,
  }) =>
      Row(
        children: [
          Expanded(
            child: callPhone != null
                ? Semantics(
                    button: true,
                    label:
                        callTooltip ?? _t('Call passenger', 'الاتصال بالراكب'),
                    child: Material(
                      color: palette.aqua.withValues(
                        alpha: isDark ? 0.16 : 0.10,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        key: const ValueKey('driver-journey-phone-dial'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => unawaited(_callContact(callPhone)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: palette.aqua.withValues(
                                alpha: isDark ? 0.32 : 0.24,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.phone_outlined,
                                size: 16,
                                color: isDark
                                    ? palette.aqua
                                    : const Color(0xFF146B70),
                              ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  value,
                                  textDirection: TextDirection.ltr,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: _fontFamily,
                                    fontFamilyFallback:
                                        AppTextStyles.fontFamilyFallback,
                                    color: isDark
                                        ? palette.aqua
                                        : const Color(0xFF146B70),
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : Text(
                    value,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: _fontFamily,
                      fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                      color: palette.ink,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          const SizedBox(width: 8),
          IconButton(
            style: IconButton.styleFrom(
              backgroundColor: palette.soft,
              foregroundColor: palette.iris,
              minimumSize: const Size(44, 44),
              fixedSize: const Size(44, 44),
              shape: const CircleBorder(),
              padding: EdgeInsets.zero,
            ),
            tooltip: tooltip,
            onPressed: () => unawaited(_copyContact(value, copiedMessage)),
            icon: const Icon(Icons.copy_rounded, size: 20),
          ),
          if (callPhone != null) ...[
            const SizedBox(width: 10),
            IconButton(
              key: const ValueKey('driver-journey-call-rider'),
              style: IconButton.styleFrom(
                backgroundColor: palette.aqua.withValues(
                  alpha: isDark ? 0.22 : 0.14,
                ),
                foregroundColor:
                    isDark ? palette.aqua : const Color(0xFF146B70),
                minimumSize: const Size(48, 48),
                fixedSize: const Size(48, 48),
                shape: const CircleBorder(),
                padding: EdgeInsets.zero,
              ),
              tooltip: callTooltip ?? _t('Call passenger', 'الاتصال بالراكب'),
              onPressed: () => unawaited(_callContact(callPhone)),
              icon: const Icon(Icons.call_rounded, size: 22),
            ),
          ],
        ],
      );

  Future<void> _openExternalNavigation(
    LocationPoint target, {
    List<LocationPoint> waypoints = const [],
  }) async {
    final uri = buildDriverExternalNavigationUri(
      destination: target,
      waypoints: waypoints,
    );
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
                _t(
                  'Could not open navigation app.',
                  'تعذر فتح تطبيق الملاحة.',
                ),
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
              _t(
                'Could not open navigation app.',
                'تعذر فتح تطبيق الملاحة.',
              ),
            ),
          ),
        );
    }
  }

  Future<void> _callContact(String phone) async {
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
                _t(
                  'Could not open the phone dialer.',
                  'تعذر فتح تطبيق الهاتف.',
                ),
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
              _t(
                'Could not open the phone dialer.',
                'تعذر فتح تطبيق الهاتف.',
              ),
            ),
          ),
        );
    }
  }

  Future<void> _copyContact(String value, String message) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _StatusGlowDot extends StatelessWidget {
  const _StatusGlowDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.35),
            spreadRadius: 3.5,
          ),
        ],
      ),
    );
  }
}
