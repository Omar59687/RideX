import 'package:ridex/features/driver_account/driver_notification_preferences.dart';
import 'package:ridex/features/driver_finance/driver_finance_widgets.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/driver_tracking_providers.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/widgets/google_driver_trip_journey_map.dart';
import 'package:ridex/core/widgets/ride_current_location_map.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/data/supabase_canonical_driver_port.dart';
import 'package:ridex/features/driver_flow/presentation/providers/canonical_driver_presentation_controller.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_active_trip_restoration_provider.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_home_runtime.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_trip_journey_provider.dart';
import 'package:ridex/features/driver_flow/presentation/screens/driver_trip_journey_screen.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_map.dart';

class DriverHeritageHomeScreen extends ConsumerStatefulWidget {
  const DriverHeritageHomeScreen({super.key});

  @override
  ConsumerState<DriverHeritageHomeScreen> createState() =>
      _DriverHeritageHomeState();
}

class _DriverHeritageHomeState extends ConsumerState<DriverHeritageHomeScreen>
    with WidgetsBindingObserver {
  bool _foreground = true;
  bool _requesting = false;
  bool _deciding = false;
  bool _reconciling = false;
  bool _recentering = false;
  LocationPermissionStatus? _denial;
  bool _autoStartAttempted = false;
  bool _collapsed = false;
  String? _sheetOfferId;
  int _recenter = 0;
  String? _offerRouteKey;
  RouteResult? _offerRoute;
  bool _offerRouting = false;
  late final Timer _clock;

  bool get _isAutomatedWidgetTest => WidgetsBinding.instance.runtimeType
      .toString()
      .contains('AutomatedTestWidgetsFlutterBinding');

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
      if (!_foreground || !mounted) return;
      final runtime = ref.read(driverHomeRuntimeProvider(true));
      final view = runtime?.presentation.view;
      final offerActive = view?.offer != null &&
          (view?.phase == CanonicalDriverPresentationPhase.offer ||
              view?.phase == CanonicalDriverPresentationPhase.pending);
      if (offerActive) setState(() {});
    });
  }

  bool _needsCanonicalTripRoute(CanonicalDriverPresentationController? owner) =>
      owner?.view.trip != null ||
      (owner?.view.terminalTrip?.status ==
              DriverTripLifecycleStatus.completed &&
          owner?.view.recoveryRequired == true);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A system permission sheet can make Flutter inactive without leaving the
    // foreground. Keep the operation owner until the app actually backgrounds.
    if (state == AppLifecycleState.inactive) return;
    final resumed = state == AppLifecycleState.resumed;
    setState(() => _foreground = resumed);
    if (resumed && mounted) {
      ref.invalidate(driverActiveTripRestorationProvider);
    }
  }

  @override
  void dispose() {
    _clock.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _enableLocation(DriverHomeRuntime runtime,
      {required bool goOnline}) async {
    if (_requesting) return;
    setState(() {
      _requesting = true;
      _denial = null;
    });
    try {
      final location = await ref
          .read(locationRepositoryProvider)
          .requestPermissionAndLocate();
      if (!mounted || !_current(runtime)) return;
      if (location.permission != LocationPermissionStatus.granted ||
          location.status != CurrentLocationStatus.available ||
          location.point == null) {
        setState(() => _denial = location.permission);
        return;
      }
      if (goOnline && !await runtime.setOnline(true)) return;
      if (!mounted || !_current(runtime)) return;
      unawaited(ref.read(currentLocationControllerProvider.notifier).refresh());
      await ref.read(driverTrackingControllerProvider.notifier).start();
    } on Object {
      if (mounted && _current(runtime)) {
        setState(() => _denial = LocationPermissionStatus.notRequested);
      }
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  bool _current(DriverHomeRuntime runtime) =>
      _foreground &&
      ModalRoute.isCurrentOf(context) != false &&
      identical(ref.read(driverHomeRuntimeProvider(true)), runtime);

  Future<void> _goOffline(DriverHomeRuntime runtime) async {
    if (await runtime.setOnline(false) && mounted && _current(runtime)) {
      await ref.read(driverTrackingControllerProvider.notifier).stop();
    }
  }

  Future<void> _recenterMap(DriverHomeRuntime? runtime) async {
    if (_recentering || runtime == null || !_current(runtime)) return;
    setState(() => _recentering = true);
    try {
      await ref.read(currentLocationControllerProvider.notifier).refresh();
      if (!mounted || !_current(runtime)) return;
      final latest = ref.read(currentLocationControllerProvider);
      if (latest.permission != LocationPermissionStatus.granted ||
          latest.status != CurrentLocationStatus.available ||
          latest.point == null) {
        return;
      }
      setState(() => _recenter++);
    } finally {
      if (mounted) setState(() => _recentering = false);
    }
  }

  Future<void> _reconcileOffer(DriverHomeRuntime runtime) async {
    if (_reconciling || !_current(runtime)) return;
    setState(() => _reconciling = true);
    try {
      await runtime.presentation.reconcile();
    } finally {
      if (mounted) setState(() => _reconciling = false);
    }
  }

  Future<void> _decide(
      DriverHomeRuntime runtime, CanonicalOfferDecision decision) async {
    if (_deciding || !_current(runtime)) return;
    setState(() => _deciding = true);
    try {
      await runtime.decide(decision);
      if (mounted && _current(runtime)) {
        await ref
            .read(driverTrackingControllerProvider.notifier)
            .synchronizeCanonicalState();
        if (mounted &&
            _current(runtime) &&
            runtime.presentation.view.phase ==
                CanonicalDriverPresentationPhase.declined) {
          // The retired owner accepts one intent. A new owner can discover the
          // next offer; the durable journal still bars replay of the old one.
          ref.invalidate(driverHomeRuntimeProvider(true));
        }
      }
    } finally {
      if (mounted) setState(() => _deciding = false);
    }
  }

  void _scheduleOfferRoute(String offerId, DriverOfferDetails details) {
    final stopKey = details.stops
        .map((s) => '${s.point.latitude},${s.point.longitude}')
        .join('|');
    final routeKey =
        '$offerId:${details.pickupPoint.latitude},${details.pickupPoint.longitude}:$stopKey:${details.destinationPoint.latitude},${details.destinationPoint.longitude}';
    if (_offerRouteKey != routeKey) {
      _offerRouteKey = routeKey;
      _offerRoute = null;
      _offerRouting = false;
    }
    if (_offerRouting || _offerRoute != null) return;
    final request = RouteRequest(
      origin: details.pickupPoint,
      destination: details.destinationPoint,
      intermediatePoints: [for (final s in details.stops) s.point],
    );
    if (!request.hasDistinctEndpoints) return;
    _offerRouting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted || _offerRouteKey != routeKey) return;
        final read = ref.read(driverJourneyRouteReaderProvider);
        final result = await read(request).timeout(const Duration(seconds: 10));
        if (mounted &&
            _offerRouteKey == routeKey &&
            result != null &&
            result.request == request &&
            result.geometry.length >= 2) {
          setState(() => _offerRoute = result);
        }
      } on Object {
        // Fall back to direct pickup -> destination segment when route fetch fails.
      } finally {
        if (mounted && _offerRouteKey == routeKey) {
          _offerRouting = false;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final routeActive = _foreground && ModalRoute.isCurrentOf(context) != false;
    final runtime = ref.watch(driverHomeRuntimeProvider(routeActive));
    final restoration =
        routeActive ? ref.watch(driverActiveTripRestorationProvider) : null;
    final hasRestorableTrip = _needsCanonicalTripRoute(restoration);
    final assigned = runtime?.assignedTrip;
    final journeyPath =
        assigned == null ? null : driverJourneyPath(assigned.status);
    if (routeActive &&
        runtime != null &&
        assigned != null &&
        journeyPath != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _current(runtime) &&
            runtime.assignedTrip?.id == assigned.id &&
            runtime.assignedTrip?.status == assigned.status) {
          context.go(journeyPath);
        }
      });
    }
    final location = ref.watch(driverTrackingControllerProvider);
    final gps = ref.watch(currentLocationControllerProvider);
    final palette = HeritageHomePalette.of(context);
    final view = runtime?.presentation.view;
    final offer = view?.offer;
    final remaining = offer?.expiresAt.difference(DateTime.now().toUtc());
    final offerWindow = offer?.offeredAt == null
        ? null
        : offer!.expiresAt.difference(offer.offeredAt!);
    final countdownProgress =
        offerWindow == null || offerWindow <= Duration.zero
            ? null
            : ((remaining?.inMicroseconds ?? 0) / offerWindow.inMicroseconds)
                .clamp(0.0, 1.0);
    final seconds = remaining == null || remaining <= Duration.zero
        ? 0
        : (remaining.inMilliseconds / 1000).ceil();
    final showingOffer = routeActive &&
        seconds > 0 &&
        (view?.phase == CanonicalDriverPresentationPhase.offer ||
            view?.phase == CanonicalDriverPresentationPhase.pending);
    final details = showingOffer ? runtime?.details : null;
    final offerId = offer?.id ??
        (details == null
            ? ''
            : '${details.pickupPoint.latitude}-${details.destinationPoint.latitude}');
    final useGoogleOfferMap = details != null && EnvConfig.googleMapsEnabled;
    if (useGoogleOfferMap) {
      _scheduleOfferRoute(offerId, details);
    } else if (_offerRouteKey != null) {
      _offerRouteKey = null;
      _offerRoute = null;
      _offerRouting = false;
    }
    final offerDriverPoint = routeActive &&
            gps.status == CurrentLocationStatus.available &&
            gps.permission == LocationPermissionStatus.granted
        ? gps.point
        : null;
    final availability = runtime?.availability?.state;
    if (availability != DriverAvailabilityState.available) {
      _autoStartAttempted = false;
    } else if (routeActive &&
        runtime != null &&
        gps.permission == LocationPermissionStatus.granted &&
        location.status == DriverTrackingStatus.stopped &&
        !_requesting &&
        !_autoStartAttempted &&
        !_isAutomatedWidgetTest) {
      _autoStartAttempted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _current(runtime) &&
            runtime.availability?.state == DriverAvailabilityState.available &&
            ref.read(currentLocationControllerProvider).permission ==
                LocationPermissionStatus.granted &&
            ref.read(driverTrackingControllerProvider).status ==
                DriverTrackingStatus.stopped) {
          unawaited(
              ref.read(driverTrackingControllerProvider.notifier).start());
        }
      });
    }
    final fresh = location.status == DriverTrackingStatus.sharing &&
        location.hasMatchingQualityAt(DateTime.now());
    final background = HeritageTripMap(
      isEnRoute: details != null,
      pickupPoint: details?.pickupPoint,
      destinationPoint: details?.destinationPoint,
      stopPoints:
          details == null ? const [] : [for (final s in details.stops) s.point],
      stopNumbers: details == null || details.stops.isEmpty
          ? null
          : [for (var i = 0; i < details.stops.length; i++) i + 1],
      currentLocation: routeActive &&
              gps.status == CurrentLocationStatus.available &&
              gps.permission == LocationPermissionStatus.granted
          ? gps.point
          : null,
      bottomSheetFraction: 0,
      recenterTrigger: _recenter,
    );

    if (_sheetOfferId != offer?.id) {
      _sheetOfferId = offer?.id;
      _collapsed = false;
    }

    return Scaffold(
      backgroundColor: palette.bg,
      bottomNavigationBar:
          showingOffer ? null : const DriverFinanceNavigation(index: 0),
      body: SafeArea(
        bottom: showingOffer,
        child: Column(
          children: [
            if (!showingOffer) _header(palette),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (details != null && useGoogleOfferMap)
                    GoogleDriverTripJourneyMap(
                      tripId: 'offer-$offerId',
                      active: false,
                      driverPoint: offerDriverPoint,
                      headingDegrees: null,
                      targetPoint: details.pickupPoint,
                      targetLabel: details.pickup,
                      pickupPoint: details.pickupPoint,
                      destinationPoint: details.destinationPoint,
                      stops: [
                        for (var i = 0; i < details.stops.length; i++)
                          GoogleDriverJourneyStop(
                            point: details.stops[i].point,
                            label: details.stops[i].label.isNotEmpty
                                ? details.stops[i].label
                                : _t('Stop ${i + 1}', 'توقف ${i + 1}'),
                            sequence: i + 1,
                          ),
                      ],
                      routeGeometry: _offerRoute?.geometry ??
                          [
                            details.pickupPoint,
                            for (final s in details.stops) s.point,
                            details.destinationPoint,
                          ],
                      routeColor: palette.iris,
                      myLocationEnabled:
                          gps.permission == LocationPermissionStatus.granted,
                      recenterTrigger: _recenter,
                      driverLabel: _t('Your location', 'موقعك'),
                      pickupLabel: _t('Pickup', 'نقطة الانطلاق'),
                      destinationLabel: _t('Destination', 'الوجهة'),
                      mapPadding: const EdgeInsets.only(top: 76, bottom: 24),
                    )
                  else if (details != null)
                    Semantics(
                      label: _t('Schematic pickup and destination map',
                          'خريطة توضيحية للانطلاق والوجهة'),
                      child: background,
                    )
                  else
                    RideCurrentLocationMap(
                      borderRadius: 0,
                      recenterTrigger: _recenter,
                      semanticLabel:
                          _t('Driver location map', 'خريطة موقع السائق'),
                      fallbackBuilder: (_) => background,
                      showConfigurationFallbackNotice: false,
                    ),
                  PositionedDirectional(
                    top: 14,
                    start: 16,
                    end: 16,
                    child: showingOffer
                        ? _banner(
                            palette,
                            _t('New ride request', 'طلب رحلة جديد'),
                            _t('${seconds}s', '$seconds ث'),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (hasRestorableTrip) ...[
                                _restorationBanner(palette, restoration!),
                                const SizedBox(height: 10),
                              ],
                              _homeStatusCard(palette, runtime, availability,
                                  fresh, gps, location),
                            ],
                          ),
                  ),
                  if (gps.point != null &&
                      gps.permission == LocationPermissionStatus.granted &&
                      gps.status == CurrentLocationStatus.available)
                    PositionedDirectional(
                      end: 14,
                      bottom: 10,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: palette.line),
                          boxShadow: palette.controlShadow,
                        ),
                        child: IconButton(
                          tooltip: _t('Recenter map', 'توسيط الخريطة'),
                          onPressed: _recentering
                              ? null
                              : () => unawaited(_recenterMap(runtime)),
                          icon: _recentering
                              ? SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: palette.iris,
                                  ),
                                )
                              : Icon(Icons.my_location, color: palette.iris),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height *
                    (showingOffer ? .55 : .34),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.bg,
                  border: Border(top: BorderSide(color: palette.line)),
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(showingOffer ? 26 : 24),
                  ),
                  boxShadow: palette.controlShadow,
                ),
                child: showingOffer
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Flexible(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                              child: _offerSheetBody(
                                palette,
                                runtime!,
                                view!,
                                details,
                                seconds,
                              ),
                            ),
                          ),
                          _offerSheetFooter(
                            palette,
                            runtime,
                            view,
                            details,
                            countdownProgress,
                            seconds,
                          ),
                        ],
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                        child: _homeSheet(
                          palette,
                          runtime,
                          view,
                          availability,
                          fresh,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(HeritageHomePalette palette) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 6, 14, 6),
        child: Row(
          children: [
            const RideXHeritageWordmark(fontSize: 25),
            const SizedBox(width: 8),
            _chip(palette, _t('DRIVER', 'السائق')),
            const Spacer(),
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.surface,
                border: Border.all(color: palette.line),
                borderRadius: BorderRadius.circular(14),
              ),
              child: PopupMenuButton<String>(
                tooltip: _t('Driver options', 'خيارات السائق'),
                onSelected: (path) async {
                  await context.push(path);
                  if (mounted && path == '/driver/notifications') {
                    ref.invalidate(driverUnreadCountProvider);
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: '/driver/notifications',
                    child: Text(_t('Notifications', 'الإشعارات')),
                  ),
                  PopupMenuItem(
                    value: '/driver/settings',
                    child: Text(_t('Settings', 'الإعدادات')),
                  ),
                ],
                icon: DriverInboxIcon(color: palette.ink),
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 44, height: 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: palette.line),
                ),
              ),
            ),
          ],
        ),
      );

  String _headline(DriverHomeRuntime? runtime, DriverAvailabilityState? state) {
    if (runtime == null) {
      return _t('Driver services unavailable', 'خدمات السائق غير متاحة');
    }
    return switch (state) {
      DriverAvailabilityState.available => _t('You’re online', 'أنت متصل'),
      DriverAvailabilityState.offline => _t('You’re offline', 'أنت غير متصل'),
      DriverAvailabilityState.reserved =>
        _t('Checking your ride request', 'جارٍ التحقق من طلب الرحلة'),
      DriverAvailabilityState.onTrip => _t('Trip assigned', 'تم تعيين رحلة'),
      null => runtime.loading
          ? _t('Checking availability', 'جارٍ التحقق من التوفر')
          : _t('Availability unavailable', 'حالة التوفر غير متاحة'),
    };
  }

  Widget _restorationBanner(
    HeritageHomePalette palette,
    CanonicalDriverPresentationController restoration,
  ) {
    final isRecovery = restoration.view.trip == null &&
        restoration.view.recoveryRequired == true;
    final activeTrip = restoration.view.trip;
    final activePath =
        activeTrip == null ? null : driverJourneyPath(activeTrip.status);
    final recoveryTripId =
        isRecovery ? restoration.view.terminalTrip?.id : null;
    final label = isRecovery
        ? _t('Finish cash trip confirmation', 'أكمل تأكيد الرحلة النقدية')
        : _t('Active trip in progress', 'لديك رحلة نشطة حالياً');
    final actionLabel =
        isRecovery ? _t('Confirm', 'تأكيد') : _t('Resume', 'متابعة');
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        key: const ValueKey('driver-heritage-restoration-banner'),
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border.all(color: palette.iris.withValues(alpha: 0.45)),
          borderRadius: BorderRadius.circular(16),
          boxShadow: palette.controlShadow,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.directions_car_rounded, size: 18, color: palette.iris),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('driver-heritage-resume-trip-cta'),
                onPressed: () {
                  if (activePath != null) {
                    context.go(activePath);
                  } else if (recoveryTripId != null) {
                    context.go(
                      '/driver/canonical-trip',
                      extra: DriverCompletionHandoff(recoveryTripId),
                    );
                  } else {
                    context.go('/driver/canonical-trip');
                  }
                },
                style: FilledButton.styleFrom(
                  backgroundColor: palette.iris,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  actionLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _banner(HeritageHomePalette palette, String label, String? badge) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border.all(color: palette.line),
          borderRadius: BorderRadius.circular(16),
          boxShadow: palette.controlShadow,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.circle,
                  size: 9,
                  color: badge == null ? palette.secondary : palette.aqua),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(label,
                      style: TextStyle(
                          color: palette.ink, fontWeight: FontWeight.w800))),
              if (badge != null) _chip(palette, badge),
            ],
          ),
        ),
      );

  Widget _homeStatusCard(
    HeritageHomePalette palette,
    DriverHomeRuntime? runtime,
    DriverAvailabilityState? state,
    bool fresh,
    CurrentLocationState gps,
    DriverTrackingState location,
  ) {
    final online = state == DriverAvailabilityState.available;
    final status = switch (state) {
      DriverAvailabilityState.available => _t('Online', 'متصل'),
      DriverAvailabilityState.offline => _t('Offline', 'غير متصل'),
      _ => _t('Checking', 'جارٍ التحقق'),
    };
    final accuracy = gps.point?.accuracyMeters;
    final availableSubtitle = gps.point == null
        ? _t('Waiting for a GPS fix before sharing location.',
            'بانتظار إشارة GPS قبل مشاركة الموقع.')
        : accuracy != null && accuracy > 50
            ? _t(
                'Low GPS accuracy (${accuracy.round()}m). Move to an open area for a better fix.',
                'دقة GPS منخفضة (${accuracy.round()}م). انتقل إلى مكان مفتوح.')
            : location.status == DriverTrackingStatus.unavailable
                ? _t('GPS sharing interrupted. Tap retry to resume.',
                    'توقفت مشاركة الموقع. اضغط لإعادة المحاولة.')
                : _t('Waiting for a fresh GPS fix before sharing location.',
                    'بانتظار تحديث GPS قبل مشاركة الموقع.');
    final subtitle = switch (state) {
      DriverAvailabilityState.offline => _t(
          'Go online to receive Cash ride requests.',
          'اتصل لاستقبال طلبات الرحلات النقدية.'),
      DriverAvailabilityState.available when fresh =>
        _t('Waiting for ride requests…', 'بانتظار طلبات الرحلات…'),
      DriverAvailabilityState.available => availableSubtitle,
      DriverAvailabilityState.reserved => _t(
          'Verifying the assigned ride request.', 'جارٍ التحقق من طلب الرحلة.'),
      DriverAvailabilityState.onTrip =>
        _t('Trip assignment is verified.', 'تم التحقق من تعيين الرحلة.'),
      null when runtime?.loading == true =>
        _t('Checking driver availability…', 'جارٍ التحقق من توفر السائق…'),
      _ => _t(
          'Availability could not be verified.', 'تعذر التحقق من حالة التوفر.'),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border.all(color: palette.line),
        borderRadius: BorderRadius.circular(18),
        boxShadow: palette.controlShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: online ? palette.aqua : palette.secondary,
                          shape: BoxShape.circle,
                          boxShadow: online
                              ? [
                                  BoxShadow(
                                    color: palette.aqua.withValues(alpha: 0.25),
                                    spreadRadius: 3,
                                  ),
                                ]
                              : const [],
                        ),
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          _headline(runtime, state),
                          style: TextStyle(
                            color: palette.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.secondary, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: online
                    ? palette.aqua.withValues(alpha: 0.14)
                    : palette.soft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                status,
                style: TextStyle(
                  color: online ? palette.ink : palette.secondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 11.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _homeSheet(
      HeritageHomePalette palette,
      DriverHomeRuntime? runtime,
      CanonicalDriverPresentationView? view,
      DriverAvailabilityState? state,
      bool fresh) {
    final busy = _requesting || runtime?.changing == true;
    final online = state == DriverAvailabilityState.available;
    final locationNeeded = online ||
        state == DriverAvailabilityState.reserved ||
        state == DriverAvailabilityState.onTrip;
    final status = view?.phase;
    final String? offerMessage = switch (status) {
      CanonicalDriverPresentationPhase.expired =>
        _t('This request expired.', 'انتهت صلاحية هذا الطلب.'),
      CanonicalDriverPresentationPhase.declined =>
        _t('Ride declined.', 'تم رفض الرحلة.'),
      CanonicalDriverPresentationPhase.unknown => _t(
          'Decision unconfirmed. Check the request status.',
          'لم يتأكد القرار. تحقق من حالة الطلب.'),
      CanonicalDriverPresentationPhase.disconnected ||
      CanonicalDriverPresentationPhase.stale ||
      CanonicalDriverPresentationPhase.unavailable =>
        _t('Ride requests are unavailable.', 'طلبات الرحلات غير متاحة.'),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _handle(palette),
        if (runtime == null)
          _muted(
              palette,
              _t('Driver services aren’t available right now.',
                  'خدمات السائق غير متاحة حالياً.')),
        if (runtime != null && state == null && runtime.loading)
          const Center(child: CircularProgressIndicator()),
        if (view?.trip != null || state == DriverAvailabilityState.onTrip)
          Semantics(
            liveRegion: true,
            child: _muted(
                palette,
                view?.trip != null
                    ? _t(
                        'Assignment verified. Trip controls are unavailable here.',
                        'تم التحقق من تعيين الرحلة. أدوات الرحلة غير متاحة هنا.')
                    : _t('Checking the assigned trip.',
                        'جارٍ التحقق من الرحلة المعينة.')),
          ),
        if (_denial != null)
          _muted(
              palette,
              _denial == LocationPermissionStatus.permanentlyDenied
                  ? _t('Allow location in device settings.',
                      'اسمح بالوصول إلى الموقع من إعدادات الجهاز.')
                  : _t('Location is unavailable. Check permission and GPS.',
                      'الموقع غير متاح. تحقق من الإذن وخدمات الموقع.')),
        if (runtime?.updateUnconfirmed == true)
          _muted(
              palette,
              _t('Availability change could not be confirmed.',
                  'تعذر تأكيد تغيير حالة التوفر.')),
        if (offerMessage != null) _muted(palette, offerMessage),
        const SizedBox(height: 8),
        if (view?.canReconcile == true)
          _primary(
            palette,
            _reconciling
                ? _t('Checking…', 'جارٍ التحقق…')
                : _t('Check request status', 'تحقق من حالة الطلب'),
            _reconciling ? null : () => unawaited(_reconcileOffer(runtime!)),
            loading: _reconciling,
          )
        else if (runtime != null &&
            (online || state == DriverAvailabilityState.offline))
          _primary(
            palette,
            busy
                ? _t('Checking…', 'جارٍ التحقق…')
                : online
                    ? _t('Go offline', 'إيقاف الاستقبال')
                    : _t('Go online', 'ابدأ الاستقبال'),
            busy || status == CanonicalDriverPresentationPhase.unknown
                ? null
                : () => unawaited(online
                    ? _goOffline(runtime)
                    : _enableLocation(runtime, goOnline: true)),
            loading: busy,
          ),
        if (runtime != null && locationNeeded && !fresh && !busy)
          TextButton(
            onPressed: () =>
                unawaited(_enableLocation(runtime, goOnline: false)),
            child: Text(_t('Enable or retry GPS sharing',
                'تفعيل مشاركة الموقع أو إعادة المحاولة')),
          ),
        if (runtime == null ||
            (!runtime.loading && state == null) ||
            offerMessage != null && view?.canReconcile != true)
          TextButton(
            onPressed: () {
              ref.invalidate(driverHomeRuntimeProvider(true));
            },
            child: Text(_t('Refresh Driver status', 'تحديث حالة السائق')),
          ),
      ],
    );
  }

  String _formatOfferFare(int fareFils, bool ar) =>
      '${(fareFils / 1000).toStringAsFixed(fareFils % 10 == 0 ? 2 : 3)} ${ar ? 'د.أ' : 'JOD'}';

  String _stopCountLabel(int count, bool ar) {
    if (!ar) return count == 1 ? '1 stop' : '$count stops';
    return switch (count) {
      1 => 'توقف واحد',
      2 => '٢ توقفات',
      _ => '$count توقفات',
    };
  }

  Widget _offerSheetBody(
    HeritageHomePalette palette,
    DriverHomeRuntime runtime,
    CanonicalDriverPresentationView view,
    DriverOfferDetails? details,
    int seconds,
  ) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final stopCount = details?.stops.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_collapsed && details != null)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _collapsed = false),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      stopCount > 0
                          ? '${_formatOfferFare(details.fareFils, ar)} · ${_stopCountLabel(stopCount, ar)}'
                          : '${_formatOfferFare(details.fareFils, ar)} · ${details.destination}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _t('Expand request', 'توسيع الطلب'),
                    onPressed: () => setState(() => _collapsed = false),
                    icon: const Icon(Icons.expand_less),
                  ),
                ],
              ),
            ),
          )
        else
          Center(
            child: IconButton(
              tooltip: _collapsed
                  ? _t('Expand request', 'توسيع الطلب')
                  : _t('Collapse request', 'طي الطلب'),
              onPressed: () => setState(() => _collapsed = !_collapsed),
              icon: Icon(_collapsed ? Icons.expand_less : Icons.expand_more),
            ),
          ),
        if (!_collapsed && details != null) ...[
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _muted(palette, _t('Locked fare', 'الأجرة المثبتة')),
                    Text(
                      _formatOfferFare(details.fareFils, ar),
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (stopCount > 0) ...[
                _chip(palette, _stopCountLabel(stopCount, ar)),
                const SizedBox(width: 8),
              ],
              _cashChip(palette, _t('Cash ride', 'رحلة نقدية')),
            ],
          ),
          Divider(color: palette.line, height: 20),
          _place(
              palette, palette.coral, _t('Pickup', 'الانطلاق'), details.pickup),
          for (var i = 0; i < details.stops.length; i++)
            _numberedStop(
              palette,
              i + 1,
              _t('Stop ${i + 1}', 'توقف ${i + 1}'),
              details.stops[i].label.isNotEmpty
                  ? details.stops[i].label
                  : _t('Stop ${i + 1}', 'توقف ${i + 1}'),
            ),
          _place(palette, palette.aqua, _t('Destination', 'الوجهة'),
              details.destination),
        ],
        if (details == null)
          _muted(
              palette,
              runtime.detailsLoading
                  ? _t(
                      'Checking ride details…', 'جارٍ التحقق من تفاصيل الرحلة…')
                  : _t('Ride details could not be verified.',
                      'تعذر التحقق من تفاصيل الرحلة.')),
        if (details == null && view.canDecide && !runtime.detailsLoading)
          TextButton(
            onPressed: runtime.retryDetails,
            child:
                Text(_t('Retry ride details', 'إعادة محاولة تحميل التفاصيل')),
          ),
      ],
    );
  }

  Widget _offerSheetFooter(
    HeritageHomePalette palette,
    DriverHomeRuntime runtime,
    CanonicalDriverPresentationView view,
    DriverOfferDetails? details,
    double? countdownProgress,
    int seconds,
  ) {
    final actions = view.canDecide && details != null;
    final urgent = seconds <= 5;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
      decoration: BoxDecoration(
        color: palette.bg,
        border: Border(top: BorderSide(color: palette.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (countdownProgress != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: countdownProgress,
                minHeight: 6,
                backgroundColor: palette.line,
                color: urgent ? palette.coral : palette.iris,
                semanticsLabel: _t(
                  'Request time remaining',
                  'الوقت المتبقي للطلب',
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          _primary(
            palette,
            view.phase == CanonicalDriverPresentationPhase.pending || _deciding
                ? _t('Checking decision…', 'جارٍ التحقق من القرار…')
                : _t('Accept ride', 'قبول الرحلة'),
            actions && !_deciding
                ? () =>
                    unawaited(_decide(runtime, CanonicalOfferDecision.accept))
                : null,
            loading: view.phase == CanonicalDriverPresentationPhase.pending ||
                _deciding,
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: view.canDecide && !_deciding
                ? () =>
                    unawaited(_decide(runtime, CanonicalOfferDecision.decline))
                : null,
            style: TextButton.styleFrom(
              foregroundColor: palette.secondary,
              backgroundColor: palette.surface,
              side: BorderSide(color: palette.line),
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            child: Text(
              _t('Decline', 'رفض'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _numberedStop(
    HeritageHomePalette palette,
    int number,
    String title,
    String value,
  ) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.surface,
            shape: BoxShape.circle,
            border: Border.all(color: palette.iris, width: 2),
          ),
          child: Text(
            '$number',
            style: TextStyle(
              color: palette.iris,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
        ),
        title: _muted(palette, title),
        subtitle: Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: palette.ink, fontWeight: FontWeight.w800),
        ),
      );

  Widget _place(HeritageHomePalette palette, Color color, String title,
          String value) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.circle, size: 10, color: color),
        title: _muted(palette, title),
        subtitle: Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: palette.ink, fontWeight: FontWeight.w800),
        ),
      );

  Widget _chip(HeritageHomePalette palette, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
            color: palette.soft, borderRadius: BorderRadius.circular(20)),
        child: Text(label,
            style: TextStyle(color: palette.iris, fontWeight: FontWeight.w700)),
      );

  Widget _cashChip(HeritageHomePalette palette, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: palette.aqua.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(color: palette.ink, fontWeight: FontWeight.w700),
        ),
      );

  Widget _handle(HeritageHomePalette palette) => Center(
        child: Container(
          width: 38,
          height: 4,
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
              color: palette.line, borderRadius: BorderRadius.circular(4)),
        ),
      );

  Widget _muted(HeritageHomePalette palette, String label) =>
      Text(label, style: TextStyle(color: palette.secondary));

  Widget _primary(
    HeritageHomePalette palette,
    String label,
    VoidCallback? action, {
    bool loading = false,
  }) =>
      FilledButton(
        onPressed: loading ? null : action,
        style: FilledButton.styleFrom(
          backgroundColor: palette.iris,
          minimumSize: const Size.fromHeight(50),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        ),
        child: loading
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
                  Flexible(child: Text(label, textAlign: TextAlign.center)),
                ],
              )
            : Text(label, textAlign: TextAlign.center),
      );
}
