import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/presentation/providers/canonical_driver_presentation_controller.dart';
import 'package:ridex/features/driver_flow/presentation/providers/production_driver_offer_runtime_provider.dart';

/// Request surface for the exact offer discovered by the authenticated
/// session-scoped Y03 owner. IDs never enter through route parameters.
class DriverCanonicalOfferRequestScreen extends ConsumerWidget {
  const DriverCanonicalOfferRequestScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runtime = ref.watch(driverCanonicalOfferRuntimeProvider);
    final controller = runtime?.controller;
    if (controller == null) {
      return const _RequestScaffold(
        child: Center(child: Text('Offer access could not be verified.')),
      );
    }
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final view = controller.view;
        final offer = view.offer;
        final trip = view.trip;
        if (trip != null && context.mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) context.go('/driver/canonical-trip');
          });
        }
        if (offer == null ||
            view.phase != CanonicalDriverPresentationPhase.offer) {
          if ({
            CanonicalDriverPresentationPhase.expired,
            CanonicalDriverPresentationPhase.declined,
            CanonicalDriverPresentationPhase.rejected,
          }.contains(view.phase)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) context.go('/driver/home');
            });
          }
          return _RequestScaffold(
            child:
                _OfferStateMessage(phase: view.phase, controller: controller),
          );
        }
        final contextData = offer.context;
        return _RequestScaffold(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('Incoming offer',
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 20),
              if (contextData?.pickup != null)
                _RouteDetail(label: 'Pickup', value: contextData!.pickup!),
              for (var index = 0;
                  index < (contextData?.stops.length ?? 0);
                  index++)
                _RouteDetail(
                    label: 'Stop ${index + 1}',
                    value: contextData!.stops[index]),
              if (contextData?.destination != null)
                _RouteDetail(
                    label: 'Destination', value: contextData!.destination!),
              if (contextData?.fare != null)
                _RouteDetail(
                    label: 'Canonical fare', value: contextData!.fare!),
              if (contextData == null ||
                  (contextData.pickup == null &&
                      contextData.destination == null &&
                      contextData.fare == null))
                const Text('Authorized booking details are unavailable.'),
              const SizedBox(height: 20),
              Text('Offer expires at ${offer.expiresAt.toLocal()}'),
              const SizedBox(height: 8),
              Text(_phaseLabel(view.phase),
                  key: const ValueKey('canonical-offer-state')),
              if (view.phase == CanonicalDriverPresentationPhase.unknown &&
                  view.canReconcile)
                OutlinedButton(
                  onPressed: () => unawaited(controller.reconcile()),
                  child: const Text('Check original outcome'),
                ),
              if (view.phase == CanonicalDriverPresentationPhase.offer) ...[
                const SizedBox(height: 20),
                FilledButton(
                  key: const ValueKey('canonical-offer-accept'),
                  onPressed: view.canDecide
                      ? () => unawaited(controller.decide(
                          view, CanonicalOfferDecision.accept))
                      : null,
                  child: const Text('Accept offer'),
                ),
                OutlinedButton(
                  key: const ValueKey('canonical-offer-decline'),
                  onPressed: view.canDecide
                      ? () => unawaited(controller.decide(
                          view, CanonicalOfferDecision.decline))
                      : null,
                  child: const Text('Decline offer'),
                ),
              ],
              TextButton(
                onPressed: () => context.go('/driver/home'),
                child: const Text('Back to Driver Home'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RequestScaffold extends StatelessWidget {
  const _RequestScaffold({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Driver request')),
        body: SafeArea(child: child),
      );
}

class _RouteDetail extends StatelessWidget {
  const _RouteDetail({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(value),
      );
}

class _OfferStateMessage extends StatelessWidget {
  const _OfferStateMessage({required this.phase, required this.controller});
  final CanonicalDriverPresentationPhase phase;
  final CanonicalDriverPresentationController controller;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_phaseLabel(phase), textAlign: TextAlign.center),
              if (phase == CanonicalDriverPresentationPhase.unknown &&
                  controller.view.canReconcile)
                TextButton(
                  onPressed: () => unawaited(controller.reconcile()),
                  child: const Text('Check original outcome'),
                ),
              TextButton(
                onPressed: () => context.go('/driver/home'),
                child: const Text('Back to Driver Home'),
              ),
            ],
          ),
        ),
      );
}

String _phaseLabel(CanonicalDriverPresentationPhase phase) => switch (phase) {
      CanonicalDriverPresentationPhase.offer => 'Offer available',
      CanonicalDriverPresentationPhase.expired => 'This offer expired.',
      CanonicalDriverPresentationPhase.declined => 'Offer declined.',
      CanonicalDriverPresentationPhase.rejected =>
        'Offer cancelled or no longer available.',
      CanonicalDriverPresentationPhase.pending =>
        'Checking the original offer decision.',
      CanonicalDriverPresentationPhase.unknown =>
        'Decision outcome is uncertain. No mutation was replayed.',
      CanonicalDriverPresentationPhase.disconnected ||
      CanonicalDriverPresentationPhase.unavailable =>
        'Offer discovery is reconnecting. Retry when connected.',
      CanonicalDriverPresentationPhase.unauthorized =>
        'Offer access could not be verified.',
      _ => 'No actionable offer is available.',
    };
