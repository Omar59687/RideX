import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/canonical_driver_repository.dart';
import '../providers/canonical_driver_presentation_controller.dart';

/// Canonical reference-only panel. Its borrowed owner survives panel removal;
/// this widget never constructs a repository, delivery source, intent or token.
class CanonicalDriverReferencePanel extends ConsumerStatefulWidget {
  const CanonicalDriverReferencePanel({super.key, this.controller});

  /// Borrowed route-owned B10 controller; the panel never disposes its owner.
  final CanonicalDriverPresentationController? controller;
  @override
  ConsumerState<CanonicalDriverReferencePanel> createState() =>
      _CanonicalDriverReferencePanelState();
}

class _CanonicalDriverReferencePanelState
    extends ConsumerState<CanonicalDriverReferencePanel> {
  Timer? _clock;
  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      (widget.controller ?? ref.read(driverCanonicalPresentationProvider))
          ?.tick();
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller =
        widget.controller ?? ref.watch(driverCanonicalPresentationProvider);
    return controller == null
        ? _content(context, null)
        : AnimatedBuilder(
            animation: controller,
            builder: (context, _) => _content(context, controller),
          );
  }

  Widget _content(
    BuildContext context,
    CanonicalDriverPresentationController? controller,
  ) {
    final view = controller?.view;
    final offer = view?.offer, trip = view?.trip;
    final terminal = view?.terminalTrip;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Canonical Driver references',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(
          view?.restorationEnabled == true &&
                  view?.phase == CanonicalDriverPresentationPhase.empty
              ? 'No assigned active Trip.'
              : _message(view?.phase),
          key: const ValueKey('canonical-driver-status'),
        ),
        if (offer != null) ...[
          Text('Offer ID: ${offer.id}'),
          Text('Offer version: ${offer.version}'),
          Text('Booking ID: ${offer.bookingId}'),
          Text('Quote ID: ${offer.quoteId}'),
          Text('Vehicle ID: ${offer.vehicleId}'),
        ],
        if (trip != null) ...[
          Text('Trip ID: ${trip.id}'),
          Text('Trip version: ${trip.version}'),
          Text('Trip status: ${trip.status.backendValue}'),
          Text('Booking ID: ${trip.bookingId}'),
          Text('Quote ID: ${trip.quoteId}'),
          Text('Vehicle ID: ${trip.vehicleId}'),
        ],
        if (terminal != null) ...[
          Text('Terminal Trip ID: ${terminal.id}'),
          Text('Canonical terminal status: ${terminal.status.backendValue}'),
          const Text(
              'This Trip is not active. Payment and receipt are not verified.'),
        ],
        if (view?.restorationEnabled == true && trip != null)
          Text(view!.gpsFresh
              ? 'GPS signal is recent.'
              : 'GPS stale or unavailable. Location hidden.'),
        if (view?.recoveryRequired == true)
          const Text('Completion recovery required. No automatic retry.'),
        const Text('Fare unavailable. Route unavailable.'),
        const Text('Rider details unavailable. Vehicle details unavailable.'),
        const Text(
          'Reference preview only. Live integration acceptance is pending.',
        ),
        Wrap(
          spacing: 12,
          children: [
            FilledButton(
              onPressed: view?.canDecide == true
                  ? () => unawaited(
                        controller!
                            .decide(view!, CanonicalOfferDecision.accept),
                      )
                  : null,
              child: const Text('Accept canonical offer'),
            ),
            OutlinedButton(
              onPressed: view?.canDecide == true
                  ? () => unawaited(
                        controller!
                            .decide(view!, CanonicalOfferDecision.decline),
                      )
                  : null,
              child: const Text('Decline canonical offer'),
            ),
            OutlinedButton(
              onPressed: view?.canReconcile == true
                  ? () => unawaited(controller!.reconcile())
                  : null,
              child: const Text('Check original outcome'),
            ),
            const OutlinedButton(
              onPressed: null,
              child: Text('Completion unavailable'),
            ),
          ],
        ),
        if (view != null) Text(view.completionGate.explanation),
      ],
    );
  }
}

String _message(CanonicalDriverPresentationPhase? phase) => switch (phase) {
      null ||
      CanonicalDriverPresentationPhase.disabled =>
        'Canonical presentation is disabled.',
      CanonicalDriverPresentationPhase.missingDelivery =>
        'Delivery source unavailable.',
      CanonicalDriverPresentationPhase.disconnected =>
        'Source disconnected. References hidden.',
      CanonicalDriverPresentationPhase.loading =>
        'Verifying canonical references.',
      CanonicalDriverPresentationPhase.empty => 'No verified offer or Trip.',
      CanonicalDriverPresentationPhase.offer =>
        'Canonical offer reference verified.',
      CanonicalDriverPresentationPhase.expired =>
        'Offer expired. Actions unavailable.',
      CanonicalDriverPresentationPhase.trip =>
        'Canonical Trip reference verified.',
      CanonicalDriverPresentationPhase.terminal =>
        'Known Trip is terminal. No active Trip restored.',
      CanonicalDriverPresentationPhase.recoveryRequired =>
        'Completion outcome requires canonical recovery. Actions unavailable.',
      CanonicalDriverPresentationPhase.declined => 'Canonical offer declined.',
      CanonicalDriverPresentationPhase.rejected =>
        'Offer rejected or cancelled. No Trip assigned by this offer.',
      CanonicalDriverPresentationPhase.pending => 'Checking original decision.',
      CanonicalDriverPresentationPhase.unknown =>
        'Outcome unknown. No automatic replay.',
      CanonicalDriverPresentationPhase.stale =>
        'References stale. Actions unavailable.',
      CanonicalDriverPresentationPhase.unavailable =>
        'Canonical references unavailable.',
      CanonicalDriverPresentationPhase.unauthorized =>
        'Driver authorization unavailable. References hidden.',
    };
