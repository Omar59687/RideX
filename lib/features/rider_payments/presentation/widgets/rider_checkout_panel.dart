import 'package:flutter/material.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/features/rider_payments/models/rider_checkout_state.dart';
import 'package:ridex/features/rider_payments/models/rider_receipt_state.dart';
import 'package:ridex/features/rider_payments/presentation/widgets/rider_receipt_panel.dart';

/// Accessible, presentation-only B01 checkout status surface.
///
/// There is deliberately no payment action callback: this checkpoint cannot
/// launch a provider or dispatch a financial command. B02 owns the approved
/// provider-neutral handoff seam.
class RiderCheckoutPanel extends StatelessWidget {
  const RiderCheckoutPanel({
    super.key,
    required this.state,
    this.onRetry,
    this.receiptState,
    this.onReceiptRecheck,
  });

  final RiderCheckoutState state;
  final VoidCallback? onRetry;

  /// Absent until an independently authorized canonical receipt reader is
  /// wired. Payment status or Trip completion never implies a receipt.
  final RiderReceiptState? receiptState;
  final VoidCallback? onReceiptRecheck;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final tripTitle = isArabic ? 'الرحلة' : 'Trip';
    final paymentTitle = isArabic ? 'الدفع' : 'Payment';
    final tripMessage = switch (state.trip) {
      RiderCheckoutTripUnavailable() =>
        isArabic ? 'بيانات الرحلة غير متاحة.' : 'Trip is unavailable.',
      RiderCheckoutTripLoading() => isArabic
          ? 'جارٍ التحقق من الرحلة المعينة.'
          : 'Verifying assigned Trip.',
      RiderCheckoutTripEligible() => isArabic
          ? 'تم التحقق من أهلية الرحلة للدفع بالبطاقة.'
          : 'Assigned Trip verified for Card checkout.',
      RiderCheckoutTripIneligible() => isArabic
          ? 'هذه الرحلة غير مؤهلة للدفع بالبطاقة.'
          : 'This Trip is not eligible for Card checkout.',
      RiderCheckoutTripStale() => isArabic
          ? 'تغيّرت حالة الرحلة؛ يرجى التحقق من حالتها الحالية.'
          : 'Trip changed; verify its current status.',
      RiderCheckoutTripTerminal() => isArabic
          ? 'انتهت الرحلة. الدفع الإلكتروني غير متاح.'
          : 'Trip has ended. Checkout is unavailable.',
      RiderCheckoutTripReadError() => isArabic
          ? 'تعذر التحقق من حالة الرحلة.'
          : 'Trip status could not be verified.',
    };
    final paymentMessage = switch (state.payment) {
      RiderCheckoutPaymentUnavailable() =>
        isArabic ? 'حالة الدفع غير متاحة.' : 'Payment status unavailable.',
      RiderCheckoutPaymentLoading() => isArabic
          ? 'جارٍ تحميل حالة الدفع المعتمدة.'
          : 'Loading canonical payment status.',
      RiderCheckoutActionRequired() => isArabic
          ? 'الدفع بالبطاقة مطلوب لكنه غير متاح في هذا الإصدار.'
          : 'Card checkout is required but not available in this build.',
      RiderCheckoutPaymentPending() => isArabic
          ? 'الدفع قيد الانتظار ولم يتم تأكيده بعد.'
          : 'Payment is pending; it is not confirmed.',
      RiderCheckoutPaymentUnknown() => isArabic
          ? 'نتيجة الدفع غير معروفة. أعد التحقق من الحالة المعتمدة قبل أي إجراء.'
          : 'Payment outcome is unknown. Recheck canonical status before any action.',
      RiderCheckoutAuthorized() => isArabic
          ? 'تم التحقق من تفويض البطاقة؛ التحصيل يتم بشكل منفصل.'
          : 'Card authorization is verified; capture is separate.',
      RiderCheckoutCaptured() => isArabic
          ? 'تمت قراءة حالة التحصيل من سجل الدفع المعتمد.'
          : 'Captured status was read from the payment record.',
      RiderCheckoutPaymentFailed() =>
        isArabic ? 'فشل الدفع بالبطاقة.' : 'Card payment failed.',
      RiderCheckoutPaymentCancelled() =>
        isArabic ? 'تم إلغاء الدفع بالبطاقة.' : 'Card payment was cancelled.',
      RiderCheckoutRefundPending() =>
        isArabic ? 'الاسترداد قيد الانتظار.' : 'Refund is pending.',
      RiderCheckoutRefunded() => isArabic
          ? 'تم التحقق من حالة الاسترداد.'
          : 'Refund status is verified.',
      RiderCheckoutPaymentReadError() => isArabic
          ? 'تعذر قراءة حالة الدفع.'
          : 'Payment status could not be read.',
    };
    final canRetry = onRetry != null &&
        (state.trip is RiderCheckoutTripReadError ||
            state.trip is RiderCheckoutTripStale ||
            state.payment is RiderCheckoutPaymentReadError ||
            state.payment is RiderCheckoutPaymentUnknown);
    final isLoading = state.trip is RiderCheckoutTripLoading ||
        state.payment is RiderCheckoutPaymentLoading;
    final hasError = state.trip is RiderCheckoutTripReadError ||
        state.trip is RiderCheckoutTripStale ||
        state.payment is RiderCheckoutPaymentReadError ||
        state.payment is RiderCheckoutPaymentUnknown;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isLoading) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 16),
                ],
                Semantics(
                  liveRegion: true,
                  label: isArabic
                      ? 'حالة الرحلة. $tripMessage'
                      : 'Trip status. $tripMessage',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.route_outlined, color: colors.primary),
                    title: Text(tripTitle),
                    subtitle: Text(
                      tripMessage,
                      key: const ValueKey('rider-checkout-trip-status'),
                    ),
                  ),
                ),
                const Divider(),
                Semantics(
                  liveRegion: true,
                  label: isArabic
                      ? 'حالة الدفع. $paymentMessage'
                      : 'Payment status. $paymentMessage',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      hasError ? Icons.info_outline : Icons.payment_outlined,
                      color: hasError ? colors.error : colors.primary,
                    ),
                    title: Text(paymentTitle),
                    subtitle: Text(
                      paymentMessage,
                      key: const ValueKey('rider-checkout-payment-status'),
                    ),
                  ),
                ),
                if (receiptState != null || state.receiptCheckAttempted) ...[
                  const SizedBox(height: 12),
                  RiderReceiptPanel(
                    state: receiptState ?? state.receipt,
                    onRecheck: onReceiptRecheck,
                  ),
                ],
                if (canRetry) ...[
                  const SizedBox(height: 12),
                  AppButton(
                    key: const ValueKey('rider-checkout-retry'),
                    label:
                        isArabic ? 'إعادة التحقق من الحالة' : 'Recheck status',
                    onPressed: onRetry,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
