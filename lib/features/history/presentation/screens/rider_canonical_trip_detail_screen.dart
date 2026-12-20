import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/cash_payment.dart';
import 'package:ridex/core/repositories/rider_canonical_trip_detail_repository.dart';
import 'package:ridex/features/history/presentation/providers/rider_canonical_trip_detail_providers.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_illustrations.dart';

class RiderCanonicalTripDetailScreen extends ConsumerWidget {
  const RiderCanonicalTripDetailScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(riderCanonicalTripDetailProvider);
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                  child: Row(
                    children: [
                      if (canPop) ...[
                        Material(
                          color: palette.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                            side: BorderSide(color: palette.line),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => context.pop(),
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
                          isArabic
                              ? 'آخر رحلة نقدية مكتملة'
                              : 'Latest completed Cash Trip',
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
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: palette.line),
                        ),
                        child: result.when(
                          skipLoadingOnRefresh: false,
                          skipLoadingOnReload: false,
                          loading: () => Column(
                            children: [
                              CircularProgressIndicator(color: palette.iris),
                              const SizedBox(height: 14),
                              Text(
                                isArabic
                                    ? 'جارٍ تحميل تفاصيل الرحلة والدفع'
                                    : 'Loading canonical Trip and payment',
                                style: TextStyle(color: palette.secondary),
                              ),
                            ],
                          ),
                          error: (error, _) => Text(
                            error is RiderTripDetailException &&
                                    error.failure ==
                                        RiderTripDetailFailure.unauthorized
                                ? (isArabic
                                    ? 'تعذر التحقق من صلاحية الدفع. سجّل الدخول بحساب الراكب.'
                                    : 'Payment access could not be verified. Sign in as the owning Rider.')
                                : (isArabic
                                    ? 'تعذر قراءة تفاصيل الدفع. لم يتم افتراض أي نتيجة للدفع.'
                                    : 'Canonical details could not be read. No payment outcome is inferred.'),
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.45,
                              color: palette.coral,
                            ),
                          ),
                          data: (detail) => detail == null
                              ? Text(
                                  isArabic
                                      ? 'معلومات الرحلة والدفع غير متاحة حالياً.'
                                      : 'Canonical Trip and payment information unavailable.',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: palette.secondary,
                                  ),
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const HeritageCashBanknoteIcon(
                                          width: 34,
                                          height: 28,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                isArabic
                                                    ? 'الرحلة: مكتملة'
                                                    : 'Trip: completed',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: palette.aqua,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                detail.amountDisplay,
                                                style: TextStyle(
                                                  fontSize: 24,
                                                  fontWeight: FontWeight.w800,
                                                  color: palette.ink,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    Divider(height: 1, color: palette.line),
                                    const SizedBox(height: 14),
                                    Text(
                                      switch (detail.payment.status) {
                                        CashPaymentStatus.cashSelected =>
                                          isArabic
                                              ? 'تم اختيار الدفع نقداً (غير مدفوع)'
                                              : 'Cash selected (unpaid)',
                                        CashPaymentStatus.paid => isArabic
                                            ? 'حالة الدفع النقدي: مدفوع'
                                            : 'Canonical Cash status: paid',
                                        CashPaymentStatus.cancelled => isArabic
                                            ? 'حالة الدفع النقدي: ملغي'
                                            : 'Canonical Cash status: cancelled',
                                      },
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: palette.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      detail.receipt ==
                                              RiderReceiptEvidence.issued
                                          ? (isArabic
                                              ? 'تم التحقق من إصدار الإيصال.'
                                              : 'Receipt issuance verified.')
                                          : (isArabic
                                              ? 'لم يتم التحقق من الإيصال بعد. هذا لا يعني فشل الدفع.'
                                              : 'Receipt unverified. This does not mean payment failed.'),
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        height: 1.4,
                                        color: palette.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 48,
                        child: TextButton(
                          onPressed: result.isLoading
                              ? null
                              : () => ref.invalidate(
                                    riderCanonicalTripDetailProvider,
                                  ),
                          style: TextButton.styleFrom(
                            backgroundColor: palette.soft,
                            foregroundColor: palette.iris,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          child: Text(
                            isArabic
                                ? 'تحديث التفاصيل'
                                : 'Refresh canonical details',
                            style: const TextStyle(fontWeight: FontWeight.w700),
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
    );
  }
}
