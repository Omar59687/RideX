import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_completion_interaction_provider.dart';
import 'package:ridex/features/driver_flow/presentation/providers/staging_driver_trip_runtime.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_active_trip_restoration_provider.dart';
import 'package:ridex/features/driver_flow/presentation/widgets/canonical_driver_reference_panel.dart';
import 'package:ridex/features/trips/presentation/widgets/driver_cash_completion_panel.dart';
import 'package:ridex/features/driver_flow/presentation/widgets/driver_completion_handoff_panel.dart';

/// No route parameter, mock Trip, version or financial authority enters here.
/// The existing session-scoped composition discovers canonical backend context.
class DriverCanonicalTripScreen extends ConsumerStatefulWidget {
  const DriverCanonicalTripScreen({super.key});

  @override
  ConsumerState<DriverCanonicalTripScreen> createState() =>
      _DriverCanonicalTripState();
}

class _DriverCanonicalTripState extends ConsumerState<DriverCanonicalTripScreen>
    with WidgetsBindingObserver {
  StagingDriverTripRuntime? _runtime;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _runtime?.invalidate();
      ref
          .read(driverCompletionInteractionControllerProvider)
          ?.invalidateInteraction();
    } else if (mounted) {
      ref.invalidate(driverActiveTripRestorationProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _runtime?.invalidate(deferNotification: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final restoration = ref.watch(driverActiveTripRestorationProvider);
    final enabled = ref.watch(driverCashRuntimeEnabledProvider);
    final interaction = enabled
        ? ref.watch(driverCompletionInteractionControllerProvider)
        : null;
    final runtime =
        enabled ? ref.watch(stagingDriverTripRuntimeProvider) : null;
    _runtime = runtime;
    if (ModalRoute.of(context)?.isCurrent == false) {
      runtime?.invalidate(deferNotification: true);
      interaction?.invalidateInteraction(deferNotification: true);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Canonical Cash Trip')),
      body: SafeArea(
        child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Canonical active Trip restoration'),
                if (restoration != null)
                  CanonicalDriverReferencePanel(controller: restoration)
                else
                  const Text(
                    'Driver restoration authority is not configured. Check the approved backend namespace and retry.',
                  ),
                const SizedBox(height: 24),
                if (enabled && interaction != null) ...[
                  const Text('Isolated test backend'),
                  const SizedBox(height: 12),
                  const Text(
                    'Check your active Cash Trip using backend evidence. '
                    'Reconciliation only reads existing completion records. '
                    'Trip completion does not by itself prove payment or receipt issuance.',
                  ),
                  const SizedBox(height: 24),
                  if (runtime != null) _CanonicalProgression(runtime: runtime),
                  if (runtime != null)
                    _ScopedCashCompletionPanel(runtime: runtime)
                  else
                    const DriverCashCompletionPanel(),
                  const SizedBox(height: 16),
                  const DriverCompletionHandoffPanel(),
                ]
              ],
            )),
      ),
    );
  }
}

class _ScopedCashCompletionPanel extends StatelessWidget {
  const _ScopedCashCompletionPanel({required this.runtime});

  final StagingDriverTripRuntime runtime;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: runtime.progression,
        builder: (context, _) => DriverCashCompletionPanel(
          tripId: runtime.progression.trip?.id,
        ),
      );
}

class _CanonicalProgression extends StatelessWidget {
  const _CanonicalProgression({required this.runtime});
  final StagingDriverTripRuntime runtime;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: runtime.connected,
        builder: (context, connected, _) => ListenableBuilder(
          listenable: runtime.progression,
          builder: (context, _) {
            final progression = runtime.progression;
            final trip = progression.trip;
            final label = switch (progression.nextStatus) {
              DriverTripLifecycleStatus.driverArriving => 'Head to pickup',
              DriverTripLifecycleStatus.driverArrived => 'Mark arrived',
              DriverTripLifecycleStatus.inProgress => 'Start trip',
              _ => null,
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!connected)
                  const Text('Trip connection unavailable. Reopen to retry.')
                else if (progression.unverified)
                  const Text('Trip action unverified. Check the Trip status.')
                else if (trip == null)
                  const Text('No verified active Cash Trip.')
                else ...[
                  Text('Trip ID: ${trip.id}'),
                  Text('Trip status: ${trip.status.backendValue}'),
                ],
                if (label != null)
                  FilledButton(
                    onPressed:
                        progression.canAdvance ? progression.advance : null,
                    child: Text(label),
                  ),
                TextButton(
                  onPressed:
                      progression.canRefresh ? progression.refresh : null,
                  child: const Text('Check assigned Trip'),
                ),
                const Divider(),
              ],
            );
          },
        ),
      );
}
