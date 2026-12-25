import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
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

    return Scaffold(
      backgroundColor: palette.bg,
      appBar: AppBar(
        backgroundColor: palette.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: palette.ink,
        elevation: 0,
        title: Text(
          'Trip completion status',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: palette.ink,
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: verifiedCompletion
              ? _verifiedCompletionBody(context, controller, event, palette)
              : _unverifiedBody(context, controller, palette),
        ),
      ),
    );
  }

  Widget _unverifiedBody(
    BuildContext context,
    DriverCompletionHandoffController? controller,
    HeritageHomePalette palette,
  ) =>
      Column(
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
            'Trip completion details are unavailable or unverified.',
            textAlign: TextAlign.center,
            style: TextStyle(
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
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: () => _goDriverHome(context),
              child: const Text('Driver Home'),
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
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: controller!.refresh,
                child: const Text('Recheck canonical status'),
              ),
            ),
          ],
        ],
      );

  Widget _verifiedCompletionBody(
    BuildContext context,
    DriverCompletionHandoffController controller,
    DriverCompletionHandoffEvent event,
    HeritageHomePalette palette,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final paymentMessage = switch (event.paymentState) {
      DriverHandoffReadState.verified => switch (event.payment) {
          DriverHandoffCashPayment(:final status) =>
            'Cash payment status: ${status.name}.',
          DriverHandoffCardPayment(:final status) =>
            'Card payment status: ${status.name}.',
          null => 'Payment status is unverified.',
        },
      DriverHandoffReadState.loading => 'Checking payment status.',
      DriverHandoffReadState.missing ||
      DriverHandoffReadState.unknown ||
      DriverHandoffReadState.error ||
      DriverHandoffReadState.unauthorized =>
        'Payment status is unavailable or unverified.',
      DriverHandoffReadState.notChecked => 'Payment status was not checked.',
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
          'Trip completion verified.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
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
                          ? 'Receipt status is unavailable or unverified.'
                          : 'Verified receipt: ${receipt.number}',
                      key: const ValueKey('driver-receipt-evidence'),
                      style: TextStyle(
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
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: () => _goDriverHome(context),
            child: const Text('Driver Home'),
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
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: controller.canRefresh ? controller.refresh : null,
            child: const Text('Recheck canonical status'),
          ),
        ),
      ],
    );
  }
}
