import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/application/driver_cash_completion_controller.dart';

import 'driver_finance_providers.dart';
import 'driver_finance_widgets.dart';

/// A route ID locates reads. The existing gated Cash controller exclusively
/// owns preparation, journal staging and dispatch.
class DriverHeritageCashScreen extends ConsumerWidget {
  const DriverHeritageCashScreen(
      {required this.tripId, this.controller, super.key});
  final String tripId;
  final DriverCashCompletionController? controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tripRead = ref.watch(driverFinanceTripProvider(tripId));
    final trip = tripRead.isLoading ? null : tripRead.valueOrNull;
    final completed = trip?.status == DriverTripLifecycleStatus.completed;
    final receipt =
        completed ? ref.watch(driverCashReceiptProvider(tripId)) : null;
    final evidence = receipt?.isLoading == false ? receipt?.valueOrNull : null;
    final due = trip?.status == DriverTripLifecycleStatus.inProgress
        ? trip?.cashFareFils
        : null;
    final state = controller?.state;
    final palette = HeritageHomePalette.of(context);

    void recheck() {
      ref.invalidate(driverFinanceTripProvider(tripId));
      ref.invalidate(driverCashReceiptProvider(tripId));
    }

    final headline = completed
        ? driverText(context, 'Trip completed', 'اكتملت الرحلة')
        : driverText(context, 'Canonical Cash Trip', 'إنهاء الرحلة النقدية');
    final message = switch (state) {
      _ when completed => evidence != null
          ? driverText(
              context, 'Cash receipt verified', 'تم التحقق من الإيصال النقدي')
          : driverText(context, 'Cash receipt unavailable or unverified',
              'الإيصال النقدي غير متاح أو غير مؤكد'),
      DriverCashCompletionState.processing => driverText(context,
          'Checking canonical trip status…', 'جارٍ التحقق من حالة الرحلة…'),
      DriverCashCompletionState.unresolved ||
      DriverCashCompletionState.networkFailure ||
      DriverCashCompletionState.storageFailure =>
        driverText(
            context,
            'Outcome not confirmed. Recheck before taking any further action.',
            'لم تتأكد النتيجة. أعد التحقق قبل اتخاذ أي إجراء آخر.'),
      DriverCashCompletionState.completedReceiptVerified ||
      DriverCashCompletionState.completedReceiptUnverified =>
        driverText(context, 'Refresh the trip and receipt from the server.',
            'أعد قراءة الرحلة والإيصال من الخادم.'),
      _ when controller?.canComplete == true => driverText(
          context,
          'Confirm only after receiving the cash. This action completes and settles the trip.',
          'أكّد فقط بعد استلام النقد. يؤدي هذا الإجراء إلى إنهاء الرحلة وتسويتها.'),
      _ when controller == null => driverText(
          context,
          'Trip completion details are unavailable or unverified.',
          'تفاصيل إنهاء الرحلة غير متاحة أو غير مؤكدة.'),
      _ => driverText(context, 'Check completion availability.',
          'تحقق من إمكانية إنهاء الرحلة.'),
    };

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          children: [
            const Center(child: RideXHeritageWordmark(fontSize: 25)),
            const SizedBox(height: 20),
            Center(
              child: CircleAvatar(
                radius: 28,
                backgroundColor: palette.chipBg,
                foregroundColor: completed ? palette.aqua : palette.iris,
                child: Icon(completed ? Icons.check : Icons.payments_outlined),
              ),
            ),
            const SizedBox(height: 16),
            Text(headline,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Semantics(
                liveRegion: true,
                child: Text(message, textAlign: TextAlign.center)),
            const SizedBox(height: 16),
            if (tripRead.isLoading ||
                receipt?.isLoading == true ||
                state == DriverCashCompletionState.processing)
              const LinearProgressIndicator(),
            if (completed || due != null)
              DriverFinanceCard(
                child: Column(
                  children: [
                    Text(completed
                        ? driverText(context, 'Verified Cash amount',
                            'المبلغ النقدي المؤكد')
                        : driverText(context, 'Cash fare to collect',
                            'الأجرة النقدية للتحصيل')),
                    const SizedBox(height: 8),
                    Text(
                        completed
                            ? (evidence == null
                                ? '—'
                                : driverCashLabel(context, evidence.amountFils))
                            : driverCashLabel(context, due!),
                        style: Theme.of(context).textTheme.headlineMedium),
                    if (evidence != null)
                      Text(
                          '${driverText(context, 'Receipt', 'الإيصال')} ${evidence.number}'),
                  ],
                ),
              ),
            if (trip != null) ...[
              Text(driverText(context, 'Trip summary', 'ملخص الرحلة'),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              DriverFinanceCard(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(trip.pickup.displayValue,
                      style: TextStyle(color: palette.coral)),
                  Text(trip.destination.displayValue,
                      style: TextStyle(color: palette.aqua)),
                ],
              )),
            ],
            if (!completed && controller?.canComplete == true)
              _AsyncCashButton(
                label: driverText(
                    context, 'Confirm cash received', 'تأكيد استلام النقد'),
                filled: true,
                disabled: state == DriverCashCompletionState.processing,
                onPressed: () async {
                  await controller!.complete();
                  if (context.mounted) recheck();
                },
              )
            else if (!completed &&
                controller != null &&
                state == DriverCashCompletionState.unavailable)
              FilledButton(
                onPressed: controller!.prepare,
                child: Text(driverText(context, 'Check completion availability',
                    'تحقق من إمكانية الإنهاء')),
              ),
            TextButton(
              onPressed: state == DriverCashCompletionState.processing ||
                      tripRead.isLoading
                  ? null
                  : recheck,
              child: Text(driverText(context, 'Recheck trip and receipt',
                  'أعد التحقق من الرحلة والإيصال')),
            ),
            if (controller != null &&
                (state == DriverCashCompletionState.unresolved ||
                    state ==
                        DriverCashCompletionState.completedReceiptUnverified ||
                    state == DriverCashCompletionState.storageFailure ||
                    state == DriverCashCompletionState.networkFailure))
              ListenableBuilder(
                listenable: controller!.recovery,
                builder: (context, _) => _AsyncCashButton(
                  label: driverText(context, 'Reconcile pending completion',
                      'راجع الإنهاء المعلق'),
                  filled: false,
                  disabled: state == DriverCashCompletionState.processing,
                  onPressed: () async {
                    await controller!.recovery.reconcile();
                    if (context.mounted) recheck();
                  },
                ),
              ),
            TextButton(
              onPressed: trip == null
                  ? null
                  : () => context.push(Uri(
                        path: '/driver/support',
                        queryParameters: {
                          'trip': trip.tripId,
                          'topic': 'payment'
                        },
                      ).toString()),
              child: Text(driverText(context, 'Report a payment issue',
                  'الإبلاغ عن مشكلة في الدفع')),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                    onPressed: () => context.go('/driver/home'),
                    child: Text(
                        driverText(context, 'Driver Home', 'صفحة السائق'))),
                TextButton(
                    onPressed: () => context.go('/driver/earnings'),
                    child: Text(driverText(context, 'Earnings', 'الأرباح'))),
                TextButton(
                    onPressed: () => context.go('/history'),
                    child: Text(driverText(context, 'Activity', 'النشاط'))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AsyncCashButton extends StatefulWidget {
  const _AsyncCashButton({
    required this.label,
    required this.onPressed,
    required this.filled,
    this.disabled = false,
  });

  final String label;
  final Future<void> Function() onPressed;
  final bool filled;
  final bool disabled;

  @override
  State<_AsyncCashButton> createState() => _AsyncCashButtonState();
}

class _AsyncCashButtonState extends State<_AsyncCashButton> {
  bool _running = false;

  Future<void> _handle() async {
    if (_running || widget.disabled) return;
    setState(() => _running = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = _running
        ? Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Flexible(child: Text(widget.label)),
            ],
          )
        : Text(widget.label);
    final callback = _running || widget.disabled ? null : _handle;
    return widget.filled
        ? FilledButton(onPressed: callback, child: child)
        : TextButton(onPressed: callback, child: child);
  }
}
