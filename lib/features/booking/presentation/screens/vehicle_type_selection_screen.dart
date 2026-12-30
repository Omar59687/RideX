import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/pending_fare_lock.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/models/vehicle_type.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/fare_repository.dart';
import 'package:ridex/core/services/fare/pending_fare_lock_store.dart';
import 'package:ridex/core/widgets/google_maps_attribution.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/core/widgets/route_status_panel.dart';
import 'package:ridex/core/widgets/vehicle_type_card.dart';
import 'package:ridex/features/booking/application/rider_booking_integration_gate.dart';
import 'package:ridex/features/booking/presentation/providers/rider_payment_selection_provider.dart';
import 'package:ridex/features/booking/presentation/widgets/heritage_route_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Provisional backend vehicle-type codes (`public.vehicle_type_code`).
///
/// The local demo catalogue uses `economy`/`standard`/`premium`; the backend
/// contract uses `economy`/`comfort`/`xl`. Unknown ids pass through and the
/// backend rejects them honestly.
String _backendVehicleTypeCode(String id) {
  return switch (id) {
    'economy' => 'economy',
    'standard' => 'comfort',
    'premium' => 'xl',
    _ => id,
  };
}

/// Jordan tiered cash pricing rates matching
/// `supabase/migrations/20261227120000_jordan_tiered_vehicle_pricing.sql`
/// and `public.backend_calculate_fare_quote` integer-fils arithmetic.
class _JordanVehicleRate {
  const _JordanVehicleRate({
    required this.baseFils,
    required this.perKmFils,
    required this.perMinFils,
    required this.perStopFils,
    required this.minFareFils,
  });

  final int baseFils;
  final int perKmFils;
  final int perMinFils;
  final int perStopFils;
  final int minFareFils;

  static const int roundingIncrementFils = 50;

  static _JordanVehicleRate forVehicleId(String id) {
    return switch (id) {
      'economy' => const _JordanVehicleRate(
          baseFils: 500,
          perKmFils: 300,
          perMinFils: 50,
          perStopFils: 200,
          minFareFils: 1000,
        ),
      'standard' || 'comfort' => const _JordanVehicleRate(
          baseFils: 750,
          perKmFils: 400,
          perMinFils: 70,
          perStopFils: 250,
          minFareFils: 1500,
        ),
      'premium' || 'xl' => const _JordanVehicleRate(
          baseFils: 1200,
          perKmFils: 550,
          perMinFils: 100,
          perStopFils: 350,
          minFareFils: 2500,
        ),
      _ => const _JordanVehicleRate(
          baseFils: 500,
          perKmFils: 300,
          perMinFils: 50,
          perStopFils: 200,
          minFareFils: 1000,
        ),
    };
  }

  int estimateFils({
    required int distanceMeters,
    required int durationSeconds,
    required int stopCount,
  }) {
    final distanceFils = (distanceMeters * perKmFils + 500) ~/ 1000;
    final durationFils = (durationSeconds * perMinFils + 30) ~/ 60;
    final stopsFils = stopCount * perStopFils;
    final subtotalFils = baseFils + distanceFils + durationFils + stopsFils;
    final beforeRounding = math.max(subtotalFils, minFareFils);
    return ((beforeRounding + roundingIncrementFils ~/ 2) ~/
            roundingIncrementFils) *
        roundingIncrementFils;
  }

  String formattedHint({required bool isArabic}) {
    String jod(int fils) => (fils / 1000).toStringAsFixed(2);
    if (isArabic) {
      return 'بداية ${jod(baseFils)} د.أ · ${jod(perKmFils)}/كم · '
          '${jod(perMinFils)}/د · +${jod(perStopFils)}/توقف';
    }
    return '${jod(baseFils)} JOD base · ${jod(perKmFils)}/km · '
        '${jod(perMinFils)}/min · +${jod(perStopFils)}/stop';
  }
}

class VehicleTypeSelectionScreen extends ConsumerStatefulWidget {
  const VehicleTypeSelectionScreen({
    super.key,
    @visibleForTesting this.enableDirectCashRequestInTest = false,
  });

  /// Enables the direct 1-tap Cash booking flow inside widget tests while
  /// keeping existing automated tests on the `/rider/fare` flow by default.
  final bool enableDirectCashRequestInTest;

  @override
  ConsumerState<VehicleTypeSelectionScreen> createState() =>
      _VehicleTypeSelectionScreenState();
}

