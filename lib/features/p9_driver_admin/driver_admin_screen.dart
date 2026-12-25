import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/features/auth/presentation/widgets/admin_sanitized_payment_card.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';

import 'driver_admin_contract.dart';
import 'driver_admin_controller.dart';

/// Driver/Admin workspace with explicit preview and persisted modes.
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
              child: Text('Sign in to access this workspace.'),
            ),
          DriverAdminPhase.expired => const Center(
              child: Text('Your session expired. Sign in again.'),
            ),
          DriverAdminPhase.unauthorized => const Center(
              child: Text('You are not authorized to access this workspace.'),
            ),
          DriverAdminPhase.loading => const Center(
              child: CircularProgressIndicator(key: Key('p9-m-loading')),
            ),
          DriverAdminPhase.error => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Workspace unavailable.'),
                  TextButton(
                    onPressed: controller.load,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          DriverAdminPhase.ready => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  key: const Key('p9-m-mode-indicator'),
                  padding: const EdgeInsets.all(10),
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Text(
                    state.effectiveMode == DriverAdminMode.persisted
                        ? 'Persisted Mode · authenticated backend data'
                        : 'Preview Mode · fake data; changes are not persisted',
                  ),
                ),
                const SizedBox(height: 16),
                if (state.isAdmin)
                  ..._adminContent(state, controller, context, ref)
                else
                  ..._driverContent(state, context),
                const SizedBox(height: 24),
                Text(
                  'Authorized Trips',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (state.trips.isEmpty)
                  Text(
                    state.effectiveMode == DriverAdminMode.preview
                        ? 'No Trips in this preview.'
                        : 'No authorized Trips available.',
                  ),
                for (final trip in state.trips)
                  Card(
                    child: ListTile(
                      key: Key('p9-m-trip-${trip.id}'),
                      title: Text('Trip ${trip.id}'),
                      subtitle: Text(trip.status.name),
                      trailing: Icon(
                        Directionality.of(context) == TextDirection.rtl
                            ? Icons.chevron_left
                            : Icons.chevron_right,
                      ),
                      onTap: state.isBusy
                          ? null
                          : () => controller.openTrip(trip.id),
                    ),
                  ),
                if (state.nextTripCursor != null)
                  TextButton(
                    onPressed: state.isBusy ? null : controller.loadMoreTrips,
                    child: const Text('More Trips'),
                  ),
                if (state.selectedTrip case final selected?)
                  _TripDetail(trip: selected),
                if (state.isAdmin) ...[
                  const SizedBox(height: 24),
                  Text(
                    'Admin Cash visibility (read-only)',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Text(
                    'Only separately authorized canonical Cash rows appear here. '
                    'Completed Trips do not prove payment.',
                  ),
                  if (state.cashPayments.isEmpty)
                    const Text('Cash information unavailable.'),
                  for (final cash in state.cashPayments)
                    AdminSanitizedPaymentCard(
                      payment: AdminSanitizedPayment.fromCash(cash.payment),
                    ),
                ],
                if (state.actionError case final error?)
                  Text(
                    error,
                    key: const Key('p9-m-action-error'),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                if (state.actionMessage case final message?)
                  Text(message, key: const Key('p9-m-action-message')),
                if (state.isBusy)
                  const LinearProgressIndicator(key: Key('p9-m-busy')),
                TextButton(
                  onPressed: state.isBusy ? null : controller.load,
                  child: Text(
                    state.effectiveMode == DriverAdminMode.preview
                        ? 'Refresh Preview'
                        : 'Refresh',
                  ),
                ),
              ],
            ),
        },
      ),
    );
  }

  List<Widget> _driverContent(
    DriverAdminController state,
    BuildContext context,
  ) {
    final driver = state.profile?.driver;
    final vehicle = state.profile?.vehicle;
    return [
      Text('Driver profile', style: Theme.of(context).textTheme.titleLarge),
      Card(
        child: Column(
          children: [
            ListTile(
              title: const Text('Name'),
              subtitle: Text(
                availableText(driver?.name),
                key: const Key('p9-m-driver-name'),
              ),
            ),
            ListTile(
              title: const Text('Approval status'),
              subtitle: Text(
                driver?.driverApprovalStatus?.label ?? 'Unavailable',
              ),
            ),
          ],
        ),
      ),
      Text(
        'Vehicle information',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      Card(
        child: Column(
          children: [
            ListTile(
              title: const Text('Make'),
              subtitle: Text(availableText(vehicle?.make)),
            ),
            ListTile(
              title: const Text('Model'),
              subtitle: Text(availableText(vehicle?.model)),
            ),
            ListTile(
              title: const Text('Plate'),
              subtitle: Text(availableText(vehicle?.plate)),
            ),
            ListTile(
              title: const Text('Color'),
              subtitle: Text(availableText(vehicle?.color)),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _adminContent(
    DriverAdminController state,
    DriverAdminController controller,
    BuildContext context,
    WidgetRef ref,
  ) {
    return [
      Text('Admin dashboard', style: Theme.of(context).textTheme.titleLarge),
      Text('Applications in loaded page: ${state.applications.length}'),
      const SizedBox(height: 12),
      Text(
        'Driver application review',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      DropdownButton<DriverApprovalStatus>(
        key: const Key('p9-m-application-filter'),
        value: state.applicationStatus,
        items: [
          for (final status in DriverApprovalStatus.values)
            DropdownMenuItem(value: status, child: Text(status.label)),
        ],
        onChanged: state.isBusy
            ? null
            : (status) {
                if (status != null) {
                  controller.setApplicationStatus(status);
                }
              },
      ),
      if (state.applications.isEmpty)
        Text(
          state.effectiveMode == DriverAdminMode.preview
              ? 'No applications in this preview.'
              : 'No applications available.',
        ),
      for (final application in state.applications)
        Card(
          child: Column(
            children: [
              ListTile(
                key: Key('p9-m-app-${application.driver.id}'),
                title: Text(availableText(application.driver.name)),
                subtitle: Text(
                  '${application.status?.label ?? 'Unavailable'} · '
                  'Version ${application.version}',
                ),
                onTap: state.isAdmin
                    ? () => _showApplicationDetails(context, ref, application)
                    : null,
              ),
              if (application.rejectionReason?.isNotEmpty == true)
                Text('Rejection reason: ${application.rejectionReason}'),
              Row(
                children: [
                  TextButton(
                    onPressed: state.isBusy
                        ? null
                        : () => controller.reviewDriver(
                              application.driver.id,
                              DriverApprovalStatus.approved,
                            ),
                    child: Text(
                      state.effectiveMode == DriverAdminMode.preview
                          ? 'Approve Preview'
                          : 'Approve',
                    ),
                  ),
                  TextButton(
                    onPressed: state.isBusy
                        ? null
                        : () => _showRejectDialog(
                              context,
                              controller,
                              application.driver.id,
                            ),
                    child: Text(
                      state.effectiveMode == DriverAdminMode.preview
                          ? 'Reject Preview'
                          : 'Reject',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      if (state.nextApplicationCursor != null)
        TextButton(
          onPressed: state.isBusy ? null : controller.loadMoreApplications,
          child: const Text('More applications'),
        ),
    ];
  }

  Future<void> _showRejectDialog(
    BuildContext context,
    DriverAdminController controller,
    String driverId,
  ) async {
    final reason = TextEditingController();
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Reject driver application'),
          content: TextField(
            key: const Key('p9-m-rejection-reason'),
            controller: reason,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Rejection reason (required)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                final valid = validateRejectionReason(reason.text);
                if (valid != null) {
                  ScaffoldMessenger.of(
                    dialogContext,
                  ).showSnackBar(SnackBar(content: Text(valid)));
                  return;
                }
                final submitted = await controller.reviewDriver(
                  driverId,
                  DriverApprovalStatus.rejected,
                  rejectionReason: reason.text,
                );
                if (!dialogContext.mounted) {
                  return;
                }
                if (submitted) {
                  Navigator.of(dialogContext).pop();
                } else if (controller.actionError case final message?) {
                  ScaffoldMessenger.of(
                    dialogContext,
                  ).showSnackBar(SnackBar(content: Text(message)));
                }
              },
              child: const Text('Confirm rejection'),
            ),
          ],
        ),
      );
    } finally {
      // showDialog completes as soon as the route is popped, before its exit
      // transition has finished rebuilding the TextField. Dispose after that
      // frame so the transition cannot attach a listener to a disposed value.
      WidgetsBinding.instance.addPostFrameCallback((_) => reason.dispose());
    }
  }

  Future<void> _showApplicationDetails(
    BuildContext context,
    WidgetRef ref,
    DriverApplicationView application,
  ) async {
    final details = application.applicationDetails;
    final vehicle = details['vehicle'] is Map
        ? (details['vehicle'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final client = ref.read(supabaseClientProvider);
    var licenseUrl = 'Unavailable';
    var registrationUrl = 'Unavailable';
    try {
      if (client != null) {
        final licenseKey = details['license_object_key'];
        final registrationKey = details['registration_object_key'];
        if (licenseKey is String) {
          licenseUrl = await client.storage
              .from('driver-applications')
              .createSignedUrl(licenseKey, 60);
        }
        if (registrationKey is String) {
          registrationUrl = await client.storage
              .from('driver-applications')
              .createSignedUrl(registrationKey, 60);
        }
      }
    } catch (_) {
      licenseUrl = registrationUrl = 'Document preview unavailable';
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Application details · ${application.driver.name}'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  'License number: ${details['driver_license_number'] ?? 'Unavailable'}'),
              Text(
                  'Vehicle: ${vehicle['make'] ?? 'Unavailable'} ${vehicle['model'] ?? ''}'),
              Text('Color: ${vehicle['color'] ?? 'Unavailable'}'),
              Text('Plate: ${vehicle['registration_plate'] ?? 'Unavailable'}'),
              Text('Category: ${vehicle['type'] ?? 'Unavailable'}'),
              const SizedBox(height: 12),
              const Text(
                  'Private document previews (links expire after 60 seconds):'),
              SelectableText('Driver license: $licenseUrl'),
              SelectableText('Vehicle registration: $registrationUrl'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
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
            Text('Version: ${trip.version}'),
            Text('Created: ${trip.createdAt.toIso8601String()}'),
            Text('Updated: ${trip.updatedAt.toIso8601String()}'),
            Text(
              'Completed: ${trip.completedAt?.toIso8601String() ?? 'Unavailable'}',
            ),
            Text(
              'Terminated: ${trip.terminatedAt?.toIso8601String() ?? 'Unavailable'}',
            ),
            const SizedBox(height: 12),
            Text(
              'Cash (read-only)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text('Cash information unavailable in Trip response.'),
          ],
        ),
      ),
    );
  }
}
