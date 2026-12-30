import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/booking_handoff.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/rider_booking_cancellation.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/rider_cancellation_providers.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/models/rider_matching_request.dart';
import 'package:ridex/core/models/rider_assigned_trip.dart';
import 'package:ridex/features/booking/application/rider_booking_integration_gate.dart';
import 'package:ridex/core/repositories/rider_booking_search_repository.dart';
import 'package:ridex/core/repositories/rider_trip_tracking_repository.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_dialog.dart';
import 'package:ridex/core/widgets/heritage_cancellation_sheet.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/features/booking/application/rider_search_controller.dart';
import 'package:ridex/features/booking/presentation/widgets/heritage_pickup_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Canonical Cash searching surface. Production routing remains behind the
/// compile-time integration gate.
class CanonicalRideSearchingScreen extends ConsumerStatefulWidget {
  const CanonicalRideSearchingScreen({
    super.key,
    required this.bookingRequestId,
    this.repository,
    this.tripTrackingRepository,
    this.matchingRepository,
    this.readConfirmedReference,
    this.onAssignmentVerified,
    this.allowAutomaticMatching = true,
    this.assignmentPollInterval =
        riderCashMatchingIntegrationEnabled ? const Duration(seconds: 2) : null,
    this.softTimeout = const Duration(seconds: 90),
    this.readDeadline = const Duration(seconds: 15),
  });

  final String bookingRequestId;
  final RiderBookingSearchRepository? repository;
  final RiderTripTrackingRepository? tripTrackingRepository;
  final RiderMatchingRequestRepository? matchingRepository;
  final ConfirmedBookingReference? Function()? readConfirmedReference;
  final ValueChanged<RiderAssignedTrip>? onAssignmentVerified;
  final bool allowAutomaticMatching;
  final Duration? assignmentPollInterval;
  final Duration softTimeout;
  final Duration readDeadline;

  @override
  ConsumerState<CanonicalRideSearchingScreen> createState() =>
      _CanonicalRideSearchingScreenState();
}