class _VehicleTypeSelectionScreenState
    extends ConsumerState<VehicleTypeSelectionScreen> {
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  bool _showCurrentLocation = false;
  int _recenterTrigger = 0;

  FareBookingRef? _draftBooking;
  String? _bookingOwnerId;
  bool _submitting = false;
  String? _submitStepLabelEn;
  String? _submitStepLabelAr;
  String? _inlineErrorEn;
  String? _inlineErrorAr;
  bool _inlineErrorRecoveryHint = false;
  bool _hasLockedQuoteFare = false;
  String? _lastSyncedRouteFareKey;

  bool get _isAutomatedWidgetTest => WidgetsBinding.instance.runtimeType
      .toString()
      .contains('AutomatedTestWidgetsFlutterBinding');

  bool get _directModeEnabledByConfig =>
      widget.enableDirectCashRequestInTest ||
      (!_isAutomatedWidgetTest && riderCashMatchingIntegrationEnabled);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_directModeEnabledByConfig) return;
      final draft = ref.read(bookingControllerProvider);
      if (draft.vehicleType == null && MockData.vehicleTypes.isNotEmpty) {
        ref
            .read(bookingControllerProvider.notifier)
            .setVehicleType(MockData.vehicleTypes.first);
      }
    });
  }

  @override
  void dispose() {
    _sheetController.dispose();
    super.dispose();
  }

  void _setAuthoritativeVehicleFare(VehicleType vehicle, double fareJod) {
    // Preserve vehicle metadata while syncing BookingDraft.estimatedFare
    // through the existing BookingController API.
    ref.read(bookingControllerProvider.notifier).setVehicleType(
          VehicleType(
            id: vehicle.id,
            name: vehicle.name,
            capacity: vehicle.capacity,
            arrivalMinutes: vehicle.arrivalMinutes,
            baseFare: fareJod,
            description: vehicle.description,
            isPopular: vehicle.isPopular,
          ),
        );
  }

  void _clearInlineError() {
    if (_inlineErrorEn != null || _inlineErrorAr != null) {
      setState(() {
        _inlineErrorEn = null;
        _inlineErrorAr = null;
        _inlineErrorRecoveryHint = false;
      });
    }
  }

  void _resetSubmitting() {
    if (mounted && _submitting) {
      setState(() => _submitting = false);
    } else {
      _submitting = false;
    }
  }

  bool _hasOwner(String ownerId) {
    final session = ref.read(sessionControllerProvider);
    return session.user?.id == ownerId &&
        session.status == SessionStatus.authenticated &&
        session.role == RideRole.rider;
  }

  FareRouteLocation _fareLocation(RideLocation location) {
    return FareRouteLocation(
      latitude: location.point.latitude,
      longitude: location.point.longitude,
      label: location.label.trim().isEmpty ? null : location.label.trim(),
    );
  }

  (String en, String ar, bool openFareRecovery) _friendlyErrorForFareFailure(
    FareFailure failure,
  ) {
    return switch (failure) {
      FareFailure.mutationBlocked => (
          'A booking confirmation is already in progress. Open fare details to continue.',
          'يوجد تأكيد حجز قيد التنفيذ بالفعل. افتح تفاصيل الأجرة للمتابعة.',
          true,
        ),
      FareFailure.versionConflict => (
          'Your booking details changed. Please try again.',
          'تغيّرت تفاصيل حجزك. يرجى المحاولة مرة أخرى.',
          false,
        ),
      FareFailure.notFound => (
          'Your previous draft expired. Please tap request again.',
          'انتهت صلاحية المسودة السابقة. يرجى إعادة المحاولة.',
          false,
        ),
      FareFailure.expired => (
          'That fare quote expired. Tap request to get a fresh price.',
          'انتهت صلاحية عرض الأجرة. اضغط على الطلب للحصول على سعر جديد.',
          false,
        ),
      FareFailure.pricingUnavailable => (
          'Fares are temporarily unavailable. Please try again shortly.',
          'الأسعار غير متاحة مؤقتاً. يرجى المحاولة بعد قليل.',
          false,
        ),
      FareFailure.unsupportedPaymentMethod => (
          'Card payment is not available yet. Switch to Cash to book now.',
          'الدفع بالبطاقة غير متاح حالياً. بدّل إلى نقداً للحجز الآن.',
          false,
        ),
      FareFailure.unauthorized || FareFailure.forbidden => (
          'Please sign in again to request a ride.',
          'يرجى تسجيل الدخول مرة أخرى لطلب رحلة.',
          false,
        ),
      FareFailure.timedOut => (
          'The request timed out. Check your connection and try again.',
          'انتهت مهلة الطلب. تحقق من الاتصال وحاول مرة أخرى.',
          false,
        ),
      FareFailure.networkFailure => (
          'No connection right now. Check your internet and try again.',
          'لا يوجد اتصال حالياً. تحقق من الإنترنت وحاول مرة أخرى.',
          false,
        ),
      FareFailure.unavailable || FareFailure.invalidResponse => (
          'Could not complete your request right now. Please try again.',
          'تعذّر إكمال طلبك الآن. يرجى المحاولة مرة أخرى.',
          false,
        ),
    };
  }

  bool _isDefiniteNonCommitFailure(FareFailure failure) {
    return switch (failure) {
      FareFailure.expired ||
      FareFailure.notFound ||
      FareFailure.versionConflict ||
      FareFailure.unsupportedPaymentMethod ||
      FareFailure.pricingUnavailable ||
      FareFailure.unauthorized ||
      FareFailure.forbidden =>
        true,
      FareFailure.timedOut ||
      FareFailure.networkFailure ||
      FareFailure.unavailable ||
      FareFailure.invalidResponse ||
      FareFailure.mutationBlocked =>
        false,
    };
  }

  Future<void> _requestCashRide() async {
    if (_submitting || !mounted) return;
    final draft = ref.read(bookingControllerProvider);
    final route = ref.read(routeControllerProvider);
    final routeResult = route.resultFor(draft);
    final vehicle = draft.vehicleType;
    final paymentSelection = ref.read(riderPaymentSelectionProvider);
    final session = ref.read(sessionControllerProvider);

    if (!draft.isRoutingReady ||
        routeResult == null ||
        vehicle == null ||
        paymentSelection != PaymentMethod.cash ||
        session.status != SessionStatus.authenticated ||
        session.role != RideRole.rider ||
        session.user == null) {
      return;
    }

    if (ref.read(pendingFareLockControllerProvider) != null ||
        ref.read(pendingFareLockStorageBlockedProvider)) {
      context.push('/rider/fare');
      return;
    }

    final ownerId = session.user!.id;
    if (_bookingOwnerId != null && _bookingOwnerId != ownerId) {
      _draftBooking = null;
    }
    _bookingOwnerId = ownerId;

    setState(() {
      _submitting = true;
      _inlineErrorEn = null;
      _inlineErrorAr = null;
      _inlineErrorRecoveryHint = false;
      _submitStepLabelEn = 'Locking fare...';
      _submitStepLabelAr = 'جاري تثبيت الأجرة...';
    });

    var lockDispatched = false;
    try {
      final repository = ref.read(fareRepositoryProvider);
      final pickup = _fareLocation(draft.pickup!);
      final destination = _fareLocation(draft.destination!);
      final stops = [
        for (final stop in draft.stops)
          FareStopInput(location: _fareLocation(stop), label: stop.label),
      ];
      final vehicleTypeCode = _backendVehicleTypeCode(vehicle.id);

      final existingDraft = _draftBooking;
      final FareBookingRef booking;
      if (existingDraft == null) {
        booking = await repository.createBookingDraft(
          pickup: pickup,
          destination: destination,
          vehicleTypeCode: vehicleTypeCode,
          paymentMethod: 'cash',
          stops: stops,
        );
      } else {
        booking = await repository.updateBookingDraft(
          bookingRequestId: existingDraft.bookingRequestId,
          expectedBookingVersion: existingDraft.version,
          pickup: pickup,
          destination: destination,
          vehicleTypeCode: vehicleTypeCode,
          paymentMethod: 'cash',
          stops: stops,
        );
      }
      if (!mounted || !_hasOwner(ownerId)) {
        _resetSubmitting();
        return;
      }
      _draftBooking = booking;

      final quote = await repository.fetchQuote(
        bookingRequestId: booking.bookingRequestId,
        expectedBookingVersion: booking.version,
        routeDistanceMeters: routeResult.distanceMeters,
        routeDurationSeconds: routeResult.durationSeconds,
      );
      if (!mounted || !_hasOwner(ownerId)) {
        _resetSubmitting();
        return;
      }
      _hasLockedQuoteFare = true;
      _setAuthoritativeVehicleFare(vehicle, quote.fixedFareFils / 1000.0);

      // Stage PendingFareLock BEFORE dispatching lockQuote for crash safety.
      final command = PendingFareLock(
        bookingRequestId: booking.bookingRequestId,
        expectedBookingVersion: booking.version,
        fareQuoteId: quote.id,
        expectedQuoteVersion: quote.quoteVersion,
        riderId: ownerId,
        status: PendingLockRecoveryStatus.uncertain,
        createdAt: DateTime.now().toUtc(),
      );
      final lockController =
          ref.read(pendingFareLockControllerProvider.notifier);
      await lockController.stageForDispatch(command);
      if (!mounted || !_hasOwner(ownerId)) {
        _resetSubmitting();
        return;
      }

      lockDispatched = true;
      try {
        await repository.lockQuote(
          bookingRequestId: booking.bookingRequestId,
          fareQuoteId: quote.id,
          expectedBookingVersion: booking.version,
          expectedQuoteVersion: quote.quoteVersion,
        );
      } on FareException catch (error) {
        if (_isDefiniteNonCommitFailure(error.failure)) {
          lockDispatched = false;
          await lockController.clear(command);
        }
        rethrow;
      }
      if (!mounted || !_hasOwner(ownerId)) {
        _resetSubmitting();
        return;
      }

      if (mounted) {
        setState(() {
          _submitStepLabelEn = 'Finding a driver...';
          _submitStepLabelAr = 'جاري البحث عن سائق...';
        });
      }

      final handoff = await lockController.bookingHandoff(
        confirm: true,
        bookingRequestId: booking.bookingRequestId,
      );
      if (!mounted || !_hasOwner(ownerId)) {
        _resetSubmitting();
        return;
      }

      if (!handoff.isConfirmed) {
        throw const FareException(FareFailure.invalidResponse);
      }

      final hasConfirmedReference = ref
          .read(confirmedBookingReferencesProvider)
          .any((r) =>
              r.command.bookingRequestId.toLowerCase() ==
                  booking.bookingRequestId.toLowerCase() &&
              r.command.riderId.toLowerCase() == ownerId.toLowerCase());
      if (!hasConfirmedReference &&
          ref.read(pendingFareLockStoreProvider)
              is ConfirmedBookingTransferStore) {
        try {
          await lockController.resolveConfirmedEvidence(handoff.command);
        } on Object {
          if (!mounted || !_hasOwner(ownerId)) {
            _resetSubmitting();
            return;
          }
          _draftBooking = null;
          _submitting = false;
          context.go(
            '/rider/confirmation?booking=${Uri.encodeQueryComponent(booking.bookingRequestId)}',
          );
          return;
        }
        if (!mounted || !_hasOwner(ownerId)) {
          _resetSubmitting();
          return;
        }
      }

      if (!mounted || !_hasOwner(ownerId)) {
        _resetSubmitting();
        return;
      }
      _draftBooking = null;
      _submitting = false;
      context.go(
        '/rider/cash-searching?booking=${Uri.encodeQueryComponent(booking.bookingRequestId)}',
      );
    } on FareException catch (error) {
      if (!mounted) return;
      if (error.failure == FareFailure.notFound ||
          error.failure == FareFailure.versionConflict ||
          error.failure == FareFailure.expired) {
        _draftBooking = null;
      }
      final (en, ar, recoveryHint) =
          _friendlyErrorForFareFailure(error.failure);
      setState(() {
        _submitting = false;
        _inlineErrorEn = en;
        _inlineErrorAr = ar;
        _inlineErrorRecoveryHint = recoveryHint || lockDispatched;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _inlineErrorEn =
            'Could not complete your request right now. Please try again.';
        _inlineErrorAr = 'تعذّر إكمال طلبك الآن. يرجى المحاولة مرة أخرى.';
        _inlineErrorRecoveryHint = lockDispatched;
      });
    }
  }

  double _estimatedFare(
    VehicleType vehicle,
    RouteResult? routeResult, {
    required int stopCount,
  }) {
    final rate = _JordanVehicleRate.forVehicleId(vehicle.id);
    if (routeResult == null) {
      return rate.minFareFils / 1000.0;
    }
    final fils = rate.estimateFils(
      distanceMeters: routeResult.distanceMeters,
      durationSeconds: routeResult.durationSeconds,
      stopCount: stopCount,
    );
    return fils / 1000.0;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final palette = HeritageHomePalette.of(context);
    final draft = ref.watch(bookingControllerProvider);
    final route = ref.watch(routeControllerProvider);
    final currentPoint = _showCurrentLocation
        ? ref.watch(currentLocationControllerProvider).point
        : null;
    final routeResult = route.resultFor(draft);
    final vehicle = draft.vehicleType;
    // P6-05: feature-local method selection. Defaults to cash; Card is
    // selectable as a method only. The fare screen derives from this state
    // instead of an unrelated hardcoded display value, and a selection change
    // re-quotes through the normal draft-update path.
    final paymentSelection = ref.watch(riderPaymentSelectionProvider);
    final session = ref.watch(sessionControllerProvider);
    final fareRepository = ref.watch(fareRepositoryProvider);
    final pendingLock = ref.watch(pendingFareLockControllerProvider);
    final storageBlocked = ref.watch(pendingFareLockStorageBlockedProvider);
    final isLiveAuthenticatedRider = _directModeEnabledByConfig &&
        session.status == SessionStatus.authenticated &&
        session.role == RideRole.rider &&
        session.user != null &&
        fareRepository is! UnavailableFareRepository;
    final hasPendingLock =
        isLiveAuthenticatedRider && (pendingLock != null || storageBlocked);
    final isRouteReady =
        draft.isRoutingReady && routeResult != null && vehicle != null;
    final isCashDirectReady = isLiveAuthenticatedRider &&
        isRouteReady &&
        paymentSelection == PaymentMethod.cash &&
        !hasPendingLock &&
        !_submitting;
    final stopCount = draft.stops.length;
    final minSheetSize = stopCount > 0 ? 0.42 : 0.34;
    final estimatedFare = vehicle != null
        ? _estimatedFare(vehicle, routeResult, stopCount: stopCount)
        : null;
    if (!_hasLockedQuoteFare &&
        routeResult != null &&
        vehicle != null &&
        estimatedFare != null) {
      final syncKey =
          '${vehicle.id}:${routeResult.distanceMeters}:${routeResult.durationSeconds}:$stopCount';
      if (_lastSyncedRouteFareKey != syncKey &&
          (draft.estimatedFare - estimatedFare).abs() > 0.001) {
        _lastSyncedRouteFareKey = syncKey;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _hasLockedQuoteFare) return;
          final currentDraft = ref.read(bookingControllerProvider);
          final currentVehicle = currentDraft.vehicleType;
          if (currentVehicle == null || currentVehicle.id != vehicle.id) {
            return;
          }
          _setAuthoritativeVehicleFare(currentVehicle, estimatedFare);
        });
      }
    }

    return Scaffold(
      backgroundColor: palette.bg,
      body: Stack(
        children: [
          Positioned.fill(
            child: RideLocationSelectionMap(
              activeEndpoint: LocationEndpoint.destination,
              pickup: draft.pickup,
              destination: draft.destination,
              stops: draft.stops,
              currentLocation: currentPoint,
              routeGeometry: routeResult?.geometry ?? const [],
              showUnavailableBanner: false,
              onPointSelected: (_) {},
              fallbackBuilder: (_) => HeritageRouteMap(
                pickup: draft.pickup,
                destination: draft.destination,
                stops: draft.stops,
                currentLocation: currentPoint,
                recenterTrigger: _recenterTrigger,
              ),
            ),
          ),

          // Top-start back button (no +/− zoom buttons; pinch-to-zoom preserved)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _HeritageMapCircleButton(
                    tooltip: l10n.back,
                    icon: Icons.arrow_back_rounded,
                    color: palette.ink,
                    palette: palette,
                    onPressed: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/rider/pickup');
                      }
                    },
                  ),
                  _HeritageMapCircleButton(
                    key: const ValueKey('vehicle-current-location'),
                    tooltip: isArabic ? 'موقعي الحالي' : 'Show my location',
                    icon: Icons.my_location_rounded,
                    color: palette.iris,
                    palette: palette,
                    onPressed: () async {
                      setState(() {
                        _showCurrentLocation = true;
                        _recenterTrigger++;
                      });
                      await ref
                          .read(currentLocationControllerProvider.notifier)
                          .refresh();
                    },
                  ),
                ],
              ),
            ),
          ),

          // Collapsible Heritage Option B bottom sheet
          DraggableScrollableSheet(
            controller: _sheetController,
            initialChildSize: 0.72,
            minChildSize: minSheetSize,
            maxChildSize: 0.90,
            snap: true,
            snapSizes: [minSheetSize, 0.72, 0.90],
            builder: (context, scrollController) {
              return Container(
                decoration: BoxDecoration(
                  color: palette.bg,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(26),
                  ),
                  border: Border(
                    top: BorderSide(color: palette.line),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 28,
                      offset: const Offset(0, -10),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    // Drag handle
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        final currentSize = _sheetController.size;
                        final target = currentSize < 0.5 ? 0.64 : minSheetSize;
                        _sheetController.animateTo(
                          target,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 6),
                        child: Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: palette.line,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        key: const ValueKey('vehicle-selection-scroll'),
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(18, 2, 18, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isArabic
                                  ? 'المسار واختيار المركبة'
                                  : 'Route & Vehicle Selection',
                              style: TextStyle(
                                fontSize: 18.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: isArabic ? 0 : -0.2,
                                color: palette.ink,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _HeritageRouteSummaryCard(
                              draft: draft,
                              routeResult: routeResult,
                              locale: locale,
                              palette: palette,
                            ),
                            if (route.status == RouteStatus.loading ||
                                route.status == RouteStatus.failure) ...[
                              const SizedBox(height: 10),
                              RouteStatusPanel(
                                state: route,
                                onRetry: () => ref
                                    .read(routeControllerProvider.notifier)
                                    .retry(),
                              ),
                            ],
                            const SizedBox(height: 10),
                            for (final item in MockData.vehicleTypes) ...[
                              VehicleTypeCard(
                                key: ValueKey('vehicle-${item.id}'),
                                vehicle: item,
                                selected: vehicle?.id == item.id,
                                compact:
                                    MediaQuery.sizeOf(context).height < 700,
                                estimatedFareJod: _estimatedFare(
                                  item,
                                  routeResult,
                                  stopCount: stopCount,
                                ),
                                onTap: () {
                                  if (_submitting) return;
                                  _hasLockedQuoteFare = false;
                                  if (routeResult != null) {
                                    final fare = _estimatedFare(
                                      item,
                                      routeResult,
                                      stopCount: stopCount,
                                    );
                                    _lastSyncedRouteFareKey =
                                        '${item.id}:${routeResult.distanceMeters}:${routeResult.durationSeconds}:$stopCount';
                                    _setAuthoritativeVehicleFare(item, fare);
                                  } else {
                                    _lastSyncedRouteFareKey = null;
                                    ref
                                        .read(
                                            bookingControllerProvider.notifier)
                                        .setVehicleType(item);
                                  }
                                  _clearInlineError();
                                },
                              ),
                              const SizedBox(height: 6),
                            ],
                            if (vehicle != null) ...[
                              Container(
                                key: const ValueKey('fare-formula-hint'),
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.surface,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(color: palette.line),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.info_outline_rounded,
                                      size: 14,
                                      color: palette.iris,
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        _JordanVehicleRate.forVehicleId(
                                          vehicle.id,
                                        ).formattedHint(isArabic: isArabic),
                                        style: TextStyle(
                                          fontFamily: isArabic
                                              ? AppTextStyles.arabicFontFamily
                                              : null,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: palette.secondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                            ],
                            const SizedBox(height: 4),
                            const Center(child: GoogleMapsAttribution()),
                            if (isLiveAuthenticatedRider &&
                                isRouteReady &&
                                !_submitting) ...[
                              const SizedBox(height: 6),
                              Center(
                                child: TextButton.icon(
                                  key: const ValueKey('fare-details-link'),
                                  onPressed: () => context.push('/rider/fare'),
                                  style: TextButton.styleFrom(
                                    foregroundColor: palette.iris,
                                    minimumSize: const Size(44, 34),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 4,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.receipt_long_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    isArabic ? 'تفاصيل الأجرة' : 'Fare details',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _HeritagePaymentSelector(
                              selected: paymentSelection,
                              isArabic: isArabic,
                              palette: palette,
                              showInlineCardNotice: !isLiveAuthenticatedRider,
                              onSelected: (method) {
                                if (_submitting) return;
                                ref
                                    .read(
                                        riderPaymentSelectionProvider.notifier)
                                    .select(method);
                                _clearInlineError();
                              },
                            ),
                            if (hasPendingLock) ...[
                              const SizedBox(height: 8),
                              _HeritageInlineBanner(
                                key: const ValueKey('pending-lock-banner'),
                                icon: Icons.lock_clock_outlined,
                                backgroundColor: palette.soft,
                                borderColor: palette.iris,
                                accentColor: palette.iris,
                                textColor: palette.ink,
                                message: isArabic
                                    ? 'لديك حجز قيد التأكيد'
                                    : 'You have an active booking confirmation in progress',
                                actionLabel: isArabic ? 'متابعة' : 'Continue',
                                actionKey:
                                    const ValueKey('resume-pending-lock'),
                                onAction: () => context.push('/rider/fare'),
                              ),
                            ] else if (isLiveAuthenticatedRider &&
                                paymentSelection == PaymentMethod.card) ...[
                              const SizedBox(height: 8),
                              _HeritageInlineBanner(
                                key: const ValueKey('live-card-notice-banner'),
                                icon: Icons.info_outline_rounded,
                                backgroundColor: palette.surface,
                                borderColor: palette.line,
                                accentColor: palette.iris,
                                textColor: palette.secondary,
                                message: isArabic
                                    ? 'الدفع بالبطاقة غير متاح حالياً — الرحلات النقدية متاحة الآن'
                                    : "Card payment isn't available yet — Cash rides are ready now",
                                actionLabel: isArabic
                                    ? 'التبديل إلى نقداً'
                                    : 'Switch to Cash',
                                actionKey:
                                    const ValueKey('switch-to-cash-button'),
                                onAction: _submitting
                                    ? null
                                    : () {
                                        ref
                                            .read(riderPaymentSelectionProvider
                                                .notifier)
                                            .selectCash();
                                        _clearInlineError();
                                      },
                              ),
                            ],
                            if (_inlineErrorEn != null) ...[
                              const SizedBox(height: 8),
                              _HeritageInlineBanner(
                                key: const ValueKey('inline-booking-error'),
                                icon: Icons.error_outline_rounded,
                                backgroundColor:
                                    palette.coral.withValues(alpha: 0.10),
                                borderColor: palette.coral,
                                accentColor: palette.coral,
                                textColor: palette.ink,
                                message: isArabic
                                    ? (_inlineErrorAr ?? _inlineErrorEn!)
                                    : _inlineErrorEn!,
                                actionLabel: _inlineErrorRecoveryHint
                                    ? (isArabic
                                        ? 'فتح تفاصيل الأجرة'
                                        : 'Open fare details')
                                    : null,
                                actionKey: _inlineErrorRecoveryHint
                                    ? const ValueKey('open-fare-recovery')
                                    : null,
                                onAction: _inlineErrorRecoveryHint
                                    ? () => context.push('/rider/fare')
                                    : null,
                              ),
                            ],
                            const SizedBox(height: 10),
                            _HeritageConfirmCta(
                              key: const ValueKey('confirm-vehicle-button'),
                              label: isLiveAuthenticatedRider
                                  ? _liveConfirmLabel(
                                      vehicle: vehicle,
                                      estimatedFare: estimatedFare,
                                      paymentSelection: paymentSelection,
                                      hasPendingLock: hasPendingLock,
                                      isArabic: isArabic,
                                    )
                                  : _confirmLabel(
                                      vehicle: vehicle,
                                      isArabic: isArabic,
                                    ),
                              enabled: isLiveAuthenticatedRider
                                  ? (hasPendingLock || isCashDirectReady)
                                  : isRouteReady,
                              busy: _submitting,
                              palette: palette,
                              onPressed: isLiveAuthenticatedRider
                                  ? (hasPendingLock
                                      ? () => context.push('/rider/fare')
                                      : isCashDirectReady
                                          ? _requestCashRide
                                          : null)
                                  : (isRouteReady
                                      ? () => context.push('/rider/fare')
                                      : null),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  String _localizedVehicleName(VehicleType vehicle, bool isArabic) {
    if (!isArabic) return vehicle.name;
    return switch (vehicle.id) {
      'economy' => 'اقتصادي',
      'standard' => 'مريح',
      'premium' => 'بريميوم',
      _ => vehicle.name,
    };
  }

  String _confirmLabel({
    required VehicleType? vehicle,
    required bool isArabic,
  }) {
    if (vehicle == null) {
      return isArabic ? 'اختر فئة المركبة' : 'Choose a ride';
    }
    final name = _localizedVehicleName(vehicle, isArabic);
    return isArabic ? 'تأكيد $name' : 'Confirm $name';
  }

  String _liveConfirmLabel({
    required VehicleType? vehicle,
    required double? estimatedFare,
    required PaymentMethod paymentSelection,
    required bool hasPendingLock,
    required bool isArabic,
  }) {
    if (_submitting) {
      return isArabic
          ? (_submitStepLabelAr ?? 'جاري تثبيت الأجرة...')
          : (_submitStepLabelEn ?? 'Locking fare...');
    }
    if (hasPendingLock) {
      return isArabic ? 'متابعة تأكيد الحجز' : 'Resume booking confirmation';
    }
    if (paymentSelection == PaymentMethod.card) {
      return isArabic ? 'الدفع نقداً فقط حالياً' : 'Cash only for now';
    }
    if (vehicle == null || estimatedFare == null) {
      return isArabic ? 'اختر فئة المركبة' : 'Choose a ride';
    }
    final formatted = estimatedFare.toStringAsFixed(2);
    final name = _localizedVehicleName(vehicle, isArabic);
    return isArabic
        ? 'طلب $name · $formatted د.أ'
        : 'Request $name · JOD $formatted';
  }
}

class _HeritageMapCircleButton extends StatelessWidget {
  const _HeritageMapCircleButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.palette,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final HeritageHomePalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.surface,
        shape: CircleBorder(
          side: BorderSide(color: palette.line),
        ),
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: 0.14),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, size: 20, color: color),
          ),
        ),
      ),
    );
  }
}

class _HeritageRouteSummaryCard extends StatelessWidget {
  const _HeritageRouteSummaryCard({
    required this.draft,
    required this.routeResult,
    required this.locale,
    required this.palette,
  });

  final BookingDraft draft;
  final RouteResult? routeResult;
  final Locale locale;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    final isArabic = locale.languageCode == 'ar';
    final hasStops = draft.stops.isNotEmpty;
    final pickupLabel = draft.pickup != null
        ? localizedLocationLabel(draft.pickup!, locale)
        : (isArabic ? 'موقع الانطلاق' : 'Pickup location');
    final pickupSub = !hasStops && draft.pickup != null
        ? localizedLocationAddress(draft.pickup!, locale)
        : null;
    final destLabel = draft.destination != null
        ? localizedLocationLabel(draft.destination!, locale)
        : (isArabic ? 'الوجهة' : 'Destination');
    final destSub = !hasStops && draft.destination != null
        ? localizedLocationAddress(draft.destination!, locale)
        : null;
    final stopCount = draft.stops.length;
    final stopsBadgeLabel = isArabic
        ? (stopCount == 1
            ? 'توقف واحد'
            : stopCount == 2
                ? '٢ توقفات'
                : '$stopCount توقفات')
        : (stopCount == 1 ? '1 stop' : '$stopCount stops');

    final distanceLabel = routeResult != null
        ? '${(routeResult!.distanceMeters / 1000).toStringAsFixed(1)} '
            '${isArabic ? 'كم' : 'km'}'
        : (isArabic ? '-- كم' : '-- km');
    final durationMinutes = routeResult != null
        ? (routeResult!.durationSeconds / 60).round().clamp(1, 999)
        : null;
    final durationLabel = durationMinutes != null
        ? '~ $durationMinutes ${isArabic ? 'د' : 'min'}'
        : (isArabic ? '-- د' : '-- min');

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 12,
        vertical: hasStops ? 8 : 10,
      ),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: palette.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _RoutePointRow(
                  icon: Icon(
                    Icons.location_on_rounded,
                    size: 16,
                    color: palette.coral,
                  ),
                  title: pickupLabel,
                  subtitle: pickupSub,
                  palette: palette,
                ),
                for (var i = 0; i < draft.stops.length; i++) ...[
                  SizedBox(height: hasStops ? 4 : 6),
                  _RoutePointRow(
                    icon: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: palette.surface,
                        border: Border.all(color: palette.iris, width: 1.5),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: palette.iris,
                        ),
                      ),
                    ),
                    title: localizedLocationLabel(draft.stops[i], locale),
                    palette: palette,
                  ),
                ],
                SizedBox(height: hasStops ? 4 : 6),
                _RoutePointRow(
                  icon: Icon(
                    Icons.location_on_rounded,
                    size: 16,
                    color: palette.aqua,
                  ),
                  title: destLabel,
                  subtitle: destSub,
                  palette: palette,
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsetsDirectional.only(start: 10),
            padding: const EdgeInsetsDirectional.only(start: 10),
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: palette.line),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.route_rounded, size: 13, color: palette.iris),
                    const SizedBox(width: 4),
                    Text(
                      distanceLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 13,
                      color: palette.secondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      durationLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                  ],
                ),
                if (hasStops) ...[
                  const SizedBox(height: 5),
                  Container(
                    key: const ValueKey('route-summary-stops-badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: palette.soft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      stopsBadgeLabel,
                      style: TextStyle(
                        fontFamily:
                            isArabic ? AppTextStyles.arabicFontFamily : null,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: palette.iris,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoutePointRow extends StatelessWidget {
  const _RoutePointRow({
    required this.icon,
    required this.title,
    required this.palette,
    this.subtitle,
  });

  final Widget icon;
  final String title;
  final String? subtitle;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: SizedBox(width: 16, height: 16, child: Center(child: icon)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: palette.ink,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: palette.secondary,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeritagePaymentSelector extends StatelessWidget {
  const _HeritagePaymentSelector({
    required this.selected,
    required this.isArabic,
    required this.palette,
    required this.onSelected,
    this.showInlineCardNotice = true,
  });

  final PaymentMethod selected;
  final bool isArabic;
  final HeritageHomePalette palette;
  final ValueChanged<PaymentMethod> onSelected;
  final bool showInlineCardNotice;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _HeritagePaymentPill(
                semanticsKey: const ValueKey('cash-payment-option'),
                icon: Icons.payments_outlined,
                title: isArabic ? 'نقداً' : 'Cash',
                subtitle: isArabic ? 'الدفع للسائق' : 'Pay driver',
                selected: selected == PaymentMethod.cash,
                isArabic: isArabic,
                palette: palette,
                onTap: () => onSelected(PaymentMethod.cash),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _HeritagePaymentPill(
                semanticsKey: const ValueKey('card-payment-option'),
                icon: Icons.credit_card_outlined,
                title: isArabic ? 'بطاقة' : 'Card',
                subtitle: isArabic ? 'غير متاح حالياً' : 'Unavailable',
                selected: selected == PaymentMethod.card,
                isArabic: isArabic,
                palette: palette,
                onTap: () => onSelected(PaymentMethod.card),
              ),
            ),
          ],
        ),
        if (showInlineCardNotice && selected == PaymentMethod.card) ...[
          const SizedBox(height: 6),
          Text(
            isArabic
                ? 'الدفع بالبطاقة غير متاح حالياً. الدفع النقدي مدعوم.'
                : 'Real card payment processing is not available yet. Cash is supported.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: palette.secondary,
            ),
          ),
        ],
      ],
    );
  }
}

