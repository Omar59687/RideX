import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/driver_location.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/driver_tracking_providers.dart';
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
  GoogleMapController? _mapController;
  DriverTripJourney? _routeOwner;
  (String, int)? _routeTrip;
  DateTime? _routingAt;
  RouteResult? _route;
  bool _routing = false;
  bool _confirmingCancellation = false;
  bool _confirmingStop = false;
  bool _stopUnverified = false;
  int _stopKeyCounter = 0;
  bool _requestingGps = false;
  (DriverTripJourney, String, DriverTripLifecycleStatus)? _trackingStage;
  DateTime? _routePublishedAt;

  String _t(String en, String ar) =>
      Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_foreground) setState(() {});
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
    _mapController?.dispose();
    _mapController = null;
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

  void _scheduleRoute(
    DriverTripJourney? journey,
    CanonicalDriverTrip? trip,
    DriverJourneyDetails? details,
    SavedDriverLocation? fix,
    DateTime now,
  ) {
    final key = trip == null ? null : (trip.id, trip.version);
    if (!identical(journey, _routeOwner) || key != _routeTrip) {
      _routeOwner = journey;
      _routeTrip = key;
      _routingAt = null;
      _route = null;
      _routePublishedAt = null;
      _routing = false;
    }
    if (journey == null ||
        trip == null ||
        details == null ||
        fix == null ||
        trip.status == DriverTripLifecycleStatus.driverArrived ||
        _routing ||
        (_routingAt != null &&
            now.difference(_routingAt!) < const Duration(seconds: 20))) {
      return;
    }
    final active = trip.status == DriverTripLifecycleStatus.inProgress;
    final request = RouteRequest(
      origin: fix.point,
      destination: active ? details.destination.point : details.pickup.point,
      intermediatePoints:
          active ? [for (final stop in details.stops) stop.point] : [],
    );
    if (!request.hasDistinctEndpoints) return;
    _routing = true;
    _routingAt = now;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!_current(journey) || key != _routeTrip) return;
        final read = ref.read(driverJourneyRouteReaderProvider);
        final result = await read(request).timeout(const Duration(seconds: 12));
        if (_current(journey) &&
            key == _routeTrip &&
            journey.progression.trip?.version == trip.version) {
          setState(() {
            _route = result?.request == request ? result : null;
            _routePublishedAt = DateTime.now().toUtc();
          });
        }
      } on Object {
        if (_current(journey) && key == _routeTrip) {
          setState(() => _route = null);
        }
      } finally {
        if (mounted && identical(_routeOwner, journey) && key == _routeTrip) {
          _routing = false;
        }
      }
    });
  }

  Future<void> _cancel(DriverTripJourney journey) async {
    final displayed = journey.progression.trip;
    final palette = HeritageHomePalette.of(context);
    var popped = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t('Cancel ride?', 'إلغاء الرحلة؟')),
        actions: [
          TextButton(
            onPressed: () {
              if (popped) return;
              popped = true;
              Navigator.of(context).pop(false);
            },
            child: Text(_t('Keep ride', 'متابعة الرحلة')),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: palette.coral),
            onPressed: () {
              if (popped) return;
              popped = true;
              Navigator.of(context).pop(true);
            },
            child: Text(_t('Cancel ride', 'إلغاء الرحلة')),
          ),
        ],
      ),
    );
    final current = journey.progression.trip;
    if (confirmed == true &&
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
    CanonicalTripStop? nextStop;
    if (active) {
      for (final stop in canonicalStops) {
        if (!stop.reached) {
          nextStop = stop;
          break;
        }
      }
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
    final cashEnabled = active && ref.watch(driverCashRuntimeEnabledProvider);
    final palette = HeritageHomePalette.of(context);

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
    _scheduleRoute(journey, path == null ? null : trip, details, fix, now);
    final route = fix != null &&
            _routePublishedAt != null &&
            now.difference(_routePublishedAt!) <= const Duration(seconds: 30)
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
    final passengerName = _nonEmpty(details?.passengerName);
    final passengerPhone = _nonEmpty(details?.passengerPhone);
    final passengerEmail = _nonEmpty(details?.passengerEmail);
    final hasAnyPassengerInfo = passengerName != null ||
        passengerPhone != null ||
        passengerEmail != null;
    final metrics = route == null
        ? null
        : _t(
            '${(route.durationSeconds / 60).ceil()} min · ${(route.distanceMeters / 1000).toStringAsFixed(1)} km',
            '${(route.durationSeconds / 60).ceil()} د · ${(route.distanceMeters / 1000).toStringAsFixed(1)} كم',
          );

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
                    _buildGoogleMap(
                      palette: palette,
                      active: active,
                      details: details,
                      fix: fix,
                      targetPoint: targetPoint,
                      route: route,
                      myLocationEnabled:
                          gps.permission == LocationPermissionStatus.granted,
                    )
                  else
                    HeritageTripMap(
                      isEnRoute: active,
                      showSchematicLabels: false,
                      animateDriverPosition: false,
                      pickupPoint: active ? null : details?.pickup.point,
                      destinationPoint:
                          active ? details?.destination.point : null,
                      stopPoints: active && details != null
                          ? [for (final stop in details.stops) stop.point]
                          : const [],
                      routeGeometry: route?.geometry,
                      driverPoint: fix?.point,
                      driverHeadingDegrees: fix?.headingDegrees,
                      bottomSheetFraction: 0,
                      recenterTrigger: _recenter,
                    ),
                  PositionedDirectional(
                    top: 12,
                    start: 14,
                    end: 14,
                    child: Semantics(
                      liveRegion: waiting,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xFF242233).withValues(alpha: .90),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(headline,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  )),
                              if (elapsed != null)
                                Text(
                                  '${elapsed.inMinutes.toString().padLeft(2, '0')}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}',
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(color: Colors.white),
                                )
                              else if (metrics != null)
                                Text(metrics,
                                    style:
                                        const TextStyle(color: Colors.white)),
                            ],
                          ),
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
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          child: Text(_t('Schematic map', 'خريطة توضيحية'),
                              style: TextStyle(
                                  color: palette.secondary, fontSize: 12)),
                        ),
                      ),
                    ),
                  if (fix != null || (useGoogleMap && targetPoint != null))
                    PositionedDirectional(
                      end: 14,
                      bottom: 12,
                      child: Material(
                        color: palette.iris,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: _t('Recenter', 'توسيط الخريطة'),
                          onPressed: () {
                            if (useGoogleMap) {
                              unawaited(_recenterGoogleMap(
                                fix?.point,
                                targetPoint,
                                active ? details?.stops : null,
                              ));
                            } else {
                              setState(() => _recenter++);
                            }
                          },
                          icon: const Icon(Icons.my_location,
                              color: Colors.white),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .49),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.bg,
                  border: Border(top: BorderSide(color: palette.line)),
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: IconButton(
                          tooltip: _collapsed
                              ? _t('Expand ride options', 'عرض خيارات الرحلة')
                              : _t('Collapse ride options', 'طي خيارات الرحلة'),
                          onPressed: () =>
                              setState(() => _collapsed = !_collapsed),
                          icon: Container(
                            width: 42,
                            height: 4,
                            decoration: BoxDecoration(
                                color: palette.line,
                                borderRadius: BorderRadius.circular(2)),
                          ),
                        ),
                      ),
                      if (!_collapsed && path != null) ...[
                        if (active) ...[
                          _placeRow(palette, place, true),
                          if (canonicalStops.isNotEmpty) ...[
                            for (final stop in canonicalStops)
                              _stopRow(
                                palette,
                                stop,
                                isNext: nextStop?.sequence == stop.sequence,
                              ),
                            if (nextStop != null &&
                                journey != null &&
                                journey.port is CanonicalTripStopCommandPort)
                              Padding(
                                padding:
                                    const EdgeInsets.only(top: 6, bottom: 4),
                                child: OutlinedButton.icon(
                                  key: const ValueKey(
                                      'driver-journey-confirm-stop'),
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
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                    foregroundColor: palette.iris,
                                    side: BorderSide(color: palette.iris),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: _confirmingStop
                                      ? SizedBox.square(
                                          dimension: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: palette.iris,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.check_circle_outline_rounded,
                                          size: 18,
                                        ),
                                  label: Text(
                                    _t(
                                      'Confirm stop ${nextStop.sequence} reached',
                                      'تأكيد الوصول للمحطة ${nextStop.sequence}',
                                    ),
                                  ),
                                ),
                              ),
                            if (_stopUnverified)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  _t(
                                    'Stop confirmation could not be verified. Check trip status before retrying.',
                                    'تعذر التحقق من تأكيد المحطة. تحقق من حالة الرحلة قبل إعادة المحاولة.',
                                  ),
                                  style: TextStyle(
                                    color: palette.coral,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                          ] else if (details != null)
                            for (final stop in details.stops)
                              ListTile(
                                dense: true,
                                title: Text(
                                  stop.label.isEmpty
                                      ? _t('Intermediate stop', 'محطة وسيطة')
                                      : stop.label,
                                ),
                              ),
                          Divider(color: palette.line),
                        ],
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              backgroundColor: palette.chipBg,
                              foregroundColor: palette.iris,
                              child: const Icon(Icons.person_outline),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: hasAnyPassengerInfo
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (passengerName != null)
                                          Text(
                                            passengerName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        if (passengerPhone != null)
                                          _contactRow(
                                            palette,
                                            passengerPhone,
                                            tooltip: _t(
                                                'Copy phone', 'نسخ رقم الهاتف'),
                                            copiedMessage: _t('Phone copied',
                                                'تم نسخ رقم الهاتف'),
                                          ),
                                        if (passengerEmail != null)
                                          _contactRow(
                                            palette,
                                            passengerEmail,
                                            tooltip: _t('Copy email',
                                                'نسخ البريد الإلكتروني'),
                                            copiedMessage: _t('Email copied',
                                                'تم نسخ البريد الإلكتروني'),
                                          ),
                                      ],
                                    )
                                  : Text(_t('Passenger details unavailable',
                                      'بيانات الراكب غير متاحة')),
                            ),
                            if (active)
                              Text(_t('Cash ride', 'رحلة نقدية'),
                                  style: TextStyle(
                                      color: palette.aqua,
                                      fontWeight: FontWeight.w700)),
                          ],
                        ),
                        if (!active) ...[
                          Divider(color: palette.line),
                          _placeRow(palette, place, false),
                        ],
                        if (fix == null)
                          TextButton(
                            onPressed: _requestingGps
                                ? null
                                : () => unawaited(_enableGps(journey)),
                            child: Text(gps.permission ==
                                        LocationPermissionStatus.denied ||
                                    gps.permission ==
                                        LocationPermissionStatus
                                            .permanentlyDenied
                                ? _t('Location permission denied',
                                    'إذن الموقع مرفوض')
                                : _t('No current GPS fix · Retry sharing',
                                    'لا يوجد موقع حالي · إعادة محاولة المشاركة')),
                          ),
                        if (waiting && elapsed == null)
                          Text(_t('Arrival time unavailable',
                              'وقت الوصول غير متاح')),
                      ],
                      if (journey != null && !journey.checked)
                        const LinearProgressIndicator()
                      else if (progression?.unverified == true) ...[
                        Text(_t('Trip status could not be confirmed.',
                            'تعذر التحقق من حالة الرحلة.')),
                        TextButton(
                            onPressed: progression?.refresh,
                            child: Text(_t(
                                'Check trip status', 'تحقق من حالة الرحلة'))),
                      ] else if (path == null)
                        Text(_terminalMessage(status)),
                      if (action != null && journey != null) ...[
                        const SizedBox(height: 10),
                        FilledButton(
                          key: const ValueKey('driver-journey-primary'),
                          onPressed: active
                              ? cashEnabled &&
                                      progression != null &&
                                      !progression.unverified &&
                                      !progression.busy &&
                                      trip != null
                                  ? () {
                                      if (_current(journey)) {
                                        context.push('/driver/canonical-trip',
                                            extra: DriverCompletionHandoff(
                                                trip.id));
                                      }
                                    }
                                  : null
                              : progression?.canAdvance == true
                                  ? () {
                                      if (_current(journey)) {
                                        unawaited(progression!.advance());
                                      }
                                    }
                                  : null,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 52),
                            backgroundColor: palette.iris,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16)),
                          ),
                          child: progression?.busy == true
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Flexible(child: Text(action)),
                                  ],
                                )
                              : Text(action),
                        ),
                        if (active && !cashEnabled)
                          Text(_t(
                              'Cash completion is unavailable in this environment.',
                              'إنهاء الرحلة النقدية غير متاح في هذه البيئة.')),
                        if (!active && progression?.canCancel == true)
                          TextButton(
                            style: TextButton.styleFrom(
                                foregroundColor: palette.coral),
                            onPressed: _confirmingCancellation ||
                                    progression?.busy == true
                                ? null
                                : () async {
                                    setState(
                                        () => _confirmingCancellation = true);
                                    try {
                                      await _cancel(journey);
                                    } finally {
                                      if (mounted) {
                                        setState(() =>
                                            _confirmingCancellation = false);
                                      }
                                    }
                                  },
                            child: Text(_t('Cancel ride', 'إلغاء الرحلة')),
                          ),
                      ],
                      if (path == null)
                        TextButton(
                          onPressed: () => context.go('/driver/home'),
                          child:
                              Text(_t('Driver Home', 'الصفحة الرئيسية للسائق')),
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
        updated.stops.length >= stop.sequence &&
        updated.stops[stop.sequence - 1].reached;
    setState(() {
      _confirmingStop = false;
      _stopUnverified = !confirmed;
    });
  }

  Widget _stopRow(
    HeritageHomePalette palette,
    CanonicalTripStop stop, {
    required bool isNext,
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
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: stop.reached
                ? palette.aqua
                : isNext
                    ? palette.iris
                    : palette.secondary,
          ),
        ),
      );

  Widget _placeRow(HeritageHomePalette palette, DriverJourneyPlace? place,
          bool active) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(Icons.circle,
            size: 12, color: active ? palette.aqua : palette.coral),
        title: Text(place?.label.isNotEmpty == true
            ? place!.label
            : active
                ? _t('Destination unavailable', 'الوجهة غير متاحة')
                : _t('Pickup unavailable', 'نقطة الانطلاق غير متاحة')),
      );

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Widget _contactRow(
    HeritageHomePalette palette,
    String value, {
    required String tooltip,
    required String copiedMessage,
  }) =>
      Row(
        children: [
          Expanded(
            child: Text(
              value,
              textDirection: TextDirection.ltr,
              style: TextStyle(color: palette.secondary, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            padding: EdgeInsets.zero,
            tooltip: tooltip,
            onPressed: () => unawaited(_copyContact(value, copiedMessage)),
            icon: Icon(Icons.copy_rounded, size: 16, color: palette.iris),
          ),
        ],
      );

  Future<void> _copyContact(String value, String message) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildGoogleMap({
    required HeritageHomePalette palette,
    required bool active,
    required DriverJourneyDetails? details,
    required SavedDriverLocation? fix,
    required LocationPoint? targetPoint,
    required RouteResult? route,
    required bool myLocationEnabled,
  }) {
    final driverPoint = fix?.point;
    final markers = <Marker>{
      if (driverPoint != null)
        Marker(
          markerId: const MarkerId('driver'),
          position: LatLng(driverPoint.latitude, driverPoint.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueViolet,
          ),
          rotation: fix?.headingDegrees ?? 0.0,
          flat: true,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 10,
          infoWindow: InfoWindow(title: _t('Your location', 'موقعك')),
        ),
      if (targetPoint != null)
        Marker(
          markerId: MarkerId(active ? 'destination' : 'pickup'),
          position: LatLng(targetPoint.latitude, targetPoint.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            active ? BitmapDescriptor.hueCyan : BitmapDescriptor.hueRose,
          ),
          infoWindow: InfoWindow(
            title: active
                ? (details?.destination.label.isNotEmpty == true
                    ? details!.destination.label
                    : _t('Destination', 'الوجهة'))
                : (details?.pickup.label.isNotEmpty == true
                    ? details!.pickup.label
                    : _t('Pickup', 'نقطة الانطلاق')),
          ),
        ),
      if (active && details != null)
        for (var i = 0; i < details.stops.length; i++)
          Marker(
            markerId: MarkerId('stop-$i'),
            position: LatLng(
              details.stops[i].point.latitude,
              details.stops[i].point.longitude,
            ),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueOrange,
            ),
            infoWindow: InfoWindow(
              title: details.stops[i].label.isNotEmpty
                  ? details.stops[i].label
                  : _t('Intermediate stop', 'محطة وسيطة'),
            ),
          ),
    };
    final polylines = <Polyline>{
      if (route != null && route.geometry.length >= 2)
        Polyline(
          polylineId: const PolylineId('journey-route'),
          points: [
            for (final point in route.geometry)
              LatLng(point.latitude, point.longitude),
          ],
          color: palette.iris,
          width: 5,
        ),
    };
    final initial = driverPoint ??
        targetPoint ??
        LocationPoint(latitude: 31.9539, longitude: 35.9106);

    return GoogleMap(
      key: const ValueKey('driver-journey-google-map'),
      initialCameraPosition: CameraPosition(
        target: LatLng(initial.latitude, initial.longitude),
        zoom: driverPoint != null || targetPoint != null ? 14.5 : 12,
      ),
      gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
        Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
      },
      markers: markers,
      polylines: polylines,
      myLocationEnabled: myLocationEnabled,
      myLocationButtonEnabled: false,
      compassEnabled: false,
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
      onMapCreated: (controller) {
        if (!mounted) {
          controller.dispose();
          return;
        }
        _mapController?.dispose();
        _mapController = controller;
        unawaited(_recenterGoogleMap(
          driverPoint,
          targetPoint,
          active ? details?.stops : null,
        ));
      },
    );
  }

  Future<void> _recenterGoogleMap(
    LocationPoint? driverPoint,
    LocationPoint? targetPoint,
    List<DriverJourneyPlace>? stops,
  ) async {
    final controller = _mapController;
    if (controller == null) return;
    final points = <LocationPoint>[
      if (driverPoint != null) driverPoint,
      if (targetPoint != null) targetPoint,
      if (stops != null)
        for (final stop in stops) stop.point,
    ];
    if (points.isEmpty) return;
    try {
      if (points.length == 1) {
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(
            LatLng(points.first.latitude, points.first.longitude),
            15,
          ),
        );
        return;
      }
      var minLat = points.first.latitude;
      var maxLat = points.first.latitude;
      var minLng = points.first.longitude;
      var maxLng = points.first.longitude;
      for (final point in points.skip(1)) {
        if (point.latitude < minLat) minLat = point.latitude;
        if (point.latitude > maxLat) maxLat = point.latitude;
        if (point.longitude < minLng) minLng = point.longitude;
        if (point.longitude > maxLng) maxLng = point.longitude;
      }
      if (minLat == maxLat && minLng == maxLng) {
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(LatLng(minLat, minLng), 15),
        );
        return;
      }
      await controller.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(minLat, minLng),
            northeast: LatLng(maxLat, maxLng),
          ),
          64,
        ),
      );
    } on Object {
      // Ignore camera errors if the map is disposed or unavailable.
    }
  }
}
