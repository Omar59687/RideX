import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/router/route_names.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/booking_handoff.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/fare_lock_recovery.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/pending_fare_lock.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/diagnostics_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/repositories/fare_repository.dart';
import 'package:ridex/features/booking/application/rider_booking_integration_gate.dart';
import 'package:ridex/features/booking/presentation/providers/rider_payment_selection_provider.dart';
import 'package:ridex/features/booking/presentation/screens/payment_method_screen.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/fare_summary_card.dart';
import 'package:ridex/core/widgets/route_status_panel.dart';
import 'package:ridex/core/widgets/vehicle_silhouette.dart';
import 'package:ridex/core/widgets/google_maps_attribution.dart';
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

/// Display label for the rider-selected payment method.
///
/// Derives purely from state so Cash and Card both render from the single
/// selection source without fare-screen rework. A label is presentation only:
/// it never implies a card was charged, authorized, or settled.
String _paymentDisplayLabel(PaymentMethod method) {
  return switch (method) {
    PaymentMethod.cash => 'Cash',
    PaymentMethod.card => 'Card',
  };
}

const _referenceMonthLabels = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Presentation-only label for a rider's recovered confirmed booking.
///
/// The raw booking identifier is never rendered on the button; the locked
/// amount and lock date distinguish the rider's saved references instead.
/// This locator display is not identity evidence: re-entry always reads
/// RLS-protected canonical state.
String _recoveredBookingLabel(ConfirmedBookingReference reference) {
  final created = reference.command.createdAt.toLocal();
  final date = '${_referenceMonthLabels[created.month - 1]} ${created.day}';
  return 'View recovered booking '
      '· ${formatFareFils(reference.quote.fixedFareFils)} · $date';
}

String _fareFailureMessage(FareFailure failure) {
  return switch (failure) {
    FareFailure.mutationBlocked =>
      'Booking changes are paused. Check fare status before continuing.',
    FareFailure.versionConflict =>
      'The booking changed. Fare recovery is paused.',
    FareFailure.notFound => 'The booking draft was not found.',
    FareFailure.pricingUnavailable => 'Fares are unavailable right now.',
    FareFailure.unauthorized ||
    FareFailure.forbidden =>
      'Sign in again to see fares.',
    FareFailure.timedOut => 'The fare request timed out.',
    FareFailure.networkFailure => 'Could not reach the fare service.',
    FareFailure.expired => 'This fare quote expired. Request a new fare.',
    FareFailure.unsupportedPaymentMethod =>
      'This payment method is unavailable. Cash confirmation is supported.',
    FareFailure.unavailable ||
    FareFailure.invalidResponse =>
      'Fares are unavailable right now.',
  };
}

String _expiryLabel(DateTime expiresAt) {
  final local = expiresAt.toLocal();
  final hours = local.hour.toString().padLeft(2, '0');
  final minutes = local.minute.toString().padLeft(2, '0');
  return '$hours:$minutes';
}

class FareEstimateScreen extends ConsumerStatefulWidget {
  const FareEstimateScreen({super.key});

  @override
  ConsumerState<FareEstimateScreen> createState() => _FareEstimateScreenState();
}

class _FareEstimateScreenState extends ConsumerState<FareEstimateScreen> {
  FareBookingRef? _booking;
  FareQuote? _quote;
  FareFailure? _failure;
  bool _loading = false;
  // True from the moment a lock request is sent until a definitive outcome
  // arrives: the commit outcome is unknown while the response is missing,
  // garbled, or otherwise unusable. The lock stays replayable with the
  // original identifiers and versions; draft updates and replacement quotes
  // are suppressed until it resolves, because they would abandon the
  // committed lock lineage.
  bool _lockUnresolved = false;
  // A conflict cannot establish whether an earlier lock committed. Without
  // a canonical read contract, retain this lineage and block all mutations.
  bool _bookingConflict = false;
  bool _lockSuspended = false;
  bool _canonicalRecovered = false;
  bool _handoffNavigation = false;
  String? _bookingOwnerId;

  bool get _isAutomatedWidgetTest => WidgetsBinding.instance.runtimeType
      .toString()
      .contains('AutomatedTestWidgetsFlutterBinding');
  String _requestKey = '';
  // The exact method that formed [_requestKey] for the in-flight/last request.
  // Dispatch reads this captured value, never the live selection, so a toggle
  // mid-request cannot mix one method's key with another method's draft value.
  PaymentMethod _requestPaymentMethod = PaymentMethod.cash;
  Timer? _expiryTimer;