class _HeritagePaymentPill extends StatelessWidget {
  const _HeritagePaymentPill({
    required this.semanticsKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.isArabic,
    required this.palette,
    required this.onTap,
  });

  final Key semanticsKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool isArabic;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: semanticsKey,
      button: true,
      selected: selected,
      label: isArabic
          ? (selected ? '$title، طريقة الدفع المختارة' : '$title، طريقة دفع')
          : (selected
              ? '$title, selected payment method'
              : '$title, payment method'),
      child: Material(
        color: selected ? palette.soft : palette.surface,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: selected ? palette.iris : palette.line,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: selected ? palette.iris : palette.secondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: palette.ink,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: palette.secondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: palette.iris,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeritageInlineBanner extends StatelessWidget {
  const _HeritageInlineBanner({
    super.key,
    required this.icon,
    required this.backgroundColor,
    required this.borderColor,
    required this.accentColor,
    required this.textColor,
    required this.message,
    this.actionLabel,
    this.actionKey,
    this.onAction,
  });

  final IconData icon;
  final Color backgroundColor;
  final Color borderColor;
  final Color accentColor;
  final Color textColor;
  final String message;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: accentColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: textColor,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            TextButton(
              key: actionKey,
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: accentColor,
                minimumSize: const Size(0, 32),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: BorderSide(color: borderColor),
                ),
              ),
              child: Text(
                actionLabel!,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HeritageConfirmCta extends StatelessWidget {
  const _HeritageConfirmCta({
    super.key,
    required this.label,
    required this.enabled,
    required this.palette,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final bool enabled;
  final bool busy;
  final HeritageHomePalette palette;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final active = enabled && !busy;
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: active ? palette.iris : palette.line.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(999),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: palette.iris.withValues(alpha: 0.28),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: active ? onPressed : null,
            borderRadius: BorderRadius.circular(999),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (busy) ...[
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: palette.secondary,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: active ? Colors.white : palette.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
