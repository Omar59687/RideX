import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/models/card_payment.dart';
import 'package:ridex/core/models/cash_payment.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/driver_finance/driver_heritage_cash_screen.dart';
import 'package:ridex/features/driver_flow/application/driver_completion_handoff_controller.dart';
import 'package:ridex/features/driver_flow/domain/driver_completion_handoff.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_completion_handoff_provider.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Fail-closed replacement for the legacy shared Driver success route.
/// A route ID is only a locator: Trip completion, Payment and Receipt each
/// require their own current, authorized handoff evidence.
class DriverCompletionStatusScreen extends ConsumerStatefulWidget {
  const DriverCompletionStatusScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<DriverCompletionStatusScreen> createState() =>
      _DriverCompletionStatusScreenState();
}

class _DriverCompletionStatusScreenState
    extends ConsumerState<DriverCompletionStatusScreen> {
  bool _scheduled = false;

  bool _isArabic(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar';

  String _t(BuildContext context, String en, String ar) =>
      _isArabic(context) ? ar : en;

  String _fontFamily(BuildContext context) => _isArabic(context)
      ? AppTextStyles.arabicFontFamily
      : AppTextStyles.fontFamily;

  String _cashStatusLabel(BuildContext context, CashPaymentStatus status) =>
      switch (status) {
        CashPaymentStatus.cashSelected => _t(
            context,
            'Cash payment pending collection.',
            'الدفع النقدي بانتظار التحصيل.',
          ),
        CashPaymentStatus.paid => _t(
            context,
            'Cash payment collected.',
            'تم تحصيل الدفع النقدي.',
          ),
        CashPaymentStatus.cancelled => _t(
            context,
            'Cash payment was cancelled.',
            'تم إلغاء الدفع النقدي.',
          ),
      };

  String _cardStatusLabel(BuildContext context, CardPaymentStatus status) =>
      switch (status) {
        CardPaymentStatus.cardPaymentPending => _t(
            context,
            'Card payment is pending.',
            'الدفع بالبطاقة قيد الانتظار.',
          ),
        CardPaymentStatus.cardPaymentAuthorized => _t(
            context,
            'Card payment is authorized.',
            'تم تفويض الدفع بالبطاقة.',
          ),
        CardPaymentStatus.cardPaymentSucceeded => _t(
            context,
            'Card payment succeeded.',
            'نجح الدفع بالبطاقة.',
          ),
        CardPaymentStatus.cardPaymentFailed => _t(
            context,
            'Card payment failed.',
            'فشل الدفع بالبطاقة.',
          ),
        CardPaymentStatus.paymentCancelled => _t(
            context,
            'Card payment was cancelled.',
            'تم إلغاء الدفع بالبطاقة.',
          ),
        CardPaymentStatus.refundPending => _t(
            context,
            'Card refund is pending.',
            'استرداد المبلغ للبطاقة قيد الانتظار.',
          ),
        CardPaymentStatus.refunded => _t(
            context,
            'Card payment was refunded.',
            'تم استرداد المبلغ للبطاقة.',
          ),
      };

  void _scheduleRead(DriverCompletionHandoffController? controller) {
    if (_scheduled ||
        controller == null ||
        controller.tripId != widget.tripId) {
      return;
    }
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && controller.tripId == widget.tripId) {
        controller.refresh();
      }
    });
  }

  void _goDriverHome(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/driver/home');
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final controller = ref.watch(driverCompletionStatusProvider(widget.tripId));
    if (controller == null) {
      return DriverHeritageCashScreen(tripId: widget.tripId);
    }
    _scheduleRead(controller);
    final user = session.user;
    final palette = HeritageHomePalette.of(context);

    final event = controller.event;
    final trip = event.trip;
    final verifiedCompletion = user != null &&
        session.status == SessionStatus.authenticated &&
        session.role == RideRole.driver &&
        !user.isBlocked &&
        user.driverApprovalStatus == DriverApprovalStatus.approved &&
        controller.tripId == widget.tripId &&
        event.scope?.isApprovedDriver == true &&
        event.scope?.owner.driverId?.toLowerCase() == user.id.toLowerCase() &&
        event.tripState == DriverHandoffReadState.verified &&
        event.tripCompleted &&
        trip?.tripId.toLowerCase() == widget.tripId.toLowerCase() &&
        trip?.driverId.toLowerCase() == user.id.toLowerCase();

    final fontFamily = _fontFamily(context);

    return Scaffold(
      backgroundColor: palette.bg,
      appBar: AppBar(
        backgroundColor: palette.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: palette.ink,
        elevation: 0,
        title: Text(
          _t(context, 'Trip completion status', 'حالة إتمام الرحلة'),
          style: TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: AppTextStyles.fontFamilyFallback,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: palette.ink,
          ),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      (constraints.maxHeight - 32).clamp(0.0, double.infinity),
                ),
                child: IntrinsicHeight(
                  child: verifiedCompletion
                      ? _verifiedCompletionBody(
                          context,
                          controller,
                          event,
                          palette,
                        )
                      : _unverifiedBody(context, controller, palette),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _unverifiedBody(
    BuildContext context,
    DriverCompletionHandoffController? controller,
    HeritageHomePalette palette,
  ) {
    final fontFamily = _fontFamily(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: RideXHeritageWordmark(fontSize: 25)),
        const Spacer(),
        Center(
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: palette.iris.withValues(alpha: 0.14),
            ),
            child: Icon(
              Icons.info_outline_rounded,
              size: 32,
              color: palette.iris,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          _t(
            context,
            'Trip completion details are unavailable or unverified.',
            'تفاصيل إتمام الرحلة غير متاحة أو غير مؤكدة.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: AppTextStyles.fontFamilyFallback,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: palette.ink,
            height: 1.35,
          ),
        ),
        const Spacer(),
        SizedBox(
          height: 54,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.iris,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: const StadiumBorder(),
              textStyle: TextStyle(
                fontFamily: fontFamily,
                fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: () => _goDriverHome(context),
            child: Text(_t(context, 'Driver Home', 'الصفحة الرئيسية للسائق')),
          ),
        ),
        if (controller?.canRefresh == true) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 50,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                backgroundColor: palette.surface,
                foregroundColor: palette.ink,
                side: BorderSide(color: palette.line),
                shape: const StadiumBorder(),
                textStyle: TextStyle(
                  fontFamily: fontFamily,
                  fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: controller!.refresh,
              child: Text(
                _t(context, 'Recheck status', 'إعادة التحقق من الحالة'),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _verifiedCompletionBody(
    BuildContext context,
    DriverCompletionHandoffController controller,
    DriverCompletionHandoffEvent event,
    HeritageHomePalette palette,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = _isArabic(context);
    final fontFamily = _fontFamily(context);
    final paymentMessage = switch (event.paymentState) {
      DriverHandoffReadState.verified => switch (event.payment) {
          DriverHandoffCashPayment(:final status) =>
            _cashStatusLabel(context, status),
          DriverHandoffCardPayment(:final status) =>
            _cardStatusLabel(context, status),
          null => _t(
              context,
              'Payment status is unverified.',
              'حالة الدفع غير مؤكدة.',
            ),
        },
      DriverHandoffReadState.loading => _t(
          context,
          'Checking payment status.',
          'جارٍ التحقق من حالة الدفع.',
        ),
      DriverHandoffReadState.missing ||
      DriverHandoffReadState.unknown ||
      DriverHandoffReadState.error ||
      DriverHandoffReadState.unauthorized =>
        _t(
          context,
          'Payment status is unavailable or unverified.',
          'حالة الدفع غير متاحة أو غير مؤكدة.',
        ),
      DriverHandoffReadState.notChecked => _t(
          context,
          'Payment status was not checked.',
          'لم يتم التحقق من حالة الدفع.',
        ),
    };
    final receipt = event.receiptState == DriverHandoffReadState.verified
        ? event.receipt
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: RideXHeritageWordmark(fontSize: 25)),
        const SizedBox(height: 20),
        Center(
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: palette.aqua.withValues(alpha: 0.14),
            ),
            child: Icon(
              Icons.check_rounded,
              size: 32,
              color: palette.aqua,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          _t(context, 'Trip completion verified.', 'تم تأكيد إتمام الرحلة.'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: AppTextStyles.fontFamilyFallback,
            fontSize: 26,
            fontWeight: FontWeight.w800,
            letterSpacing: isArabic ? 0 : -0.5,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: palette.line),
            boxShadow: isDark
                ? const [
                    BoxShadow(
                      color: Color(0x40080614),
                      offset: Offset(0, 6),
                      blurRadius: 18,
                    ),
                  ]
                : const [
                    BoxShadow(
                      color: Color(0x0D242233),
                      offset: Offset(0, 4),
                      blurRadius: 16,
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.payments_outlined,
                    size: 20,
                    color: event.paymentState == DriverHandoffReadState.verified
                        ? palette.aqua
                        : palette.secondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      paymentMessage,
                      key: const ValueKey('driver-payment-evidence'),
                      style: TextStyle(
                        fontFamily: fontFamily,
                        fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Divider(height: 1, color: palette.line),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    receipt != null
                        ? Icons.verified_outlined
                        : Icons.receipt_long_outlined,
                    size: 20,
                    color: receipt != null ? palette.aqua : palette.secondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      receipt == null
                          ? _t(
                              context,
                              'Receipt status is unavailable or unverified.',
                              'حالة الإيصال غير متاحة أو غير مؤكدة.',
                            )
                          : _t(
                              context,
                              'Verified receipt: ${receipt.number}',
                              'الإيصال المؤكد: ${receipt.number}',
                            ),
                      key: const ValueKey('driver-receipt-evidence'),
                      style: TextStyle(
                        fontFamily: fontFamily,
                        fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Spacer(),
        SizedBox(
          height: 54,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.iris,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: const StadiumBorder(),
              textStyle: TextStyle(
                fontFamily: fontFamily,
                fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: () => _goDriverHome(context),
            child: Text(_t(context, 'Driver Home', 'الصفحة الرئيسية للسائق')),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 50,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: palette.surface,
              foregroundColor: palette.ink,
              side: BorderSide(color: palette.line),
              shape: const StadiumBorder(),
              textStyle: TextStyle(
                fontFamily: fontFamily,
                fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: controller.canRefresh ? controller.refresh : null,
            child: Text(
              _t(context, 'Recheck status', 'إعادة التحقق من الحالة'),
            ),
          ),
        ),
      ],
    );
  }
}