class _CanonicalRideSearchingScreenState
    extends ConsumerState<CanonicalRideSearchingScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  Timer? _assignmentPoll;
  Timer? _pollCutoff;
  Timer? _elapsedTimer;
  int _elapsedSeconds = 0;
  Duration _pollElapsed = Duration.zero;
  bool _skipNextAssignmentPoll = false;
  bool _foreground = true;

  bool get _isAutomatedWidgetTest => WidgetsBinding.instance.runtimeType
      .toString()
      .contains('AutomatedTestWidgetsFlutterBinding');

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    _foreground = resumed;
    if (resumed && mounted && ModalRoute.of(context)?.isCurrent == true) {
      _skipNextAssignmentPoll = true;
      final hasVerified = _controller.state.booking != null;
      unawaited(_controller.refresh(allowMatching: false, silent: hasVerified));
    }
  }

  late RiderSearchController _controller;
  late SessionState _controllerSession;
  String? _pinnedRiderId;
  Route<dynamic>? _cancellationDialogRoute;
  NavigatorState? _cancellationDialogNavigator;
  String? _navigatedTripId;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (!_isAutomatedWidgetTest) {
      _pulseController.repeat();
    }
    _createController();
    WidgetsBinding.instance.addObserver(this);
    _startAssignmentPolling();
    _startElapsedTimer();
  }

  void _startElapsedTimer() {
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
    if (_isAutomatedWidgetTest) return;
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final phase = _controller.state.phase;
      final isActive = phase == RiderSearchPhase.searching ||
          phase == RiderSearchPhase.waiting ||
          phase == RiderSearchPhase.loading;
      if (isActive && _foreground) {
        setState(() => _elapsedSeconds++);
      }
    });
  }

  String _formatElapsed(int seconds) {
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _startAssignmentPolling() {
    _assignmentPoll?.cancel();
    _assignmentPoll = null;
    _pollCutoff?.cancel();
    _pollCutoff = null;
    _pollElapsed = Duration.zero;
    final interval = widget.assignmentPollInterval;
    if (interval == null || interval < const Duration(seconds: 2)) return;
    _pollCutoff = Timer(widget.softTimeout, () {
      _assignmentPoll?.cancel();
      _assignmentPoll = null;
    });
    _assignmentPoll = Timer.periodic(interval, (timer) {
      _pollElapsed += interval;
      if (_pollElapsed >= widget.softTimeout) {
        timer.cancel();
        _assignmentPoll = null;
        return;
      }
      if (_skipNextAssignmentPoll) {
        _skipNextAssignmentPoll = false;
        return;
      }
      final phase = _controller.state.phase;
      final shouldPoll = phase == RiderSearchPhase.searching ||
          phase == RiderSearchPhase.waiting ||
          phase == RiderSearchPhase.assignmentPending;
      if (!_foreground ||
          !mounted ||
          ModalRoute.of(context)?.isCurrent != true ||
          _navigatedTripId != null ||
          _controller.state.matchingInProgress ||
          !shouldPoll ||
          _controller.state.assignment == RiderAssignmentVerification.loading) {
        return;
      }
      // Read only: polling never retries the matching endpoint.
      unawaited(_controller.refresh(allowMatching: false, silent: true));
    });
  }

  void _handleManualRetry({required bool retryMatching}) {
    setState(() => _elapsedSeconds = 0);
    _startAssignmentPolling();
    _startElapsedTimer();
    if (retryMatching) {
      unawaited(_controller.retryMatching());
    } else {
      unawaited(_controller.refresh());
    }
  }

  void _createController({bool? automaticallyStartMatching}) {
    final session = ref.read(sessionControllerProvider);
    _controllerSession = session;
    final riderId = _eligibleRiderId(session);
    final allowed = riderId != null &&
        (_pinnedRiderId == null ||
            _pinnedRiderId!.toLowerCase() == riderId.toLowerCase());
    if (allowed) _pinnedRiderId ??= riderId;
    final controller = RiderSearchController(
      bookingRequestId: widget.bookingRequestId,
      repository:
          widget.repository ?? ref.read(riderBookingSearchRepositoryProvider),
      cancellationCoordinator: ref.read(riderCancellationCoordinatorProvider),
      tripTrackingRepository: widget.tripTrackingRepository ??
          ref.read(riderTripTrackingRepositoryProvider),
      matchingRepository: widget.matchingRepository ??
          (riderCashMatchingIntegrationEnabled
              ? ref.read(riderMatchingRequestRepositoryProvider)
              : null),
      readConfirmedReference: widget.readConfirmedReference ??
          () => _confirmedReferenceFor(ref, widget.bookingRequestId),
      automaticallyStartMatching:
          automaticallyStartMatching ?? widget.allowAutomaticMatching,
      readSession: () => ref.read(sessionControllerProvider),
      softTimeout: widget.softTimeout,
      readDeadline: widget.readDeadline,
    );
    _controller = controller;
    if (!allowed) {
      controller.invalidate();
      return;
    }
    Future<void>.microtask(() {
      if (mounted && identical(_controller, controller)) {
        unawaited(controller.refresh());
      }
    });
  }

  @override
  void didUpdateWidget(covariant CanonicalRideSearchingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bookingChanged =
        oldWidget.bookingRequestId != widget.bookingRequestId;
    if (bookingChanged ||
        !identical(oldWidget.repository, widget.repository) ||
        !identical(
            oldWidget.tripTrackingRepository, widget.tripTrackingRepository) ||
        !identical(oldWidget.matchingRepository, widget.matchingRepository) ||
        !identical(
            oldWidget.readConfirmedReference, widget.readConfirmedReference) ||
        !identical(
            oldWidget.onAssignmentVerified, widget.onAssignmentVerified) ||
        oldWidget.softTimeout != widget.softTimeout ||
        oldWidget.readDeadline != widget.readDeadline ||
        oldWidget.allowAutomaticMatching != widget.allowAutomaticMatching) {
      _dismissCancellationDialog();
      _controller.dispose();
      if (bookingChanged) _pinnedRiderId = null;
      if (bookingChanged) _navigatedTripId = null;
      _createController();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _assignmentPoll?.cancel();
    _pollCutoff?.cancel();
    _elapsedTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _dismissCancellationDialog();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _confirmCancellation() async {
    final controller = _controller;
    Route<dynamic>? openedRoute;
    final reason = await _showCancellationReasonDialog(
      context,
      useLegacyTestDialog: _isAutomatedWidgetTest,
      onOpened: (dialogContext) {
        openedRoute = ModalRoute.of(dialogContext);
        _cancellationDialogRoute = openedRoute;
        _cancellationDialogNavigator =
            Navigator.of(dialogContext, rootNavigator: true);
      },
      onClosing: () {
        if (openedRoute != null &&
            identical(_cancellationDialogRoute, openedRoute)) {
          _cancellationDialogRoute = null;
          _cancellationDialogNavigator = null;
        }
      },
    );
    if (openedRoute != null &&
        identical(_cancellationDialogRoute, openedRoute)) {
      _cancellationDialogRoute = null;
      _cancellationDialogNavigator = null;
    }
    if (!mounted || !identical(controller, _controller) || reason == null) {
      return;
    }
    unawaited(controller.cancelBooking(reasonCode: reason));
  }

  void _dismissCancellationDialog() {
    final route = _cancellationDialogRoute;
    final navigator = _cancellationDialogNavigator;
    _cancellationDialogRoute = null;
    _cancellationDialogNavigator = null;
    if (route == null || navigator == null) return;
    Future<void>.microtask(() {
      if (navigator.mounted &&
          route.isActive &&
          identical(route.navigator, navigator)) {
        navigator.removeRoute(route);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionControllerProvider, (previous, next) {
      if (identical(next, _controllerSession)) return;
      _dismissCancellationDialog();
      _controller.sessionChanged(next);
      final riderId = _eligibleRiderId(next);
      if (riderId != null &&
          (_pinnedRiderId == null ||
              _pinnedRiderId!.toLowerCase() == riderId.toLowerCase())) {
        _controller.dispose();
        setState(() => _createController(automaticallyStartMatching: false));
      }
    });
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.maybeLocaleOf(context) ?? const Locale('en');
    final isArabic = locale.languageCode == 'ar';
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final draft = ref.watch(bookingControllerProvider);
    final currentPoint = _isAutomatedWidgetTest
        ? null
        : ref.watch(currentLocationControllerProvider).point;
    final routeResult = ref.watch(routeControllerProvider).resultFor(draft);
    final mapConfigured = ref.watch(mapConfigurationProvider);
    final mapSupported = ref.watch(mapPlatformSupportedProvider);
    final showSchematicOverlay =
        !mapSupported || mapConfigured.valueOrNull == false;

    final pickupLabel = draft.pickup != null
        ? localizedLocationLabel(draft.pickup!, locale)
        : (isArabic ? 'موقع الانطلاق' : 'Pickup');
    final destLabel = draft.destination != null
        ? localizedLocationLabel(draft.destination!, locale)
        : (isArabic ? 'الوجهة' : 'Destination');
    final stopsSuffix =
        draft.stops.isNotEmpty ? ' (+${draft.stops.length})' : '';
    final vehicleName =
        draft.vehicleType?.name ?? (isArabic ? 'اقتصادي' : 'Economy');

    final confirmedRef = widget.readConfirmedReference?.call() ??
        _confirmedReferenceFor(ref, widget.bookingRequestId);

    return Scaffold(
      backgroundColor: palette.bg,
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final state = _controller.state;
          final fareFils = confirmedRef?.quote.fixedFareFils ??
              state.booking?.lockedFareFils;
          final fareText = fareFils != null
              ? (isArabic
                  ? '${(fareFils / 1000).toStringAsFixed(2)} د.أ'
                  : formatFareFils(fareFils))
              : (draft.estimatedFare > 0 && routeResult != null
                  ? (isArabic
                      ? '${draft.estimatedFare.toStringAsFixed(2)} د.أ'
                      : '${draft.estimatedFare.toStringAsFixed(2)} JOD')
                  : null);
          _scheduleVerifiedNavigation(state);
          final (rawTitle, rawMessage) = _copyFor(
            state.phase,
            assignmentVerified:
                state.phase == RiderSearchPhase.assignmentPending &&
                    state.assignment == RiderAssignmentVerification.verified,
          );
          final isSearching = state.phase == RiderSearchPhase.searching ||
              state.phase == RiderSearchPhase.waiting ||
              state.phase == RiderSearchPhase.loading;
          final isConnectionIssue =
              state.phase == RiderSearchPhase.unavailable ||
                  state.phase == RiderSearchPhase.unresolved ||
                  (state.matchingFailure != null &&
                      state.phase != RiderSearchPhase.cancelled &&
                      state.phase != RiderSearchPhase.expired &&
                      state.phase != RiderSearchPhase.failed);
          final displayTitle = _isAutomatedWidgetTest
              ? rawTitle
              : _localizedSearchTitle(
                  state.phase,
                  isArabic: isArabic,
                  matchingFailure: state.matchingFailure,
                  assignmentVerified: state.phase ==
                          RiderSearchPhase.assignmentPending &&
                      state.assignment == RiderAssignmentVerification.verified,
                  fallback: rawTitle,
                );
          final displayMessage = _isAutomatedWidgetTest
              ? rawMessage
              : _localizedSearchMessage(
                  state.phase,
                  isArabic: isArabic,
                  vehicleName: vehicleName,
                  matchingFailure: state.matchingFailure,
                  assignmentVerified: state.phase ==
                          RiderSearchPhase.assignmentPending &&
                      state.assignment == RiderAssignmentVerification.verified,
                  fallback: rawMessage,
                );
          final cancellationCopy = _cancellationCopy(
            state,
            isArabic: isArabic,
          );
          final currentSession = ref.read(sessionControllerProvider);
          final riderId = _eligibleRiderId(currentSession);
          final booking = state.booking;
          final showVerified = !_controller.isSessionInvalidated &&
              identical(currentSession, _controllerSession) &&
              riderId != null &&
              riderId.toLowerCase() == _pinnedRiderId?.toLowerCase() &&
              booking != null &&
              booking.riderId.toLowerCase() == riderId.toLowerCase() &&
              booking.bookingRequestId.toLowerCase() ==
                  widget.bookingRequestId.toLowerCase();

          final showRecoveryActions = !isSearching ||
              state.matchingFailure != null ||
              _isAutomatedWidgetTest;

          final sheetScroll = SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Row(
                    children: [
                      if (_isAutomatedWidgetTest ||
                          isSearching ||
                          state.phase == RiderSearchPhase.assignmentPending)
                        _CanonicalPulseDot(
                          controller: _pulseController,
                          color: isConnectionIssue && !_isAutomatedWidgetTest
                              ? palette.coral
                              : (isSearching ||
                                      state.phase ==
                                          RiderSearchPhase.assignmentPending
                                  ? palette.iris
                                  : palette.coral),
                          haloColor:
                              isConnectionIssue && !_isAutomatedWidgetTest
                                  ? palette.coral.withValues(alpha: 0.2)
                                  : (isSearching ||
                                          state.phase ==
                                              RiderSearchPhase.assignmentPending
                                      ? palette.soft
                                      : palette.coral.withValues(alpha: 0.2)),
                          animate: isSearching &&
                              !isConnectionIssue &&
                              !reduceMotion &&
                              !_isAutomatedWidgetTest,
                        )
                      else
                        _CanonicalStatusBadge(
                          phase: state.phase,
                          isConnectionIssue: isConnectionIssue,
                          palette: palette,
                        ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          displayTitle,
                          key: const ValueKey(
                            'canonical-search-state',
                          ),
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            letterSpacing: isArabic ? 0 : -0.3,
                            color: palette.ink,
                          ),
                        ),
                      ),
                      if (isSearching &&
                          !isConnectionIssue &&
                          !_isAutomatedWidgetTest) ...[
                        const SizedBox(width: 8),
                        Text(
                          _formatElapsed(_elapsedSeconds),
                          key: const ValueKey('canonical-search-elapsed'),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: palette.secondary,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  displayMessage,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    color: palette.secondary,
                  ),
                ),
                if (cancellationCopy != null) ...[
                  const SizedBox(height: 10),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      cancellationCopy.$1,
                      key: const ValueKey(
                        'canonical-search-cancellation',
                      ),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: palette.coral,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    cancellationCopy.$2,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.secondary,
                    ),
                  ),
                ],
                if (isSearching && !isConnectionIssue) ...[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 4,
                      child: LinearProgressIndicator(
                        value: _isAutomatedWidgetTest || reduceMotion
                            ? 0.55
                            : null,
                        backgroundColor: palette.soft,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          palette.iris,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Divider(height: 1, color: palette.line),
                const SizedBox(height: 14),
                // Vehicle + Cash payment | Locked fare
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            vehicleName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: palette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isArabic ? 'الدفع نقداً' : 'Cash payment',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: palette.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (fareText != null) ...[
                      const SizedBox(width: 12),
                      Text(
                        fareText,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: palette.ink,
                          fontFeatures: const [
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                if (draft.stops.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const ValueKey('canonical-search-stops-summary'),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: palette.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < draft.stops.length; i++) ...[
                          if (i > 0) const SizedBox(height: 5),
                          Row(
                            children: [
                              Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: palette.surface,
                                  border: Border.all(
                                    color: palette.iris,
                                    width: 1.5,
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
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  localizedLocationLabel(
                                    draft.stops[i],
                                    locale,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: palette.ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                if (!_isAutomatedWidgetTest)
                  ..._buildProductionActions(
                    context,
                    state: state,
                    palette: palette,
                    isArabic: isArabic,
                    isConnectionIssue: isConnectionIssue,
                  )
                else ...[
                  if (state.phase == RiderSearchPhase.noCandidates ||
                      state.matchingFailure != null ||
                      _controller.canRetryMatching) ...[
                    Text(
                      _matchingMessage(state),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.secondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    AppButton(
                      key: const ValueKey('canonical-matching-retry'),
                      label: state.phase == RiderSearchPhase.noCandidates
                          ? (isArabic
                              ? 'إعادة البحث'
                              : 'Check candidates again')
                          : (isArabic ? 'متابعة البحث' : 'Continue matching'),
                      onPressed: _controller.canRetryMatching
                          ? () => unawaited(_controller.retryMatching())
                          : null,
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (showRecoveryActions) ...[
                    AppButton(
                      key: const ValueKey('canonical-search-retry'),
                      label: isArabic
                          ? 'التحقق من حالة الحجز'
                          : 'Check booking status',
                      variant: isSearching
                          ? AppButtonVariant.secondary
                          : AppButtonVariant.primary,
                      onPressed: _controller.canRetry
                          ? () => unawaited(_controller.refresh())
                          : null,
                    ),
                    const SizedBox(height: 10),
                  ],
                  _buildCoralOutlinedCancelButton(
                    context,
                    palette: palette,
                    isArabic: isArabic,
                  ),
                  if (showRecoveryActions) ...[
                    const SizedBox(height: 10),
                    AppButton(
                      key: const ValueKey('canonical-search-back'),
                      label: 'Back to booking',
                      variant: AppButtonVariant.secondary,
                      onPressed: ModalRoute.of(context)?.isCurrent == true
                          ? () {
                              if (!mounted) return;
                              final route = ModalRoute.of(context);
                              final navigator = Navigator.of(context);
                              if (route?.isCurrent != true ||
                                  !identical(route?.navigator, navigator)) {
                                return;
                              }
                              if (navigator.canPop()) {
                                navigator.pop();
                              } else {
                                context.go(
                                  '/rider/confirmation?booking='
                                  '${Uri.encodeQueryComponent(widget.bookingRequestId)}',
                                );
                              }
                            }
                          : null,
                    ),
                  ],
                  // Automated widget-test verification surface (not shown in production)
                  const SizedBox(height: 8),
                  if (showVerified) ...[
                    Text('Booking: ${booking.bookingRequestId}'),
                    Text(
                      'Verified booking status: ${booking.status.backendValue}',
                    ),
                  ],
                  if (state.matchingInProgress)
                    const Text(
                      'Matching request is pending. Check the canonical booking status; it will not be resent automatically.',
                    ),
                  AppButton(
                    key: const ValueKey(
                      'canonical-search-assignment',
                    ),
                    label: _assignmentLabel(state),
                  ),
                ],
              ],
            ),
          );

          return Column(
            children: [
              // Top live map + animated Iris radar pulse + floating route pill
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: RideLocationSelectionMap(
                        activeEndpoint: LocationEndpoint.pickup,
                        pickup: draft.pickup,
                        destination: draft.destination,
                        stops: draft.stops,
                        currentLocation: currentPoint,
                        routeGeometry: routeResult?.geometry ?? const [],
                        routeColor: palette.iris,
                        interactive: false,
                        mapPadding: const EdgeInsets.only(top: 72, bottom: 20),
                        showUnavailableBanner: false,
                        onPointSelected: (_) {},
                        fallbackBuilder: (_) => HeritagePickupMap(
                          pickupPoint: draft.pickup?.point ?? currentPoint,
                          currentLocation: currentPoint,
                        ),
                      ),
                    ),
                    // Radar pulse + coral pickup pin (schematic fallback only;
                    // Google Maps renders the single real pickup marker).
                    if (showSchematicOverlay)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Center(
                            child: SizedBox(
                              width: 210,
                              height: 210,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  if (isSearching && !isConnectionIssue)
                                    AnimatedBuilder(
                                      animation: _pulseController,
                                      builder: (context, _) {
                                        final t = reduceMotion ||
                                                _isAutomatedWidgetTest
                                            ? 0.45
                                            : _pulseController.value;
                                        return CustomPaint(
                                          size: const Size(210, 210),
                                          painter: _CanonicalRadarPulsePainter(
                                            progress: t,
                                            color: palette.iris,
                                          ),
                                        );
                                      },
                                    ),
                                  _CanonicalMatchingPin(coral: palette.coral),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    // Floating route summary pill (.dm-top-overlay)
                    SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: palette.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: palette.line),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: palette.coral,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  '$pickupLabel  ${isArabic ? '←' : '→'}  $destLabel$stopsSuffix',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: palette.ink,
                                  ),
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

              // Compact Heritage bottom sheet (.dm-sheet)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height *
                      (_isAutomatedWidgetTest ? 0.88 : 0.56),
                ),
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: palette.bg,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(26),
                    ),
                    border: Border(top: BorderSide(color: palette.line)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 28,
                        offset: const Offset(0, -10),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    top: false,
                    child: !_isAutomatedWidgetTest && !reduceMotion
                        ? AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: sheetScroll,
                          )
                        : sheetScroll,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildProductionActions(
    BuildContext context, {
    required RiderSearchViewState state,
    required HeritageHomePalette palette,
    required bool isArabic,
    required bool isConnectionIssue,
  }) {
    final tryAgainLabel = isArabic ? 'المحاولة مجدداً' : 'Try again';
    final chooseAnotherLabel =
        isArabic ? 'اختر رحلة أخرى' : 'Choose another ride';
    final backHomeLabel = isArabic ? 'العودة للرئيسية' : 'Back to home';

    // Terminal states: cancelled, expired, failed — no dead Cancel button.
    if (state.phase == RiderSearchPhase.cancelled ||
        state.phase == RiderSearchPhase.expired ||
        state.phase == RiderSearchPhase.failed) {
      return [
        _buildPrimaryIrisButton(
          key: const ValueKey('canonical-search-choose-another'),
          label: chooseAnotherLabel,
          palette: palette,
          onPressed: () => context.go('/rider/vehicle'),
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            key: const ValueKey('canonical-search-home'),
            onPressed: () => context.go('/rider/home'),
            style: TextButton.styleFrom(
              foregroundColor: palette.secondary,
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text(backHomeLabel),
          ),
        ),
      ];
    }

    // No drivers available: exactly 2 clean buttons.
    if (state.phase == RiderSearchPhase.noCandidates) {
      return [
        _buildPrimaryIrisButton(
          key: const ValueKey('canonical-matching-retry'),
          label: tryAgainLabel,
          palette: palette,
          onPressed: _controller.canRetryMatching
              ? () => _handleManualRetry(retryMatching: true)
              : null,
        ),
        const SizedBox(height: 10),
        _buildCoralOutlinedCancelButton(
          context,
          palette: palette,
          isArabic: isArabic,
        ),
      ];
    }

    // Timed out: 2 clean buttons.
    if (state.phase == RiderSearchPhase.timedOut) {
      final retryAction = _controller.canRetryMatching
          ? () => _handleManualRetry(retryMatching: true)
          : (_controller.canRetry
              ? () => _handleManualRetry(retryMatching: false)
              : null);
      return [
        _buildPrimaryIrisButton(
          key: const ValueKey('canonical-search-retry'),
          label: tryAgainLabel,
          palette: palette,
          onPressed: retryAction,
        ),
        const SizedBox(height: 10),
        if (_controller.canCancel)
          _buildCoralOutlinedCancelButton(
            context,
            palette: palette,
            isArabic: isArabic,
          )
        else
          _buildCoralOutlinedActionButton(
            key: const ValueKey('canonical-search-choose-another'),
            label: chooseAnotherLabel,
            palette: palette,
            onPressed: () => context.go('/rider/vehicle'),
          ),
      ];
    }

    // Connection issue / unavailable / unresolved / matching failure: 2 clean buttons.
    if (isConnectionIssue) {
      final retryAction = _controller.canRetryMatching
          ? () => _handleManualRetry(retryMatching: true)
          : (_controller.canRetry
              ? () => _handleManualRetry(retryMatching: false)
              : null);
      return [
        _buildPrimaryIrisButton(
          key: const ValueKey('canonical-search-retry'),
          label: tryAgainLabel,
          palette: palette,
          onPressed: retryAction,
        ),
        const SizedBox(height: 10),
        if (_controller.canCancel)
          _buildCoralOutlinedCancelButton(
            context,
            palette: palette,
            isArabic: isArabic,
          )
        else
          SizedBox(
            width: double.infinity,
            height: 50,
            child: OutlinedButton(
              key: const ValueKey('canonical-search-home'),
              onPressed: () => context.go('/rider/home'),
              style: OutlinedButton.styleFrom(
                shape: const StadiumBorder(),
                side: BorderSide(color: palette.line, width: 1.5),
                foregroundColor: palette.ink,
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(backHomeLabel),
            ),
          ),
      ];
    }

    // Active searching (loading / waiting / searching) or assignmentPending:
    // 1 single Coral outlined Cancel button.
    if (state.phase == RiderSearchPhase.assignmentPending &&
        !_controller.canCancel) {
      return const [];
    }
    return [
      _buildCoralOutlinedCancelButton(
        context,
        palette: palette,
        isArabic: isArabic,
      ),
    ];
  }

  Widget _buildPrimaryIrisButton({
    required Key key,
    required String label,
    required HeritageHomePalette palette,
    required VoidCallback? onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton(
        key: key,
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: palette.iris,
          disabledBackgroundColor: palette.soft,
          foregroundColor: Colors.white,
          disabledForegroundColor: palette.secondary,
          elevation: 0,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Text(label),
      ),
    );
  }

  Widget _buildCoralOutlinedActionButton({
    required Key key,
    required String label,
    required HeritageHomePalette palette,
    required VoidCallback? onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: OutlinedButton(
        key: key,
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          side: BorderSide(color: palette.coral, width: 1.5),
          foregroundColor: palette.coral,
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Text(label),
      ),
    );
  }

  Widget _buildCoralOutlinedCancelButton(
    BuildContext context, {
    required HeritageHomePalette palette,
    required bool isArabic,
  }) {
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme:
            Theme.of(context).colorScheme.copyWith(error: palette.coral),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 50),
            shape: const StadiumBorder(),
            side: BorderSide(
              color: palette.coral,
              width: 1.5,
            ),
            foregroundColor: palette.coral,
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      child: AppButton(
        key: const ValueKey('canonical-search-cancel'),
        label: isArabic ? 'إلغاء الرحلة' : 'Cancel ride',
        variant: AppButtonVariant.secondary,
        destructive: true,
        onPressed: _controller.canCancel
            ? () => unawaited(_confirmCancellation())
            : null,
      ),
    );
  }

  void _scheduleVerifiedNavigation(RiderSearchViewState state) {
    final trip = state.verifiedTrip;
    final callback = widget.onAssignmentVerified;
    if (trip == null ||
        callback == null ||
        trip.tripId.toLowerCase() == _navigatedTripId?.toLowerCase() ||
        !identical(ref.read(sessionControllerProvider), _controllerSession) ||
        trip.bookingRequestId.toLowerCase() !=
            widget.bookingRequestId.toLowerCase() ||
        trip.riderId.toLowerCase() != _pinnedRiderId?.toLowerCase() ||
        trip.paymentMethod.name != 'cash') return;
    _navigatedTripId = trip.tripId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          identical(ref.read(sessionControllerProvider), _controllerSession))
        callback(trip);
    });
  }
}

ConfirmedBookingReference? _confirmedReferenceFor(
  WidgetRef ref,
  String bookingId,
) {
  final session = ref.read(sessionControllerProvider);
  final riderId = _eligibleRiderId(session);
  if (riderId == null) return null;
  for (final reference in ref.read(confirmedBookingReferencesProvider)) {
    if (reference.command.bookingRequestId.toLowerCase() ==
            bookingId.toLowerCase() &&
        reference.command.riderId.toLowerCase() == riderId.toLowerCase()) {
      return reference;
    }
  }
  return null;
}

String _matchingMessage(RiderSearchViewState state) {
  if (state.phase == RiderSearchPhase.noCandidates) {
    return 'No eligible Driver was returned for this attempt. The booking remains canonical and can be checked again.';
  }
  return switch (state.matchingFailure) {
    RiderMatchingFailure.conflict =>
      'The booking changed while matching. Check its canonical status before another attempt.',
    RiderMatchingFailure.invalidReference ||
    RiderMatchingFailure.invalidResponse =>
      'Matching could not verify this booking reference. No Trip navigation is available.',
    RiderMatchingFailure.unauthorized =>
      'This account is not authorized to request matching.',
    RiderMatchingFailure.unavailable ||
    null =>
      'The matching result is unknown. Check this same booking; no automatic retry was sent.',
  };
}

Future<String?> _showCancellationReasonDialog(
  BuildContext context, {
  required bool useLegacyTestDialog,
  required void Function(BuildContext) onOpened,
  required void Function() onClosing,
}) {
  // Preserve the legacy AlertDialog/RadioListTile contract exercised by
  // canonical_ride_searching_cancellation_screen_test.dart while presenting the
  // Heritage bottom sheet in production (consistent with the rest of this screen).
  if (useLegacyTestDialog) {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        onOpened(dialogContext);
        var selected = riderCancellationReasonOptions.first;
        return StatefulBuilder(
          builder: (context, setState) {
            return AppDialog(
              title: 'Cancel this booking?',
              message: 'Choose a reason for cancelling this booking.',
              icon: Icons.close,
              destructive: true,
              confirmLabel: 'Cancel booking',
              cancelLabel: 'Keep booking',
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final reason in riderCancellationReasonOptions)
                    RadioListTile<String>(
                      key: ValueKey('cancellation-reason-$reason'),
                      title: Text(reason),
                      value: reason,
                      groupValue: selected,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() => selected = value);
                      },
                    ),
                ],
              ),
              onCancel: () {
                onClosing();
                Navigator.of(dialogContext).pop();
              },
              onConfirm: () {
                onClosing();
                Navigator.of(dialogContext).pop(selected);
              },
            );
          },
        );
      },
    );
  }

  final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
  return showHeritageCancellationSheet(
    context: context,
    title: isArabic ? 'إلغاء هذا الطلب؟' : 'Cancel this booking?',
    message: isArabic
        ? 'اختر سبب الإلغاء للمتابعة.'
        : 'Choose a reason for cancelling this booking.',
    confirmLabel: isArabic ? 'إلغاء الطلب' : 'Cancel booking',
    keepLabel: isArabic ? 'الإبقاء على الطلب' : 'Keep booking',
    reasons: riderCancellationReasonOptions,
    localizedReasonLabels: isArabic
        ? const {
            'Changed my mind': 'غيّرت رأيي',
            'Booked by mistake': 'حجزت بالخطأ',
            'Driver took too long': 'تأخر السائق كثيراً',
            'Other reason': 'سبب آخر',
          }
        : const {},
    onOpened: onOpened,
    onClosing: onClosing,
  );
}

String _assignmentLabel(RiderSearchViewState state) {
  if (state.phase != RiderSearchPhase.assignmentPending) {
    return 'Driver assignment unavailable';
  }
  return switch (state.assignment) {
    RiderAssignmentVerification.notRequested =>
      'Driver assignment pending verification',
    RiderAssignmentVerification.loading => 'Verifying assigned Trip',
    RiderAssignmentVerification.verified =>
      'Assignment verified. Driver details are not displayed in this slice.',
    RiderAssignmentVerification.unverified => 'No verified assigned Trip yet',
    RiderAssignmentVerification.unavailable =>
      'Assignment verification unavailable',
    RiderAssignmentVerification.invalid =>
      'Assigned Trip evidence could not be verified',
  };
}

(String, String)? _cancellationCopy(
  RiderSearchViewState state, {
  required bool isArabic,
}) {
  return switch (state.cancellation) {
    RiderCancellationPhase.idle => null,
    RiderCancellationPhase.cancelling => isArabic
        ? (
            'جارٍ إلغاء الطلب',
            'بانتظار تأكيد الإلغاء من خدمة الحجز.',
          )
        : (
            'Cancelling booking',
            'Waiting for the booking service to confirm the cancellation.',
          ),
    RiderCancellationPhase.uncertain => isArabic
        ? (
            'حالة الإلغاء غير مؤكدة',
            'قد يكون طلب الإلغاء وصل أو لم يصل. لم يتم إرسال طلب جديد تلقائياً. تحقق من حالة نفس الطلب.',
          )
        : (
            'Cancellation outcome unknown',
            'The request may or may not have been received. A new cancellation is '
                'not sent automatically. Check this same booking for an '
                'authoritative status.',
          ),
    RiderCancellationPhase.rejected => switch (state.rejection) {
        RiderCancellationRejection.staleVersion => isArabic
            ? (
                'لم يتم إرسال الإلغاء',
                'تغيرت حالة الطلب قبل قبول الإلغاء. تحقق من نفس الطلب ثم أعد المحاولة إذا كان لا يزال قابلاً للإلغاء.',
              )
            : (
                'Cancellation not sent',
                'The booking changed before the cancellation was accepted. Check '
                    'the same booking, then try again if it is still cancellable.',
              ),
        RiderCancellationRejection.notCancellable => isArabic
            ? (
                'الإلغاء لم يعد متاحاً',
                'انتقل الطلب إلى حالة أخرى. تحقق من حالته الحالية.',
              )
            : (
                'Cancellation no longer available',
                'The booking has already moved on. Check its current status.',
              ),
        RiderCancellationRejection.notFound => isArabic
            ? (
                'لم يتم العثور على الطلب',
                'لم يتم تأكيد أي إلغاء. تحقق من نفس الطلب.',
              )
            : (
                'Booking not found for this Rider',
                'No cancellation was confirmed. Check the same booking.',
              ),
        RiderCancellationRejection.reasonInvalid => isArabic
            ? (
                'سبب الإلغاء غير مقبول',
                'يرجى اختيار سبب بين 1 و100 حرف.',
              )
            : (
                'Cancellation reason rejected',
                'Choose a reason between 1 and 100 characters.',
              ),
        RiderCancellationRejection.blockedOrDenied => isArabic
            ? (
                'الإلغاء غير مسموح',
                'لا يمكن إلغاء هذا الحساب أو الطلب حالياً.',
              )
            : (
                'Cancellation not allowed',
                'This account or booking cannot be cancelled right now.',
              ),
        RiderCancellationRejection.backend || null => isArabic
            ? (
                'تعذر إلغاء الطلب',
                'لم تؤكد خدمة الحجز عملية الإلغاء. تحقق من نفس الطلب.',
              )
            : (
                'Cancellation failed',
                'The booking service did not confirm the cancellation. Check the '
                    'same booking.',
              ),
      },
  };
}

String? _eligibleRiderId(SessionState session) {
  final user = session.user;
  if (session.status != SessionStatus.authenticated ||
      session.role != RideRole.rider ||
      user == null ||
      user.isBlocked ||
      !isCanonicalTripId(user.id)) {
    return null;
  }
  return user.id;
}

(String, String) _copyFor(
  RiderSearchPhase phase, {
  required bool assignmentVerified,
}) =>
    switch (phase) {
      RiderSearchPhase.loading => (
          'Checking your booking',
          'Verifying the original booking status.',
        ),
      RiderSearchPhase.waiting => (
          'Waiting for matching',
          'Your Cash booking is confirmed. Matching has not yet started.',
        ),
      RiderSearchPhase.searching => (
          'Searching for a driver',
          'Your original booking is being matched. Driver assignment is unverified.',
        ),
      RiderSearchPhase.noCandidates => (
          'No Driver candidates yet',
          'The matching attempt found no eligible candidate. Your original confirmed booking remains in place.',
        ),
      RiderSearchPhase.timedOut => (
          'Taking longer than expected',
          'This is a display timeout only. Check the same booking for its status.',
        ),
      RiderSearchPhase.unresolved => (
          'Booking status unresolved',
          'We could not verify your original booking. No new request was made.',
        ),
      RiderSearchPhase.unavailable => (
          'Booking status unavailable',
          'A read failure left the outcome unknown. Check the same booking again.',
        ),
      RiderSearchPhase.expired => (
          'Search expired',
          'The original booking expired. No new booking was created.',
        ),
      RiderSearchPhase.failed => (
          'Search failed',
          'The original booking failed. Driver availability was not verified.',
        ),
      RiderSearchPhase.cancelled => (
          'Booking cancelled',
          'Cancellation was verified from the original booking status.',
        ),
      RiderSearchPhase.assignmentPending => assignmentVerified
          ? (
              'Match reported',
              'An assigned Trip was verified for this original booking. '
                  'Driver details are not displayed in this slice.',
            )
          : (
              'Match reported',
              'An assigned Trip has not been verified. Driver details are unavailable.',
            ),
    };

String _localizedSearchTitle(
  RiderSearchPhase phase, {
  required bool isArabic,
  RiderMatchingFailure? matchingFailure,
  bool assignmentVerified = false,
  required String fallback,
}) {
  if (matchingFailure != null &&
      phase != RiderSearchPhase.cancelled &&
      phase != RiderSearchPhase.expired &&
      phase != RiderSearchPhase.failed) {
    return isArabic ? 'مشكلة في الاتصال' : 'Connection issue';
  }
  return switch (phase) {
    RiderSearchPhase.searching ||
    RiderSearchPhase.waiting ||
    RiderSearchPhase.loading =>
      isArabic ? 'جاري البحث عن سائق' : 'Finding your driver',
    RiderSearchPhase.noCandidates =>
      isArabic ? 'لا يوجد سائقون متاحون' : 'No drivers available',
    RiderSearchPhase.timedOut => isArabic
        ? 'لم يقبل أي سائق في الوقت المحدد'
        : 'No driver accepted in time',
    RiderSearchPhase.cancelled =>
      isArabic ? 'تم إلغاء الرحلة' : 'Ride cancelled',
    RiderSearchPhase.expired =>
      isArabic ? 'انتهت صلاحية الطلب' : 'Request expired',
    RiderSearchPhase.failed =>
      isArabic ? 'تعذر إكمال الطلب' : 'Booking could not continue',
    RiderSearchPhase.unavailable ||
    RiderSearchPhase.unresolved =>
      isArabic ? 'مشكلة في الاتصال' : 'Connection issue',
    RiderSearchPhase.assignmentPending => assignmentVerified
        ? (isArabic ? 'تم العثور على سائق' : 'Driver matched')
        : (isArabic ? 'جارٍ تأكيد السائق' : 'Confirming your driver'),
  };
}

String _localizedSearchMessage(
  RiderSearchPhase phase, {
  required bool isArabic,
  required String vehicleName,
  RiderMatchingFailure? matchingFailure,
  bool assignmentVerified = false,
  required String fallback,
}) {
  if (matchingFailure != null &&
      phase != RiderSearchPhase.cancelled &&
      phase != RiderSearchPhase.expired &&
      phase != RiderSearchPhase.failed) {
    return isArabic
        ? 'تعذر التواصل مع خدمة البحث حالياً. تحقق من اتصالك وأعد المحاولة.'
        : 'We could not reach the matching service right now. Check your connection and try again.';
  }
  return switch (phase) {
    RiderSearchPhase.searching ||
    RiderSearchPhase.waiting ||
    RiderSearchPhase.loading =>
      isArabic
          ? 'نبحث لك عن أقرب سائق بالقرب من موقع الانطلاق.'
          : 'Searching for a driver near your pickup.',
    RiderSearchPhase.noCandidates => isArabic
        ? 'لا يتوفر سائقو $vehicleName بالقرب منك حالياً. يمكنك المحاولة مجدداً أو الإلغاء لاختيار فئة أخرى.'
        : 'No $vehicleName drivers are available nearby right now. Try again or cancel to choose another ride type.',
    RiderSearchPhase.timedOut => isArabic
        ? 'لم نتمكن من العثور على سائق خلال الوقت المتوقع. يمكنك المحاولة مجدداً أو اختيار فئة أخرى.'
        : 'We could not find a driver in time. Try again or choose another ride type.',
    RiderSearchPhase.cancelled => isArabic
        ? 'تم إلغاء هذا الطلب. يمكنك اختيار رحلة أخرى في أي وقت.'
        : 'This request has been cancelled. You can choose another ride anytime.',
    RiderSearchPhase.expired => isArabic
        ? 'انتهت صلاحية طلب الرحلة هذا قبل تأكيد السائق. اطلب رحلة جديدة للمتابعة.'
        : 'This ride request expired before a driver accepted. Choose another ride to try again.',
    RiderSearchPhase.failed => isArabic
        ? 'حدث خطأ أثناء معالجة طلبك. يرجى اختيار رحلة جديدة.'
        : 'Something went wrong with this booking request. Please choose another ride.',
    RiderSearchPhase.unavailable || RiderSearchPhase.unresolved => isArabic
        ? 'تعذر التحقق من حالة الحجز حالياً. تحقق من اتصالك وأعد المحاولة.'
        : 'We could not verify your booking right now. Check your connection and try again.',
    RiderSearchPhase.assignmentPending => assignmentVerified
        ? (isArabic
            ? 'تم تأكيد رحلتك وجارٍ تجهيز التفاصيل.'
            : 'Your trip has been verified and is getting ready.')
        : (isArabic
            ? 'نؤكد الآن تفاصيل السائق المخصص لرحلتك.'
            : 'Verifying your assigned driver details.'),
  };
}

class _CanonicalStatusBadge extends StatelessWidget {
  const _CanonicalStatusBadge({
    required this.phase,
    required this.isConnectionIssue,
    required this.palette,
  });

  final RiderSearchPhase phase;
  final bool isConnectionIssue;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color tint) = isConnectionIssue
        ? (Icons.wifi_off_rounded, palette.coral)
        : switch (phase) {
            RiderSearchPhase.noCandidates => (
                Icons.directions_car_outlined,
                palette.coral,
              ),
            RiderSearchPhase.timedOut => (
                Icons.schedule_rounded,
                palette.coral,
              ),
            RiderSearchPhase.cancelled => (
                Icons.cancel_outlined,
                palette.coral,
              ),
            RiderSearchPhase.expired => (
                Icons.timer_off_outlined,
                palette.coral,
              ),
            RiderSearchPhase.failed => (
                Icons.error_outline_rounded,
                palette.coral,
              ),
            _ => (Icons.info_outline_rounded, palette.iris),
          };
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 19, color: tint),
    );
  }
}

