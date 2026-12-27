import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/rider_payments/presentation/providers/rider_checkout_controller_provider.dart';
import 'package:ridex/features/rider_payments/presentation/widgets/rider_checkout_panel.dart';

/// Read-only payment/receipt presentation for an untrusted Trip locator.
/// The authenticated feature reader must verify ownership before any detail is
/// displayed. This screen has no financial action or callback surface.
class RiderPaymentStatusScreen extends ConsumerStatefulWidget {
  const RiderPaymentStatusScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<RiderPaymentStatusScreen> createState() =>
      _RiderPaymentStatusScreenState();
}

class _RiderPaymentStatusScreenState
    extends ConsumerState<RiderPaymentStatusScreen> {
  bool _initialReadScheduled = false;

  void _scheduleRead() {
    if (_initialReadScheduled) return;
    _initialReadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref
            .read(riderCheckoutControllerProvider)
            .refresh(tripId: widget.tripId);
      }
    });
  }

  @override
  void didUpdateWidget(covariant RiderPaymentStatusScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId) {
      _initialReadScheduled = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    _scheduleRead();
    final controller = ref.watch(riderCheckoutControllerProvider);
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
                          isArabic ? 'حالة الدفع' : 'Payment status',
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
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                    child: RiderCheckoutPanel(
                      state: controller.state,
                      receiptState: controller.state.receipt,
                      onRetry: controller.retry,
                    ),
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
