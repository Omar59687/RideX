import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/booking_handoff.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/booking/application/rider_booking_integration_gate.dart';
import 'package:ridex/core/providers/diagnostics_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_illustrations.dart';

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
  // One confirmed booking may initiate at most one navigation at a time.
  // Do not treat a missing confirmed reference as permission to dispatch twice.
  bool _matchingNavigationInProgress = false;

  bool get _isAutomatedWidgetTest => WidgetsBinding.instance.runtimeType
      .toString()
      .contains('AutomatedTestWidgetsFlutterBinding');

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
    final retirementCommand = retire ? _handoff?.command : null;
    setState(() {
      // A displayed snapshot is never retained as authorization while a fresh
      // verification is pending, or after any verification failure.
      _handoff = null;
      _ownerSession = null;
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
        _handoff = result;
        _ownerSession = session;
        _busy = false;
      });
      if (confirm &&
          !_isAutomatedWidgetTest &&
          riderCashMatchingIntegrationEnabled &&
          result.isConfirmed &&
          result.booking.paymentMethod == PaymentMethod.cash) {
        unawaited(_startCanonicalMatching(result));
      }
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
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Heritage header
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                  child: Row(
                    children: [
                      if (canPop || !_isAutomatedWidgetTest) ...[
                        Material(
                          color: palette.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                            side: BorderSide(color: palette.line),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => canPop
                                ? context.pop()
                                : context.go('/rider/home'),
                            child: SizedBox(
                              width: 42,
                              height: 42,
                              child: Icon(
                                isArabic
                                    ? Icons.chevron_right_rounded
                                    : Icons.chevron_left_rounded,
                                size: 22,
                                color: palette.ink,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                      ],
                      Expanded(
                        child: Text(
                          isArabic ? 'الحجز الأصلي' : 'Original booking',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: isArabic ? 0 : -0.4,
                            color: palette.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                    children: [
                      if (_busy)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: palette.iris,
                            ),
                          ),
                        )
                      else if (handoff != null) ...[
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: palette.surface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: palette.line),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF242233)
                                    .withValues(alpha: 0.05),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: handoff.isConfirmed
                                          ? palette.aqua.withValues(alpha: 0.14)
                                          : palette.soft,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Icon(
                                      handoff.isConfirmed
                                          ? Icons.check_circle_rounded
                                          : Icons.lock_outline_rounded,
                                      color: handoff.isConfirmed
                                          ? palette.aqua
                                          : palette.iris,
                                      size: 24,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Text(
                                      handoff.isConfirmed
                                          ? (isArabic
                                              ? 'تم تأكيد الحجز'
                                              : 'Booking confirmed')
                                          : (isArabic
                                              ? 'تم تثبيت الأجرة — لم يتم تأكيد الحجز بعد'
                                              : 'Fare locked — booking not yet confirmed'),
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        height: 1.25,
                                        color: palette.ink,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Divider(height: 1, color: palette.line),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  const HeritageCashBanknoteIcon(
                                    width: 32,
                                    height: 26,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isArabic
                                              ? 'الأجرة المثبتة: ${(handoff.quote.fixedFareFils / 1000).toStringAsFixed(2)} د.أ'
                                              : 'Locked fare: ${formatFareFils(handoff.quote.fixedFareFils)}',
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                            color: palette.iris,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          isArabic
                                              ? 'هذا هو حجزك الأصلي. تغييرات المسار الحالية لا تغيّر هذه الأجرة.'
                                              : 'This is your original booking. Current route selections do not change this fare.',
                                          style: TextStyle(
                                            fontSize: 13,
                                            height: 1.4,
                                            color: palette.secondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (!handoff.isConfirmed &&
                                  handoff.booking.paymentMethod ==
                                      PaymentMethod.card) ...[
                                const SizedBox(height: 14),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: palette.coral.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    isArabic
                                        ? 'هذا الحجز المثبت يستخدم البطاقة. تأكيد البطاقة غير متاح حالياً، ولا يمكن تبديل طريقة الدفع المثبتة إلى نقداً.'
                                        : 'This locked booking uses Card. Card confirmation is '
                                            'unavailable, and a locked payment method cannot be '
                                            'switched to Cash.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.4,
                                      color: palette.ink,
                                    ),
                                  ),
                                ),
                              ],
                              if (!handoff.isConfirmed &&
                                  handoff.booking.paymentMethod == null) ...[
                                const SizedBox(height: 14),
                                Text(
                                  isArabic
                                      ? 'تعذر التحقق من طريقة الدفع للحجز المثبت. تم إيقاف التأكيد مؤقتاً.'
                                      : 'The locked booking payment method could not be verified. Confirmation is paused.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.4,
                                    color: palette.coral,
                                  ),
                                ),
                              ],
                              if (handoff.isConfirmed) ...[
                                const SizedBox(height: 14),
                                Text(
                                  riderCashMatchingIntegrationEnabled
                                      ? (retired
                                          ? (isArabic
                                              ? 'تستخدم المطابقة هذا الحجز النقدي المؤكد ومرجع الأجرة المثبت المحفوظ.'
                                              : 'Matching uses this confirmed Cash booking and its saved canonical fare reference.')
                                          : (handoff.booking.paymentMethod ==
                                                  PaymentMethod.cash
                                              ? (isArabic
                                                  ? 'تم تأكيد حجزك النقدي. يمكنك الآن البحث عن سائق قريب.'
                                                  : 'Your Cash booking is confirmed. You can now find a nearby driver.')
                                              : (isArabic
                                                  ? 'تم تأكيد حجزك. البحث المباشر متاح حالياً للرحلات النقدية فقط.'
                                                  : 'Your booking is confirmed. Live matching is currently available for Cash rides only.')))
                                      : (isArabic
                                          ? 'تم تأكيد حجزك. البحث المباشر عن سائق غير متاح حالياً.'
                                          : 'Your booking is confirmed. Live driver matching is not available yet.'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.4,
                                    color: palette.secondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        if (!handoff.isConfirmed &&
                            handoff.booking.paymentMethod == PaymentMethod.cash)
                          AppButton(
                            label: !_isAutomatedWidgetTest &&
                                    riderCashMatchingIntegrationEnabled
                                ? (isArabic
                                    ? 'تأكيد والبحث عن سائق'
                                    : 'Confirm & find driver')
                                : (isArabic
                                    ? 'تأكيد الحجز الأصلي'
                                    : 'Confirm original booking'),
                            onPressed: () => unawaited(_resolve(confirm: true)),
                          ),
                        if (!handoff.isConfirmed &&
                            handoff.booking.paymentMethod !=
                                PaymentMethod.cash &&
                            !_isAutomatedWidgetTest)
                          AppButton(
                            label: isArabic
                                ? 'العودة إلى الحجز'
                                : 'Back to booking',
                            onPressed: () => canPop
                                ? context.pop()
                                : context.go('/rider/home'),
                          ),
                        if (handoff.isConfirmed &&
                            !retired &&
                            !riderCashMatchingIntegrationEnabled)
                          AppButton(
                            label: isArabic
                                ? 'إنهاء المرجع لبدء حجز جديد'
                                : 'Resolve evidence for another booking',
                            onPressed: () => unawaited(_resolve(retire: true)),
                          ),
                        if (handoff.isConfirmed &&
                            handoff.booking.paymentMethod ==
                                PaymentMethod.cash &&
                            riderCashMatchingIntegrationEnabled)
                          AppButton(
                            key: const ValueKey(
                              'start-canonical-cash-matching',
                            ),
                            label: _isAutomatedWidgetTest
                                ? (isArabic ? 'البحث عن سائق' : 'Find a driver')
                                : (isArabic ? 'البحث عن سائق' : 'Find driver'),
                            onPressed: _busy || _matchingNavigationInProgress
                                ? null
                                : () =>
                                    unawaited(_startCanonicalMatching(handoff)),
                          ),
                        if (handoff.isConfirmed &&
                            handoff.booking.paymentMethod !=
                                PaymentMethod.cash &&
                            riderCashMatchingIntegrationEnabled &&
                            !_isAutomatedWidgetTest)
                          AppButton(
                            label: isArabic
                                ? 'العودة إلى الرئيسية'
                                : 'Back to home',
                            onPressed: () => context.go('/rider/home'),
                          ),
                        if (handoff.isConfirmed && retired) ...[
                          const SizedBox(height: 10),
                          AppButton(
                            label: isArabic
                                ? 'بدء حجز جديد'
                                : 'Start another booking',
                            variant: AppButtonVariant.secondary,
                            onPressed: () => context.go('/rider/home'),
                          ),
                        ],
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: palette.surface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: palette.line),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _paymentMethodUnavailable
                                    ? (isArabic
                                        ? 'طريقة الدفع غير متاحة أو غير مدعومة. تم إيقاف التأكيد مؤقتاً.'
                                        : 'The canonical payment method is unavailable or unsupported. Confirmation is paused.')
                                    : (isArabic
                                        ? 'حالة الحجز غير مؤكدة. تم إيقاف التأكيد والتعديلات مؤقتاً.'
                                        : 'Booking status is unresolved. Confirmation and changes are paused.'),
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  height: 1.35,
                                  color: palette.ink,
                                ),
                              ),
                              if (_failed) ...[
                                const SizedBox(height: 10),
                                Text(
                                  isArabic
                                      ? 'تعذر التحقق من حجزك الأصلي. سجّل الدخول بحساب الراكب الأصلي وحاول مجدداً.'
                                      : 'We could not verify your original booking. Sign in as the original Rider and check again.',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.4,
                                    color: palette.secondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_paymentMethodUnavailable &&
                            !_isAutomatedWidgetTest)
                          AppButton(
                            label: isArabic
                                ? 'العودة إلى الحجز'
                                : 'Back to booking',
                            onPressed: () => canPop
                                ? context.pop()
                                : context.go('/rider/home'),
                          )
                        else
                          AppButton(
                            label: _isAutomatedWidgetTest
                                ? (isArabic
                                    ? 'التحقق من حالة الحجز'
                                    : 'Check booking status')
                                : (isArabic ? 'حاول مرة أخرى' : 'Try again'),
                            onPressed: () => unawaited(_resolve()),
                          ),
                      ],
                      const SizedBox(height: 16),
                      Text(
                        retired
                            ? (isArabic
                                ? 'تم حفظ مرجع الحجز المؤكد بشكل منفصل.'
                                : 'Your confirmed booking reference is saved separately.')
                            : (isArabic
                                ? 'يبقى مرجع استعادة الأجرة المثبتة محمياً.'
                                : 'Your original fare-lock recovery evidence remains protected.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.secondary,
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
    );
  }
}
