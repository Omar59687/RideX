import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/features/auth/presentation/widgets/admin_sanitized_payment_card.dart';

import 'driver_admin_contract.dart';
import 'driver_admin_controller.dart';

/// Offline-only entry point; Yousuf owns guarded route & adapter wiring.
class DriverAdminWorkspaceScreen extends ConsumerWidget {
  const DriverAdminWorkspaceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(driverAdminControllerProvider);
    final controller = ref.read(driverAdminControllerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Driver & Admin workspace')),
      body: SafeArea(
        child: switch (state.phase) {
          DriverAdminPhase.signedOut => const Center(
              child: Text('Sign in to access this workspace.')),
          DriverAdminPhase.expired => const Center(
              child: Text('Access denied or session expired. Sign in again.')),
          DriverAdminPhase.loading => const Center(
              child: CircularProgressIndicator(
                key: Key('p9-m-loading'),
              )),
          DriverAdminPhase.error => Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Workspace unavailable.'),
                TextButton(
                    onPressed: controller.load,
                    child: const Text('Retry')),
              ]),
            ),
          DriverAdminPhase.ready => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Offline preview only — no changes are saved to the server.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                if (state.isAdmin)
                  ..._adminContent(state, controller, context)
                else
                  ..._driverContent(state, context),
                const SizedBox(height: 24),
                Text('Authorized Trips',
                    style: Theme.of(context).textTheme.titleLarge),
                if (state.trips.isEmpty)
                  const Text('No authorized Trips in this local session.'),
                for (final trip in state.trips)
                  Card(
                    child: ListTile(
                      key: Key('p9-m-trip-${trip.id}'),
                      title: Text('Trip ${trip.id}'),
                      subtitle: Text(trip.status.name),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: state.isBusy
                          ? null
                          : () => controller.openTrip(trip.id),
                    ),
                  ),
                if (state.nextTripOffset != null)
                  TextButton(
                    onPressed: state.isBusy ? null : controller.loadMoreTrips,
                    child: const Text('More Trips'),
                  ),
                if (state.selectedTrip case final selected?)
                  _TripDetail(trip: selected),
                if (state.actionError case final error?)
                  Text(error,
                      key: const Key('p9-m-action-error'),
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                if (state.actionMessage case final message?)
                  Text(message,
                      key: const Key('p9-m-action-message')),
                if (state.isBusy)
                  const LinearProgressIndicator(key: Key('p9-m-busy')),
                TextButton(
                  onPressed: state.isBusy ? null : controller.load,
                  child: const Text('Refresh local preview'),
                ),
              ],
            ),
        },
      ),
    );
  }

  List<Widget> _driverContent(
      DriverAdminController state, BuildContext context) {
    final driver = state.profile?.driver;
    final vehicle = state.profile?.vehicle;
    return [
      Text('Driver profile', style: Theme.of(context).textTheme.titleLarge),
      Card(
        child: Column(children: [
          ListTile(
            title: const Text('Name'),
            subtitle: Text(availableText(driver?.name),
                key: const Key('p9-m-driver-name')),
          ),
          ListTile(
            title: const Text('Approval status'),
            subtitle: Text(driver?.driverApprovalStatus?.label ?? 'Unavailable'),
          ),
        ]),
      ),
      Text('Vehicle information',
          style: Theme.of(context).textTheme.titleLarge),
      Card(
        child: Column(children: [
          ListTile(
              title: const Text('Make'),
              subtitle: Text(availableText(vehicle?.make))),
          ListTile(
              title: const Text('Model'),
              subtitle: Text(availableText(vehicle?.model))),
          ListTile(
              title: const Text('Plate'),
              subtitle: Text(availableText(vehicle?.plate))),
          ListTile(
              title: const Text('Color'),
              subtitle: Text(availableText(vehicle?.color))),
        ]),
      ),
    ];
  }

  List<Widget> _adminContent(
      DriverAdminController state,
      DriverAdminController controller,
      BuildContext context) {
    final pending = state.applications
        .where((a) => a.status == DriverApprovalStatus.pending).length;
    return [
      Text('Admin dashboard', style: Theme.of(context).textTheme.titleLarge),
      Text(
        'Applications on this loaded page: ${state.applications.length}; '
        'pending on loaded page: $pending',
      ),
      const SizedBox(height: 12),
      Text('Driver application review',
          style: Theme.of(context).textTheme.titleLarge),
      if (state.applications.isEmpty)
        const Text('No applications in this local session.'),
      for (final application in state.applications)
        Card(
          child: Column(children: [
            ListTile(
              key: Key('p9-m-app-${application.driver.id}'),
              title: Text(availableText(application.driver.name)),
              subtitle: Text(application.status?.label ?? 'Unavailable'),
            ),
            if (application.status == DriverApprovalStatus.pending)
              Row(children: [
                TextButton(
                  onPressed: state.isBusy
                      ? null
                      : () => controller.reviewDriver(
                          application.driver.id, DriverApprovalStatus.approved),
                  child: const Text('Approve (local)'),
                ),
                TextButton(
                  onPressed: state.isBusy
                      ? null
                      : () => controller.reviewDriver(
                          application.driver.id, DriverApprovalStatus.rejected),
                  child: const Text('Reject (local)'),
                ),
              ]),
          ]),
        ),
      if (state.nextApplicationOffset != null)
        TextButton(
          onPressed: state.isBusy ? null : controller.loadMoreApplications,
          child: const Text('More applications'),
        ),
    ];
  }
}

class _TripDetail extends StatelessWidget {
  const _TripDetail({required this.trip});
  final DriverAdminTripView trip;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('p9-m-trip-detail'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Trip detail', style: Theme.of(context).textTheme.titleLarge),
            Text('Trip ID: ${trip.id}'),
            Text('Status: ${trip.status.name}'),
            Text('Pickup: ${availableText(trip.pickup)}'),
            Text('Destination: ${availableText(trip.destination)}'),
            const SizedBox(height: 12),
            Text('Cash (read-only)',
                style: Theme.of(context).textTheme.titleMedium),
            if (trip.cash case final cash?)
              AdminSanitizedPaymentCard(
                  payment: AdminSanitizedPayment.fromCash(cash))
            else
              const Text('Cash information unavailable.'),
          ],
        ),
      ),
    );
  }
}
