import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/booking_handoff.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/rider_booking_search.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/features/booking/application/rider_booking_integration_gate.dart';
import 'package:ridex/core/providers/diagnostics_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';

/// Real booking confirmation stops here; it never enters Mock trip matching.
class BookingConfirmationScreen extends ConsumerStatefulWidget {
  const BookingConfirmationScreen({super.key, this.bookingRequestId});
  final String? bookingRequestId;
  @override
  ConsumerState<BookingConfirmationScreen> createState() =>
      _BookingConfirmationScreenState();
}

class _BookingConfirmationScreenState
    extends ConsumerState<BookingConfirmationScreen> {
  BookingHandoff? _handoff;
  SessionState? _ownerSession;
  int _requestGeneration = 0;
  bool _busy = false;
  bool _failed = false;
  bool _paymentMethodUnavailable = false;
  bool _fareDifferenceAcknowledged = false;
  RiderBookingSearchStatus? _terminalStatus;
  // One confirmed booking may initiate at most one navigation at a time.
  // Do not treat a missing confirmed reference as permission to dispatch twice.
  bool _matchingNavigationInProgress = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() {
      if (mounted) unawaited(_resolve());
    });
  }

  @override
  void didUpdateWidget(covariant BookingConfirmationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookingRequestId != widget.bookingRequestId) {
      _requestGeneration++;
      _handoff = null;
      _ownerSession = null;
      _terminalStatus = null;
      _fareDifferenceAcknowledged = false;
      _busy = false;
      unawaited(_resolve());
    }
  }

  Future<void> _resolve({bool confirm = false, bool retire = false}) async {
    if (!mounted || _busy) return;
    final session = ref.read(sessionControllerProvider);
    final reporter = ref.read(appErrorReporterProvider);
    if (confirm &&
        (_handoff == null ||
            _handoff!.isConfirmed ||
            !identical(session, _ownerSession))) {
      return;
    }
    final requestGeneration = ++_requestGeneration;
    if (widget.bookingRequestId != null &&
        widget.bookingRequestId!.isNotEmpty &&
        !confirm &&
        !retire) {
      try {
        final booking = await ref
            .read(riderBookingSearchRepositoryProvider)
            .readBooking(bookingRequestId: widget.bookingRequestId!);
        if (!mounted ||
            requestGeneration != _requestGeneration ||
            !identical(ref.read(sessionControllerProvider), session)) {
          return;
        }
        if (booking != null &&
            booking.riderId.toLowerCase() == session.user?.id.toLowerCase() &&
            booking.bookingRequestId.toLowerCase() ==
                widget.bookingRequestId!.toLowerCase() &&
            (booking.status == RiderBookingSearchStatus.cancelled ||
                booking.status == RiderBookingSearchStatus.expired ||
                booking.status == RiderBookingSearchStatus.failed)) {
          setState(() {
            _terminalStatus = booking.status;
            _handoff = null;
            _ownerSession = session;
            _busy = false;
            _failed = false;
            _paymentMethodUnavailable = false;
          });
          return;
        }
      } on Object {
        // The existing fare-lock read below still controls confirmation.
      }
    }
    final retirementCommand = retire ? _handoff?.command : null;
    setState(() {
      // A displayed snapshot is never retained as authorization while a fresh
      // verification is pending, or after any verification failure.
      _handoff = null;
      _ownerSession = null;
      _fareDifferenceAcknowledged = false;
      _busy = true;
      _failed = false;
      _paymentMethodUnavailable = false;
    });
    try {
      final controller = ref.read(pendingFareLockControllerProvider.notifier);
      final result = retirementCommand != null
          ? await controller.resolveConfirmedEvidence(retirementCommand)
          : await controller.bookingHandoff(
              confirm: confirm, bookingRequestId: widget.bookingRequestId);
      if (!mounted || requestGeneration != _requestGeneration) return;
      if (!identical(ref.read(sessionControllerProvider), session)) {
        setState(() {
          _handoff = null;
          _failed = true;
          _busy = false;
        });
        return;
      }
      setState(() {
        _terminalStatus = null;
        _handoff = result;
        _ownerSession = session;
        _busy = false;
      });
    } on Object catch (error, stackTrace) {
      final paymentMethodUnavailable = error is FareException &&
          error.failure == FareFailure.unsupportedPaymentMethod;
      if (error is! FareException) {
        try {
          reporter.report(
              operation: 'handing off the original booking',
              error: error,
              stackTrace: stackTrace);
        } on Object {
          // Diagnostics cannot prevent recovery UI from settling.
        }
      }
      if (mounted && requestGeneration == _requestGeneration) {
        setState(() {
          _handoff = null;
          _ownerSession = null;
          _failed = !paymentMethodUnavailable;
          _paymentMethodUnavailable = paymentMethodUnavailable;
          _busy = false;
        });
      }
    }
  }

  Future<void> _startCanonicalMatching(BookingHandoff handoff) async {
    if (_matchingNavigationInProgress ||
        _busy ||
        !mounted ||
        !riderCashMatchingIntegrationEnabled ||
        !handoff.isConfirmed ||
        handoff.booking.paymentMethod != PaymentMethod.cash ||
        !identical(ref.read(sessionControllerProvider), _ownerSession)) {
      return;
    }
    _matchingNavigationInProgress = true;
    try {
      final bookingId = handoff.booking.id;
      var reference = _confirmedReference(bookingId);
      if (reference == null) {
        // Resolve the original locked booking first. Never synthesize a
        // reference or start matching from an unverified UI-only snapshot.
        await _resolve(retire: true);
        if (!mounted ||
            !identical(ref.read(sessionControllerProvider), _ownerSession)) {
          return;
        }
        reference = _confirmedReference(bookingId);
      }
      if (!mounted ||
          !identical(ref.read(sessionControllerProvider), _ownerSession) ||
          reference == null ||
          reference.command.riderId.toLowerCase() !=
              ref.read(sessionControllerProvider).user?.id.toLowerCase() ||
          reference.command.bookingRequestId.toLowerCase() !=
              bookingId.toLowerCase()) {
        return;
      }
      // Matching itself happens in the scoped searching controller. This
      // navigation is not evidence that an offer or Trip exists.
      context.go(
        '/rider/cash-searching?booking=${Uri.encodeQueryComponent(bookingId)}',
      );
    } finally {
      _matchingNavigationInProgress = false;
    }
  }

  ConfirmedBookingReference? _confirmedReference(String bookingId) {
    for (final reference in ref.read(confirmedBookingReferencesProvider)) {
      if (reference.command.bookingRequestId.toLowerCase() ==
          bookingId.toLowerCase()) {
        return reference;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionControllerProvider, (previous, next) {
      if (identical(previous, next)) return;
      setState(() {
        // Even a same-Rider refresh invalidates the previous authorization.
        // A delayed response cannot restore it or overwrite a newer request.
        _requestGeneration++;
        _handoff = null;
        _ownerSession = null;
        _terminalStatus = null;
        _fareDifferenceAcknowledged = false;
        _busy = false;
        _failed = true;
        _paymentMethodUnavailable = false;
      });
    });
    final session = ref.watch(sessionControllerProvider);
    final pending = ref.watch(pendingFareLockControllerProvider);
    final references = ref.watch(confirmedBookingReferencesProvider);
    final retired = _handoff != null &&
        references.any((r) => r.command.hasSameLockIdentity(_handoff!.command));
    final handoff = _handoff != null &&
            identical(session, _ownerSession) &&
            (pending?.hasSameLockIdentity(_handoff!.command) == true ||
                retired) &&
            _handoff!.command.riderId == session.user?.id
        ? _handoff
        : null;
    final previewFare = handoff?.command.displayedPreviewFareFils;
    final fareChanged =
        previewFare != null && previewFare != handoff?.quote.fixedFareFils;
    return AppScaffold(
        title: 'Original booking',
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (_busy)
              const Center(child: CircularProgressIndicator())
            else if (_terminalStatus != null) ...[
              Text(
                  switch (_terminalStatus!) {
                    RiderBookingSearchStatus.cancelled => 'Booking cancelled',
                    RiderBookingSearchStatus.expired => 'Booking expired',
                    RiderBookingSearchStatus.failed => 'Booking ended',
                    _ => 'Booking status verified',
                  },
                  key: const ValueKey('confirmation-terminal-status')),
              const Text(
                  'The original booking is terminal. No new booking was created.'),
              AppButton(
                label: 'Return to Rider home',
                onPressed: () => context.go('/rider/home'),
              ),
              AppButton(
                label: 'Check booking status',
                variant: AppButtonVariant.secondary,
                onPressed: () => unawaited(_resolve()),
              ),
            ] else if (handoff != null) ...[
              Text(handoff.isConfirmed
                  ? 'Booking confirmed'
                  : 'Fare locked — booking not yet confirmed'),
              const SizedBox(height: 16),
              Text(
                  'Locked fare: ${formatFareFils(handoff.quote.fixedFareFils)}'),
              if (!handoff.isConfirmed &&
                  handoff.booking.paymentMethod == PaymentMethod.cash &&
                  fareChanged) ...[
                Text(
                  'The confirmed fare differs from the preview. Preview: '
                  '${formatFareFils(previewFare)}. Locked fare: '
                  '${formatFareFils(handoff.quote.fixedFareFils)}.',
                  key: const ValueKey('fare-lock-difference'),
                ),
                CheckboxListTile(
                  key: const ValueKey('fare-lock-difference-acknowledgement'),
                  contentPadding: EdgeInsets.zero,
                  value: _fareDifferenceAcknowledged,
                  title: const Text('I accept the locked fare'),
                  onChanged: (value) => setState(
                    () => _fareDifferenceAcknowledged = value ?? false,
                  ),
                ),
              ],
              const Text(
                  'This is your original booking. Current route selections do not change this fare.'),
              if (!handoff.isConfirmed &&
                  handoff.booking.paymentMethod == PaymentMethod.cash)
                AppButton(
                    label: 'Confirm original booking',
                    onPressed: fareChanged && !_fareDifferenceAcknowledged
                        ? null
                        : () => unawaited(_resolve(confirm: true))),
              if (!handoff.isConfirmed &&
                  handoff.booking.paymentMethod == PaymentMethod.card)
                const Text(
                    'This locked booking uses Card. Card confirmation is '
                    'unavailable, and a locked payment method cannot be '
                    'switched to Cash.'),
              if (!handoff.isConfirmed && handoff.booking.paymentMethod == null)
                const Text(
                    'The locked booking payment method could not be verified. Confirmation is paused.'),
              if (handoff.isConfirmed &&
                  !retired &&
                  !riderCashMatchingIntegrationEnabled)
                AppButton(
                    label: 'Resolve evidence for another booking',
                    onPressed: () => unawaited(_resolve(retire: true))),
              if (handoff.isConfirmed &&
                  handoff.booking.paymentMethod == PaymentMethod.cash &&
                  riderCashMatchingIntegrationEnabled)
                AppButton(
                  key: const ValueKey('start-canonical-cash-matching'),
                  label: 'Find a driver',
                  onPressed: _busy || _matchingNavigationInProgress
                      ? null
                      : () => unawaited(_startCanonicalMatching(handoff)),
                ),
              if (handoff.isConfirmed && retired)
                AppButton(
                    label: 'Start another booking',
                    onPressed: () => context.go('/rider/home')),
              if (handoff.isConfirmed)
                Text(riderCashMatchingIntegrationEnabled && retired
                    ? 'Matching uses this confirmed Cash booking and its saved canonical fare reference.'
                    : 'Your booking is confirmed. Live driver matching is not available yet.'),
            ] else ...[
              Text(_paymentMethodUnavailable
                  ? 'The canonical payment method is unavailable or unsupported. Confirmation is paused.'
                  : 'Booking status is unresolved. Confirmation and changes are paused.'),
              if (_failed)
                const Text(
                    'We could not verify your original booking. Sign in as the original Rider and check again.'),
              AppButton(
                  label: 'Check booking status',
                  onPressed: () => unawaited(_resolve())),
            ],
            const SizedBox(height: 16),
            Text(retired
                ? 'Your confirmed booking reference is saved separately.'
                : 'Your original fare-lock recovery evidence remains protected.'),
          ],
        ));
  }
}