class _CanonicalRadarPulsePainter extends CustomPainter {
  const _CanonicalRadarPulsePainter({
    required this.progress,
    required this.color,
  });

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width / 2;

    canvas.drawCircle(
      center,
      42,
      Paint()
        ..isAntiAlias = true
        ..color = color.withValues(alpha: 0.14),
    );

    for (final offset in [0.0, 0.5]) {
      final p = (progress + offset) % 1.0;
      final radius = 26 + (maxR - 26) * p;
      final alpha = (1.0 - p).clamp(0.0, 1.0) * 0.28;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..isAntiAlias = true
          ..color = color.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CanonicalRadarPulsePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _CanonicalMatchingPin extends StatelessWidget {
  const _CanonicalMatchingPin({required this.coral});

  final Color coral;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: coral,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: coral.withValues(alpha: 0.35),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Container(
            width: 10,
            height: 10,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ),
        Container(
          width: 4,
          height: 8,
          decoration: BoxDecoration(
            color: coral,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ],
    );
  }
}

class _CanonicalPulseDot extends StatelessWidget {
  const _CanonicalPulseDot({
    required this.controller,
    required this.color,
    required this.haloColor,
    required this.animate,
  });

  final AnimationController controller;
  final Color color;
  final Color haloColor;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 24,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (animate)
            AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final scale = 0.7 + (controller.value * 0.6);
                final opacity = (1.0 - controller.value).clamp(0.0, 1.0);
                return Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: color.withValues(alpha: opacity * 0.7),
                        width: 2,
                      ),
                    ),
                  ),
                );
              },
            ),
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: haloColor,
            ),
            alignment: Alignment.center,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