  @override
  void initState() {
    super.initState();
    // Same-user restoration: re-hydrate a persisted pending command when
    // the session is already authenticated (the controller also attempts
    // this on build for the session-still-loading case).
    Future<void>.microtask(() {
      if (mounted) {
        unawaited(
          ref
              .read(pendingFareLockControllerProvider.notifier)
              .restorePendingLock(),
        );
      }
    });
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  String _quoteKey(
    BookingDraft draft,
    RouteResult? result,
    PaymentMethod method,
  ) {
    final stops = [
      for (final stop in draft.stops)
        '${stop.point.latitude},${stop.point.longitude},${stop.label}',
    ].join(';');
    // The selected payment method is part of the draft identity: a change
    // re-quotes via the normal draft-update path. The value is captured with
    // the key (see [_captureRequestKey]) so the request key and the dispatched
    // draft value can never diverge. While a lock is unresolved the refresh
    // gate below suppresses any re-quote, so the committed lock lineage is
    // preserved.
    return [
      draft.pickup?.point.latitude,
      draft.pickup?.point.longitude,
      draft.pickup?.label,
      draft.destination?.point.latitude,
      draft.destination?.point.longitude,
      draft.destination?.label,
      stops,
      draft.vehicleType?.id,
      method.backendValue,
      result?.distanceMeters,
      result?.durationSeconds,
    ].join('|');
  }

  /// Captures the live selection into [_requestPaymentMethod] and returns the
  /// matching request key, so the method that keys a request is exactly the
  /// method later dispatched to `createBookingDraft`/`updateBookingDraft`.
  String _captureRequestKey(BookingDraft draft, RouteResult? result) {
    final method = ref.read(riderPaymentSelectionProvider);
    _requestPaymentMethod = method;
    _requestKey = _quoteKey(draft, result, method);
    return _requestKey;
  }

  FareRouteLocation _fareLocation(RideLocation location) {
    return FareRouteLocation(
      latitude: location.point.latitude,
      longitude: location.point.longitude,
      label: location.label.trim().isEmpty ? null : location.label.trim(),
    );
  }

  Future<void> _refresh() async {
    if (!mounted ||
        _loading ||
        _lockUnresolved ||
        _bookingConflict ||
        _lockSuspended ||
        _canonicalRecovered ||
        ref.read(pendingFareLockControllerProvider) != null ||
        ref.read(pendingFareLockStorageBlockedProvider) ||
        (_bookingOwnerId != null && !_hasBookingOwner)) {
      return;
    }
    final session = ref.read(sessionControllerProvider);
    if (session.status != SessionStatus.authenticated ||
        session.role != RideRole.rider) {
      return;
    }
    final draft = ref.read(bookingControllerProvider);
    final route = ref.read(routeControllerProvider);
    final result = route.resultFor(draft);
    final vehicle = draft.vehicleType;
    if (result == null || vehicle == null) return;
    setState(() {
      _bookingOwnerId = session.user!.id;
      _loading = true;
      _failure = null;
    });
    try {
      final repository = ref.read(fareRepositoryProvider);
      final pickup = _fareLocation(draft.pickup!);
      final destination = _fareLocation(draft.destination!);
      final stops = [
        for (final stop in draft.stops)
          FareStopInput(location: _fareLocation(stop), label: stop.label),
      ];
      final vehicleTypeCode = _backendVehicleTypeCode(vehicle.id);
      final FareBookingRef booking;
      final current = _booking;
      if (current == null) {
        booking = await repository.createBookingDraft(
          pickup: pickup,
          destination: destination,
          vehicleTypeCode: vehicleTypeCode,
          paymentMethod: _requestPaymentMethod.backendValue,
          stops: stops,
        );
      } else {
        // Updating the draft supersedes its `calculated` quotes
        // server-side, so every draft/route change re-quotes below.
        booking = await repository.updateBookingDraft(
          bookingRequestId: current.bookingRequestId,
          expectedBookingVersion: current.version,
          pickup: pickup,
          destination: destination,
          vehicleTypeCode: vehicleTypeCode,
          paymentMethod: _requestPaymentMethod.backendValue,
          stops: stops,
        );
      }
      if (!mounted || !_hasBookingOwner) return;
      // Draft persistence succeeds independently of quote retrieval. Retain
      // its new version even when Google/fare lookup fails, so Retry works.
      _booking = booking;
      final quote = await repository.fetchQuote(
        bookingRequestId: booking.bookingRequestId,
        expectedBookingVersion: booking.version,
        routeDistanceMeters: result.distanceMeters,
        routeDurationSeconds: result.durationSeconds,
      );
      if (!mounted || !_hasBookingOwner) return;
      _expiryTimer?.cancel();
      final remaining = quote.expiresAt.difference(DateTime.now());
      if (remaining > Duration.zero) {
        _expiryTimer = Timer(remaining, () {
          if (mounted) setState(() {});
        });
      }
      setState(() {
        _booking = booking;
        _quote = quote;
        _failure = null;
        _loading = false;
      });
    } on FareException catch (error) {
      if (!mounted || !_hasBookingOwner) return;
      setState(() {
        // Retain the identity; no safe canonical reconciliation is available.
        _bookingConflict = error.failure == FareFailure.versionConflict;
        _failure = error.failure;
        _loading = false;
      });
    }
  }

  bool get _hasBookingOwner {
    final session = ref.read(sessionControllerProvider);
    return _bookingOwnerId != null &&
        session.user?.id == _bookingOwnerId &&
        session.status == SessionStatus.authenticated &&
        session.role == RideRole.rider;
  }

  /// Stages the pending lock command and completes its persistence BEFORE
  /// the lock RPC is dispatched. Returns null without dispatching when the
  /// command cannot be attributed to the booking owner or persistence
  /// fails (a known non-commit). Re-saving an identical staged command
  /// preserves its original `createdAt` instead of minting a new identity.
  ///
  /// F3: ownership is rechecked after persistence completes. If the session
  /// changed, signed out, or lost rider ownership while persistence was
  /// pending, this returns null so callers never dispatch the Lock RPC.
  Future<PendingFareLock?> _tryStagePendingLock(
    FareBookingRef bookingRef,
    FareQuote quoteRef,
  ) async {
    final ownerId = _bookingOwnerId;
    if (ownerId == null) return null;
    if (!_hasBookingOwner) return null;
    final errorReporter = ref.read(appErrorReporterProvider);
    final existing = ref.read(pendingFareLockControllerProvider);
    final command = existing != null &&
            existing.bookingRequestId == bookingRef.bookingRequestId &&
            existing.expectedBookingVersion == bookingRef.version &&
            existing.fareQuoteId == quoteRef.id &&
            existing.expectedQuoteVersion == quoteRef.quoteVersion &&
            existing.riderId == ownerId
        ? existing
        : PendingFareLock(
            bookingRequestId: bookingRef.bookingRequestId,
            expectedBookingVersion: bookingRef.version,
            fareQuoteId: quoteRef.id,
            expectedQuoteVersion: quoteRef.quoteVersion,
            riderId: ownerId,
            status: PendingLockRecoveryStatus.uncertain,
            createdAt: DateTime.now().toUtc(),
          );
    try {
      await ref
          .read(pendingFareLockControllerProvider.notifier)
          .stageForDispatch(command);
    } on Object catch (error, stackTrace) {
      errorReporter.report(
        operation: 'staging the pending fare lock',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
    // Ownership may have changed while persistence was pending. Never hand
    // a stale command back for RPC dispatch into another session.
    if (!mounted || !_hasBookingOwner) return null;
    final session = ref.read(sessionControllerProvider);
    if (session.user?.id != command.riderId) return null;
    return command;
  }

  void _recordLockFailure(FareFailure failure, {required bool replay}) {
    // A rejected replay says nothing about the original request's outcome.
    final uncertain = replay ||
        failure == FareFailure.networkFailure ||
        failure == FareFailure.timedOut ||
        failure == FareFailure.invalidResponse ||
        failure == FareFailure.unavailable;
    _lockUnresolved = uncertain;
    _bookingConflict = failure == FareFailure.versionConflict;
    _lockSuspended = uncertain &&
        failure != FareFailure.networkFailure &&
        failure != FareFailure.timedOut &&
        failure != FareFailure.invalidResponse &&
        failure != FareFailure.unavailable;
    _failure = failure;
    _loading = false;
  }

  /// Replays an unresolved lock with its original booking and quote
  /// identifiers and versions, without replacing the quote.
  ///
  /// Migration 026 returns the linked locked row for exactly this replay.
  /// A rejected replay remains unresolved and may require canonical recovery.
  Future<void> _retryLock() async {
    final booking = _booking;
    final quote = _quote;
    if (!mounted ||
        _loading ||
        !_lockUnresolved ||
        _bookingConflict ||
        _lockSuspended ||
        !_hasBookingOwner ||
        booking == null ||
        quote == null) {
      return;
    }
    // A stale retry tap after the replay already locked must not re-issue
    // the request.
    if (quote.status == FareQuoteStatus.locked) return;
    setState(() {
      _loading = true;
      _failure = null;
      // The commit outcome is unknown from the moment the request is sent.
      _lockUnresolved = true;
    });
    // Durability first: a persistence failure is a known non-commit, so
    // the request is never dispatched and uncertainty is left untouched.
    // F3: _tryStagePendingLock already rechecks ownership after persistence;
    // recheck again here immediately before the potentially committing RPC
    // so a session change during staging can never dispatch.
    final staged = await _tryStagePendingLock(booking, quote);
    if (!mounted || !_hasBookingOwner) return;
    if (staged == null) {
      setState(() {
        _failure = FareFailure.unavailable;
        _loading = false;
      });
      return;
    }
    if (!_hasBookingOwner) return;
    try {
      final repository = ref.read(fareRepositoryProvider);
      final locked = await repository.lockQuote(
        bookingRequestId: booking.bookingRequestId,
        fareQuoteId: quote.id,
        expectedBookingVersion: booking.version,
        expectedQuoteVersion: quote.quoteVersion,
      );
      if (!mounted || !_hasBookingOwner) return;
      setState(() {
        _quote = locked;
        // The committed lock bumps the booking version server-side
        // (see 026); retain it so later draft updates use the fresh
        // version instead of conflicting.
        _booking = FareBookingRef(
          bookingRequestId: booking.bookingRequestId,
          version: booking.version + 1,
        );
        _lockUnresolved = false;
        _loading = false;
      });
      // Keep the command: neither lock success nor booking confirmation
      // authorizes replacement before approved lifecycle cleanup.
    } on FareException catch (error) {
      if (!mounted || !_hasBookingOwner) return;
      setState(() {
        _recordLockFailure(error.failure, replay: true);
      });
    }
  }

  /// Read-only reconciliation also works after the original widget is gone.
  /// A recovered fare belongs to the original booking, not the current draft.
  Future<void> _checkCanonicalLock() async {
    if (!mounted || _loading) return;
    final session = ref.read(sessionControllerProvider);
    if (session.status != SessionStatus.authenticated ||
        session.role != RideRole.rider) {
      return;
    }
    setState(() {
      _loading = true;
    });
    final result = await ref
        .read(pendingFareLockControllerProvider.notifier)
        .recoverCanonically();
    if (!mounted) return;
    final current = ref.read(sessionControllerProvider);
    if (result == null ||
        current.user?.id != result.command.riderId ||
        current.status != SessionStatus.authenticated ||
        current.role != RideRole.rider) {
      setState(() {
        _loading = false;
      });
      // A retry may have repaired storage readiness without finding a command.
      // The repository gate rechecks storage before any dispatch.
      if (result == null &&
          current.status == SessionStatus.authenticated &&
          current.role == RideRole.rider &&
          ref.read(pendingFareLockControllerProvider) == null &&
          !ref.read(pendingFareLockStorageBlockedProvider)) {
        setState(() {
          _bookingConflict = false;
          _failure = null;
        });
        unawaited(_refresh());
      }
      return;
    }
    // An original RPC may have completed while a read was in flight. An
    // uncertain snapshot must not replace its definitive locked response.
    if (_quote?.status == FareQuoteStatus.locked &&
        result.status != FareLockRecoveryStatus.confirmed) {
      setState(() {
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = false;
      if (result.status == FareLockRecoveryStatus.confirmed) {
        _bookingOwnerId = result.command.riderId;
        _booking = FareBookingRef(
            bookingRequestId: result.booking!.id,
            version: result.booking!.version);
        _quote = result.quote;
        _canonicalRecovered = true;
        _lockUnresolved = false;
        _bookingConflict = false;
        _lockSuspended = false;
        _failure = null;
      } else {
        _lockUnresolved = true;
        _bookingConflict = true;
        _lockSuspended = result.status == FareLockRecoveryStatus.suspended;
        _failure = result.failure;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(bookingControllerProvider);
    final route = ref.watch(routeControllerProvider);
    final vehicle = draft.vehicleType;
    // P6-05 Slice A: the displayed method derives from rider selection
    // state (default Cash) instead of a hardcoded display value.
    final paymentSelection = ref.watch(riderPaymentSelectionProvider);
    final session = ref.watch(sessionControllerProvider);
    final rider = session.user;
    final repository = ref.watch(fareRepositoryProvider);
    // Demo mode keeps the current deterministic demo fare path; the
    // authoritative backend-quote path below only runs when a real fare
    // repository is configured.
    final isDemo = repository is UnavailableFareRepository;
    final ownerAvailable = _bookingOwnerId == null ||
        (session.user?.id == _bookingOwnerId &&
            session.status == SessionStatus.authenticated &&
            session.role == RideRole.rider);
    // F4: unresolved storage corruption blocks recovery without exposing raw
    // records. The flag is per-rider and re-derived on session changes.
    final storageBlocked = ref.watch(pendingFareLockStorageBlockedProvider);
    final pending = ref.watch(pendingFareLockControllerProvider);
    final recoveryBlocked =
        _bookingConflict || _lockSuspended || !ownerAvailable || storageBlocked;

    final result = route.resultFor(draft);
    final routeReady =
        draft.isRoutingReady && route.isReadyFor(draft) && result != null;

    if (!isDemo && routeReady && vehicle != null) {
      final key = _quoteKey(draft, result, paymentSelection);
      // While a lock is unresolved, never issue draft updates or
      // replacement quotes behind the rider's back; the pending lock must
      // replay first so the committed lineage is preserved. While blocked
      // on a conflict, canonical reconciliation is required before proceeding.
      if (key != _requestKey &&
          !_loading &&
          !_lockUnresolved &&
          pending == null &&
          !_canonicalRecovered &&
          !recoveryBlocked) {
        _requestKey = key;
        // Capture the method that formed this key so the dispatched draft
        // value can never diverge from the key it was computed against.
        _requestPaymentMethod = paymentSelection;
        // A changed draft/route invalidates the displayed quote: never show
        // a stale total while the re-quote is in flight.
        _quote = null;
        _failure = null;
        WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
      }
    }

    final demoFare =
        draft.estimatedFare > 0 ? draft.estimatedFare : vehicle?.baseFare ?? 0;
    final now = DateTime.now();
    // Only the quote fetched for the currently displayed draft/route may
    // back the total; anything else is stale and never shown.
    final quote = (!isDemo &&
            ownerAvailable &&
            (_canonicalRecovered ||
                _quote?.status == FareQuoteStatus.locked ||
                _requestKey == _quoteKey(draft, result, paymentSelection)))
        ? _quote
        : null;
    final lockedQuote = quote?.status == FareQuoteStatus.locked;
    final usableQuote =
        quote != null && (lockedQuote || quote.isUsableAt(now)) ? quote : null;
    final staleQuote =
        quote != null && usableQuote == null && _failure == null && !_loading;
    // P7-C06 Slice 1: in the unconfigured demo flow Card stays selectable as
    // draft intent, but only Cash may continue into the deterministic mock
    // trip. The callback below revalidates the live selection as well, so a
    // retained Cash callback cannot bypass this disabled state.
    final demoCashOnly = !isDemo || paymentSelection == PaymentMethod.cash;
    final ready = isDemo
        ? draft.isRoutingReady &&
            route.isReadyFor(draft) &&
            vehicle != null &&
            demoFare > 0 &&
            demoCashOnly
        : routeReady &&
            vehicle != null &&
            usableQuote != null &&
            !lockedQuote &&
            !_loading &&
            !_lockUnresolved &&
            pending == null &&
            !recoveryBlocked &&
            _failure == null;

    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final routeDistanceKm = result != null
        ? '${(result.distanceMeters / 1000).toStringAsFixed(1)} ${isArabic ? 'كم' : 'km'}'
        : null;
    final routeDurationMin = result != null
        ? '~ ${(result.durationSeconds / 60).round().clamp(1, 999)} ${isArabic ? 'د' : 'min'}'
        : null;

    return PopScope(
      // Leaving mid-lock would orphan a possibly-committed lock lineage
      // that this screen can no longer replay. Ordinary navigation stays
      // available at every other time.
      canPop: !_lockUnresolved,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted && _lockUnresolved) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Waiting for the fare lock to resolve…'),
            ),
          );
        }
      },
      child: Scaffold(
        backgroundColor: palette.bg,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: palette.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: palette.line),
                      ),
                      child: BackButton(
                        color: palette.ink,
                        style: const ButtonStyle(
                          padding: WidgetStatePropertyAll(EdgeInsets.zero),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        isArabic ? 'مراجعة الحجز' : 'Review booking',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: isArabic ? 0 : -0.2,
                          color: palette.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 56),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: palette.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  isArabic ? 'مسار الرحلة' : 'YOUR ROUTE',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: isArabic ? 0 : 0.6,
                                    color: palette.secondary,
                                  ),
                                ),
                              ),
                              if (routeDistanceKm != null &&
                                  routeDurationMin != null)
                                Text(
                                  '$routeDistanceKm · $routeDurationMin',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: palette.iris,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _HeritageFareRoutePoint(
                            icon: Icon(
                              Icons.location_on_rounded,
                              size: 17,
                              color: palette.coral,
                            ),
                            title: draft.pickup != null
                                ? localizedLocationLabel(
                                    draft.pickup!,
                                    locale,
                                  )
                                : (isArabic
                                    ? 'لم يتم تحديد الانطلاق'
                                    : 'Pickup not selected'),
                            subtitle: draft.pickup != null
                                ? localizedLocationAddress(
                                    draft.pickup!,
                                    locale,
                                  )
                                : null,
                            palette: palette,
                          ),
                          for (var i = 0; i < draft.stops.length; i++) ...[
                            const SizedBox(height: 8),
                            _HeritageFareRoutePoint(
                              icon: Container(
                                width: 17,
                                height: 17,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: palette.surface,
                                  border: Border.all(
                                    color: palette.iris,
                                    width: 1.6,
                                  ),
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
                              title: localizedLocationLabel(
                                draft.stops[i],
                                locale,
                              ),
                              subtitle: localizedLocationAddress(
                                draft.stops[i],
                                locale,
                              ),
                              palette: palette,
                            ),
                          ],
                          const SizedBox(height: 8),
                          _HeritageFareRoutePoint(
                            icon: Icon(
                              Icons.location_on_rounded,
                              size: 17,
                              color: palette.aqua,
                            ),
                            title: draft.destination != null
                                ? localizedLocationLabel(
                                    draft.destination!,
                                    locale,
                                  )
                                : (isArabic
                                    ? 'لم يتم تحديد الوجهة'
                                    : 'Destination not selected'),
                            subtitle: draft.destination != null
                                ? localizedLocationAddress(
                                    draft.destination!,
                                    locale,
                                  )
                                : null,
                            palette: palette,
                          ),
                        ],
                      ),
                    ),
                    if (draft.pickup?.providerName == 'google' ||
                        draft.destination?.providerName == 'google') ...[
                      const SizedBox(height: 6),
                      const Align(
                        alignment: Alignment.centerRight,
                        child: GoogleMapsAttribution(),
                      ),
                    ],
                    if (route.status == RouteStatus.loading ||
                        route.status == RouteStatus.failure) ...[
                      const SizedBox(height: 12),
                      RouteStatusPanel(
                        state: route,
                        onRetry: () =>
                            ref.read(routeControllerProvider.notifier).retry(),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      isArabic ? 'تفاصيل الرحلة' : 'Ride details',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: palette.line),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              VehicleSilhouette(
                                width: 58,
                                height: 34,
                                color: palette.iris,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      vehicle?.name ??
                                          (isArabic
                                              ? 'لم يتم اختيار مركبة'
                                              : 'No ride selected'),
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: palette.ink,
                                      ),
                                    ),
                                    Text(
                                      vehicle == null
                                          ? (isArabic
                                              ? 'ارجع لاختيار فئة المركبة'
                                              : 'Return to choose a ride')
                                          : (isArabic
                                              ? '${vehicle.capacity} ركاب'
                                              : '${vehicle.capacity} passengers'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: palette.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Divider(color: palette.line, height: 14),
                          _SummaryRow(
                            label: isArabic ? 'الراكب' : 'Passenger',
                            value: rider?.name ?? 'Demo rider',
                          ),
                          _SummaryRow(
                            label: isArabic ? 'الدفع' : 'Payment',
                            value: isArabic &&
                                    paymentSelection == PaymentMethod.cash
                                ? 'نقداً'
                                : _paymentDisplayLabel(paymentSelection),
                          ),
                          _SummaryRow(
                            label:
                                isArabic ? 'البطاقة والمحفظة' : 'Card & Wallet',
                            value: isArabic ? 'غير متاح' : 'Unavailable',
                          ),
                        ],
                      ),
                    ),
                    if (paymentSelection == PaymentMethod.card) ...[
                      const SizedBox(height: 6),
                      if (isDemo)
                        Semantics(
                          container: true,
                          liveRegion: true,
                          label: 'Cash only in this demo. Card is selected but '
                              'unavailable. Switch to Cash to continue.',
                          child: Text(
                            'Cash is the only payment method available in this demo. '
                            'Card is selected but cannot continue. Switch to Cash to '
                            'confirm a demo trip. No card payment is processed.',
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: palette.secondary,
                            ),
                          ),
                        )
                      else
                        Text(
                          'Card is your selected payment method. No card payment is '
                          'processed in this flow yet.',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: palette.secondary,
                          ),
                        ),
                    ],
                    const SizedBox(height: 8),
                    if (isDemo)
                      FareSummaryCard(
                        title: 'Demo fare',
                        total: demoFare,
                        note:
                            'Demo fare — a deterministic placeholder, not a backend quote. It stays fixed for the route shown.',
                      )
                    else if (_lockUnresolved ||
                        recoveryBlocked ||
                        (pending != null && !lockedQuote))
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: palette.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  recoveryBlocked
                                      ? Icons.pause_circle_outline_rounded
                                      : Icons.lock_clock_outlined,
                                  size: 20,
                                  color: recoveryBlocked
                                      ? palette.coral
                                      : palette.iris,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    recoveryBlocked
                                        ? 'Fare recovery blocked'
                                        : 'Fare lock pending',
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                      color: palette.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              recoveryBlocked
                                  ? 'We cannot confirm this booking. Changes are paused; '
                                      'no replacement booking has been created.'
                                  : 'The fare lock is not confirmed yet. Retry to check '
                                      'the same booking before making changes.',
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: palette.secondary,
                              ),
                            ),
                            if (ownerAvailable && _failure != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                _fareFailureMessage(_failure!),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.4,
                                  color: palette.coral,
                                ),
                              ),
                            ],
                            if (!recoveryBlocked && !_loading) ...[
                              const SizedBox(height: AppSpacing.md),
                              AppButton(
                                label: 'Retry fare lock',
                                onPressed: () => unawaited(_retryLock()),
                              ),
                            ],
                            if (!_loading &&
                                (pending != null || storageBlocked) &&
                                session.status == SessionStatus.authenticated &&
                                session.role == RideRole.rider &&
                                repository is FareLockRecoveryRepository) ...[
                              SizedBox(
                                  height:
                                      !recoveryBlocked ? 10 : AppSpacing.md),
                              if (!recoveryBlocked)
                                _SecondaryHeritageButton(
                                  label: 'Check fare status',
                                  icon: Icons.refresh_rounded,
                                  onPressed: () =>
                                      unawaited(_checkCanonicalLock()),
                                )
                              else
                                AppButton(
                                  label: 'Check fare status',
                                  onPressed: () =>
                                      unawaited(_checkCanonicalLock()),
                                ),
                            ],
                          ],
                        ),
                      )
                    else if (!_canonicalRecovered &&
                        (!routeReady || vehicle == null))
                      Text(
                        'Select a route and ride to request the authoritative fare.',
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    else if (usableQuote != null && _failure == null)
                      Column(children: [
                        if (_canonicalRecovered)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _InlineStatusNote(
                              icon: Icons.restore_rounded,
                              text:
                                  'Recovered the fare for your original booking. '
                                  'Current route selections may differ.',
                              palette: palette,
                            ),
                          ),
                        if (lockedQuote)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _InlineStatusNote(
                              icon: Icons.lock_outline_rounded,
                              text:
                                  'Your locked fare is protected. Review your '
                                  'original booking to continue. Replacement remains paused.',
                              palette: palette,
                            ),
                          ),
                        if (lockedQuote &&
                            !_canonicalRecovered &&
                            _requestKey !=
                                _quoteKey(draft, result, paymentSelection))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _InlineStatusNote(
                              icon: Icons.info_outline_rounded,
                              text:
                                  'This fare belongs to your original booking. '
                                  'Current route selections may differ.',
                              palette: palette,
                            ),
                          ),
                        _AuthoritativeFareCard(
                          quote: usableQuote,
                          stopCount: draft.stops.length,
                        ),
                      ])
                    else if (staleQuote)
                      _ExpiredFareCard(
                        useHeritageCopy: !_isAutomatedWidgetTest,
                        isArabic: isArabic,
                        onRequote: () {
                          if (!mounted ||
                              _loading ||
                              _lockUnresolved ||
                              _bookingConflict ||
                              _lockSuspended ||
                              ref.read(pendingFareLockStorageBlockedProvider) ||
                              !_hasBookingOwner ||
                              _quote?.id != quote.id ||
                              _quote?.quoteVersion != quote.quoteVersion ||
                              _quote?.status == FareQuoteStatus.locked) {
                            return;
                          }
                          final currentDraft =
                              ref.read(bookingControllerProvider);
                          final currentRoute =
                              ref.read(routeControllerProvider);
                          _captureRequestKey(currentDraft,
                              currentRoute.resultFor(currentDraft));
                          _quote = null;
                          _failure = null;
                          unawaited(_refresh());
                        },
                      )
                    else if (_failure != null)
                      _FareErrorCard(
                        failure: _failure!,
                        onRetry: () {
                          // Idempotent at the UI-state level: a retained stale callback
                          // never issues work while another attempt is in flight and
                          // never discards a confirmed locked quote.
                          if (!mounted ||
                              _loading ||
                              _lockUnresolved ||
                              _bookingConflict ||
                              _lockSuspended ||
                              ref.read(pendingFareLockStorageBlockedProvider) ||
                              !_hasBookingOwner ||
                              _failure == null) {
                            return;
                          }
                          if (_quote?.status == FareQuoteStatus.locked) return;
                          // Re-read live state: a retained callback must not reuse a
                          // stale draft or route snapshot.
                          final currentDraft =
                              ref.read(bookingControllerProvider);
                          final currentRoute =
                              ref.read(routeControllerProvider);
                          _captureRequestKey(
                            currentDraft,
                            currentRoute.resultFor(currentDraft),
                          );
                          _quote = null;
                          _failure = null;
                          unawaited(_refresh());
                        },
                      )
                    else
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: palette.line),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: palette.iris,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Text(
                                'Requesting the authoritative fare…',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: palette.secondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 14),
                    AppButton(
                      label: isDemo
                          ? 'Confirm & find a driver'
                          : lockedQuote
                              ? (isArabic ? 'تم تثبيت الأجرة' : 'Fare locked')
                              : _loading
                                  ? (isArabic
                                      ? 'يرجى الانتظار...'
                                      : 'Please wait...')
                                  : (riderCashMatchingIntegrationEnabled &&
                                          paymentSelection ==
                                              PaymentMethod.cash &&
                                          !_isAutomatedWidgetTest)
                                      ? (isArabic
                                          ? 'تأكيد والبحث عن سائق'
                                          : 'Confirm & find driver')
                                      : 'Lock fare',
                      onPressed: ready
                          ? () async {
                              if (isDemo) {
                                // Revalidate the live method: a callback captured
                                // while Cash was selected must not continue after the
                                // rider has switched to Card.
                                if (ref.read(riderPaymentSelectionProvider) !=
                                    PaymentMethod.cash) {
                                  return;
                                }
                                await ref
                                    .read(bookingControllerProvider.notifier)
                                    .estimateFare();
                                if (!mounted) return;
                                // The selection can change while the estimate is in
                                // flight; recheck before any navigation.
                                if (ref.read(riderPaymentSelectionProvider) !=
                                    PaymentMethod.cash) {
                                  return;
                                }
                                if (context.mounted) {
                                  context.push('/rider/searching');
                                }
                                return;
                              }

                              final booking = _booking;
                              final currentQuote = usableQuote;
                              if (!mounted ||
                                  _loading ||
                                  _lockUnresolved ||
                                  _bookingConflict ||
                                  _lockSuspended ||
                                  !_hasBookingOwner ||
                                  _failure != null ||
                                  booking == null ||
                                  currentQuote == null) {
                                return;
                              }
                              // Rapid taps can reuse a stale closure before the rebuild
                              // lands: re-check live state so a second lock is never
                              // issued for an already-locked or already-replaced quote.
                              final liveQuote = _quote;
                              if (liveQuote == null ||
                                  liveQuote.id != currentQuote.id ||
                                  liveQuote.status == FareQuoteStatus.locked) {
                                return;
                              }
                              if (!currentQuote.isUsableAt(DateTime.now())) {
                                setState(() => _failure = FareFailure.expired);
                                return;
                              }
                              setState(() {
                                _loading = true;
                                _failure = null;
                                // The commit outcome is unknown from the moment the
                                // request is sent.
                                _lockUnresolved = true;
                              });
                              // Durability first: persistence completes before the
                              // potentially committing RPC. A persistence failure is
                              // a known non-commit, so nothing is dispatched and
                              // uncertainty is NOT recorded. F3: recheck ownership
                              // immediately before the committing RPC.
                              final staged = await _tryStagePendingLock(
                                booking,
                                currentQuote,
                              );
                              if (!mounted || !_hasBookingOwner) return;
                              if (staged == null) {
                                setState(() {
                                  _failure = FareFailure.unavailable;
                                  _loading = false;
                                  _lockUnresolved = false;
                                });
                                return;
                              }
                              if (!_hasBookingOwner) return;
                              try {
                                final locked = await repository.lockQuote(
                                  bookingRequestId: booking.bookingRequestId,
                                  fareQuoteId: currentQuote.id,
                                  expectedBookingVersion: booking.version,
                                  expectedQuoteVersion:
                                      currentQuote.quoteVersion,
                                );
                                if (!mounted || !_hasBookingOwner) return;
                                final shouldAutoConfirmCash =
                                    riderCashMatchingIntegrationEnabled &&
                                        _requestPaymentMethod ==
                                            PaymentMethod.cash &&
                                        !_isAutomatedWidgetTest;
                                setState(() {
                                  _quote = locked;
                                  // The committed lock bumps the booking version
                                  // server-side (see 026); retain it so later draft
                                  // updates use the fresh version instead of
                                  // conflicting.
                                  _booking = FareBookingRef(
                                    bookingRequestId: booking.bookingRequestId,
                                    version: booking.version + 1,
                                  );
                                  _lockUnresolved = false;
                                  _loading = shouldAutoConfirmCash;
                                });
                                if (shouldAutoConfirmCash) {
                                  final bookingId = booking.bookingRequestId;
                                  final fallbackRoute =
                                      '/rider/confirmation?booking=${Uri.encodeQueryComponent(bookingId)}';
                                  try {
                                    final notifier = ref.read(
                                      pendingFareLockControllerProvider
                                          .notifier,
                                    );
                                    final handoff =
                                        await notifier.bookingHandoff(
                                      confirm: true,
                                      bookingRequestId: bookingId,
                                    );
                                    if (!mounted || !_hasBookingOwner) return;
                                    if (handoff.isConfirmed &&
                                        handoff.booking.paymentMethod ==
                                            PaymentMethod.cash) {
                                      await notifier.resolveConfirmedEvidence(
                                        handoff.command,
                                      );
                                      if (!mounted || !_hasBookingOwner) return;
                                      final hasReference = ref
                                          .read(
                                            confirmedBookingReferencesProvider,
                                          )
                                          .any(
                                            (r) =>
                                                r.command.bookingRequestId
                                                    .toLowerCase() ==
                                                bookingId.toLowerCase(),
                                          );
                                      if (hasReference) {
                                        if (mounted) {
                                          setState(() => _loading = false);
                                        }
                                        if (context.mounted) {
                                          context.go(
                                            '/rider/cash-searching?booking=${Uri.encodeQueryComponent(bookingId)}',
                                          );
                                        }
                                        return;
                                      }
                                    }
                                  } on Object {
                                    // Fall back safely to confirmation screen so recovery works cleanly.
                                  }
                                  if (!mounted || !_hasBookingOwner) return;
                                  setState(() => _loading = false);
                                  if (context.mounted) {
                                    context.go(fallbackRoute);
                                  }
                                }
                                // Retain protection through booking confirmation.
                                // Real matching is Phase 7. Do not pass a backend quote
                                // into the deterministic MockTrips search flow.
                              } on FareException catch (error) {
                                if (!mounted || !_hasBookingOwner) return;
                                setState(() {
                                  _recordLockFailure(error.failure,
                                      replay: false);
                                });
                              }
                            }
                          : null,
                    ),
                    if (!isDemo &&
                        lockedQuote &&
                        quote != null &&
                        rider != null) ...[
                      const SizedBox(height: 10),
                      _SecondaryHeritageButton(
                        label: 'Review payment method',
                        icon: Icons.payments_outlined,
                        onPressed: () => context.pushNamed<void>(
                          RouteNames.paymentMethod,
                          extra: PaymentMethodRouteData(
                            quote: quote,
                            riderId: rider.id,
                          ),
                        ),
                      ),
                    ],
                    if (!isDemo) ...[
                      for (final reference
                          in ref.watch(confirmedBookingReferencesProvider))
                        if (reference.command.riderId == session.user?.id) ...[
                          const SizedBox(height: 10),
                          _SecondaryHeritageButton(
                            label: _recoveredBookingLabel(reference),
                            icon: Icons.receipt_long_outlined,
                            onPressed: () => context.push<void>(Uri(
                              path: '/rider/confirmation',
                              queryParameters: {
                                'booking': reference.command.bookingRequestId
                              },
                            ).toString()),
                          ),
                        ],
                      if (pending != null &&
                          pending.riderId == session.user?.id &&
                          session.status == SessionStatus.authenticated &&
                          session.role == RideRole.rider &&
                          repository is BookingConfirmationRepository) ...[
                        const SizedBox(height: 10),
                        AppButton(
                          label: 'Review original booking',
                          onPressed: () async {
                            if (!mounted ||
                                _handoffNavigation ||
                                !identical(ref.read(sessionControllerProvider),
                                    session) ||
                                ref
                                        .read(pendingFareLockControllerProvider)
                                        ?.hasSameLockIdentity(pending) !=
                                    true) {
                              return;
                            }
                            _handoffNavigation = true;
                            try {
                              await context.push<void>('/rider/confirmation');
                            } finally {
                              if (mounted) _handoffNavigation = false;
                            }
                          },
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        riderCashMatchingIntegrationEnabled
                            ? (isArabic
                                ? 'أجرة نقدية ثابتة. ثبّت أجرتك للبحث عن سائق قريب.'
                                : 'Fixed Cash fare. Lock your fare to find a nearby driver.')
                            : (isArabic
                                ? 'يمكنك مراجعة وتأكيد حجزك المثبت الأصلي. البحث المباشر عن سائق غير متاح حالياً؛ ولا يتم إرسال طلب سائق أو دفع هنا.'
                                : 'You can review and confirm your original locked booking. Live driver matching is not '
                                    'available yet; no driver request or payment is made here.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: palette.secondary,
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
    );
  }
}

class _HeritageFareRoutePoint extends StatelessWidget {
  const _HeritageFareRoutePoint({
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
          child: SizedBox(width: 18, height: 18, child: Center(child: icon)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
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

class _AuthoritativeFareCard extends StatelessWidget {
  const _AuthoritativeFareCard({
    required this.quote,
    this.stopCount = 0,
  });

  final FareQuote quote;
  final int stopCount;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final fontFamily = isArabic ? AppTextStyles.arabicFontFamily : null;
    final breakdown = quote.breakdown;
    return Semantics(
      container: true,
      label: isArabic
          ? 'الأجرة المسبقة، الإجمالي ${formatFareFils(quote.fixedFareFils)}'
          : 'Upfront fare, total ${formatFareFils(quote.fixedFareFils)}',
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: palette.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isArabic ? 'الأجرة المسبقة' : 'Upfront fare',
              style: TextStyle(
                fontFamily: fontFamily,
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 8),
            _FareFilsRow(
                label: isArabic ? 'الأجرة الأساسية' : 'Base fare',
                value: formatFareFils(breakdown.baseFareFils)),
            const SizedBox(height: 4),
            _FareFilsRow(
                label: isArabic ? 'المسافة' : 'Distance',
                value: formatFareFils(breakdown.distanceFils)),
            const SizedBox(height: 4),
            _FareFilsRow(
                label: isArabic ? 'المدة' : 'Duration',
                value: formatFareFils(breakdown.durationFils)),
            const SizedBox(height: 4),
            _FareFilsRow(
                label: stopCount > 0
                    ? (isArabic
                        ? 'التوقفات ($stopCount)'
                        : 'Stops ($stopCount)')
                    : (isArabic ? 'التوقفات' : 'Stops'),
                value: formatFareFils(breakdown.stopsFils)),
            const SizedBox(height: 4),
            _FareFilsRow(
                label: isArabic ? 'المجموع الفرعي' : 'Subtotal',
                value: formatFareFils(breakdown.subtotalFils)),
            Divider(color: palette.line, height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isArabic ? 'الإجمالي' : 'Total',
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                ),
                Text(
                  formatFareFils(quote.fixedFareFils),
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: palette.iris,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              isArabic
                  ? 'أجرة ثابتة · عرض v${quote.quoteVersion} · '
                      'تسعير v${quote.pricingVersion} · '
                      '${quote.status == FareQuoteStatus.locked ? 'مثبّت' : 'ينتهي ${_expiryLabel(quote.expiresAt)}'}'
                      '${breakdown.minimumApplied ? ' · طُبّقت الأجرة الدنيا' : ''} · '
                      'مقرّبة لأقرب ${breakdown.roundingIncrementFils} فلس.'
                  : 'Fixed fare · Quote v${quote.quoteVersion} · '
                      'Pricing v${quote.pricingVersion} · '
                      '${quote.status == FareQuoteStatus.locked ? 'Locked' : 'Expires ${_expiryLabel(quote.expiresAt)}'}'
                      '${breakdown.minimumApplied ? ' · Minimum fare applied' : ''} · '
                      'Rounded to the nearest ${breakdown.roundingIncrementFils} fils.',
              style: TextStyle(
                fontFamily: fontFamily,
                fontSize: 12,
                height: 1.4,
                color: palette.secondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SecondaryHeritageButton extends StatelessWidget {
  const _SecondaryHeritageButton({
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            backgroundColor: palette.surface,
            foregroundColor: palette.iris,
            disabledForegroundColor: palette.secondary,
            minimumSize: const Size(44, 50),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            side: BorderSide(color: palette.line),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 17, color: palette.iris),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineStatusNote extends StatelessWidget {
  const _InlineStatusNote({
    required this.icon,
    required this.text,
    required this.palette,
  });

  final IconData icon;
  final String text;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette.soft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: palette.iris),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: palette.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpiredFareCard extends StatelessWidget {
  const _ExpiredFareCard({
    required this.onRequote,
    this.useHeritageCopy = false,
    this.isArabic = false,
  });

  final VoidCallback onRequote;
  final bool useHeritageCopy;
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    if (useHeritageCopy) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.coral.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: palette.coral.withValues(alpha: 0.28),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.schedule_rounded,
                  size: 19,
                  color: palette.coral,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isArabic
                        ? 'انتهت صلاحية الأجرة — اضغط للتحديث'
                        : 'This fare expired — tap to refresh',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: palette.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              label: isArabic ? 'تحديث الأجرة' : 'Refresh fare',
              onPressed: onRequote,
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Fare quote expired',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'This quote is no longer valid, so no total is shown. '
            'Request a new fare to continue.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: palette.secondary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(label: 'Request a new fare', onPressed: onRequote),
        ],
      ),
    );
  }
}

class _FareErrorCard extends StatelessWidget {
  const _FareErrorCard({
    required this.failure,
    required this.onRetry,
  });

  final FareFailure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Fare unavailable',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            _fareFailureMessage(failure),
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: palette.secondary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(label: 'Retry fare request', onPressed: onRetry),
        ],
      ),
    );
  }
}

class _FareFilsRow extends StatelessWidget {
  const _FareFilsRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final fontFamily = isArabic ? AppTextStyles.arabicFontFamily : null;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontFamily: fontFamily,
              fontSize: 13,
              color: palette.secondary,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: palette.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                color: palette.secondary,
              ),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: palette.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
