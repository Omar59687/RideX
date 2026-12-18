import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';

import 'rider_profile_help_contract.dart';
import 'rider_workspace_controller.dart';

/// Feature-local entry point for a future guarded Rider route.
/// The default repository and session expose no account data.
class RiderProfileHelpScreen extends ConsumerStatefulWidget {
  const RiderProfileHelpScreen({super.key, this.onSignOut});

  /// Supplied by the guarded integration route; this feature never signs out
  /// a different account or redirects the application's shared router.
  final VoidCallback? onSignOut;

  @override
  ConsumerState<RiderProfileHelpScreen> createState() =>
      _RiderProfileHelpScreenState();
}

class _RiderProfileHelpScreenState
    extends ConsumerState<RiderProfileHelpScreen> {
  final _name = TextEditingController();
  final _subject = TextEditingController();
  final _message = TextEditingController();
  final _tripId = TextEditingController();
  final _paymentId = TextEditingController();
  RiderHelpCategory _category = RiderHelpCategory.other;
  RiderHelpPriority _priority = RiderHelpPriority.normal;

  @override
  void dispose() {
    _name.dispose();
    _subject.dispose();
    _message.dispose();
    _tripId.dispose();
    _paymentId.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(riderWorkspaceProvider);
    final controller = ref.read(riderWorkspaceProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile & Help')),
      body: SafeArea(
        child: switch (state.phase) {
          RiderWorkspacePhase.signedOut => const Center(
              child: Text('Sign in to view your profile and help requests.'),
            ),
          RiderWorkspacePhase.expired => const Center(
              child: Text('Your session expired. Sign in again.'),
            ),
          RiderWorkspacePhase.loading => const Center(
              child: CircularProgressIndicator(key: Key('p9-loading')),
            ),
          RiderWorkspacePhase.error => Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Profile and help are unavailable.'),
                TextButton(
                    onPressed: controller.load, child: const Text('Retry')),
              ]),
            ),
          RiderWorkspacePhase.ready => SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                Text(
                  context.l10n.howCanWeHelp,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  context.l10n.helpSubtitle,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: AppSpacing.md),
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    state.profile!.name,
                                    key: const Key('p9-profile-name'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall,
                                  ),
                                  Text(state.profile!.email),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: widget.onSignOut,
                              child: const Text('Sign out'),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text('Edit profile',
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: AppSpacing.xs),
                        TextField(
                          key: const Key('p9-name'),
                          controller: _name,
                          decoration: const InputDecoration(labelText: 'Name'),
                          textCapitalization: TextCapitalization.words,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ElevatedButton(
                          onPressed: state.isBusy
                              ? null
                              : () => controller.editProfile(
                                    RiderProfileEdit(name: _name.text),
                                  ),
                          child: const Text('Save name'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text('Help requests',
                    style: Theme.of(context).textTheme.titleLarge),
                for (final request in state.requests)
                  ListTile(
                    key: Key('p9-help-${request.id}'),
                    title: Text(request.subject),
                    subtitle: Text(
                      '${request.status.name}\n'
                      '${request.delivery == RiderHelpDelivery.persisted ? 'Saved with support' : 'Local preview only — not sent to support'}',
                    ),
                    onTap: state.isBusy
                        ? null
                        : () => controller.openHelp(request.id),
                  ),
                if (state.helpPageError case final error?) ...[
                  Text(error,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                  TextButton(
                    onPressed: state.isBusy ? null : controller.loadMoreHelp,
                    child: const Text('Retry loading more'),
                  ),
                ],
                if ((state.canLoadMore && state.helpPageError == null) ||
                    state.isLoadingMore)
                  OutlinedButton(
                    key: const Key('p9-help-load-more'),
                    onPressed:
                        state.canLoadMore ? controller.loadMoreHelp : null,
                    child: Text(state.isLoadingMore ? 'Loading…' : 'Load more'),
                  ),
                if (state.phase == RiderWorkspacePhase.ready &&
                    state.requests.isEmpty &&
                    !state.canLoadMore)
                  const Text('No help requests yet.'),
                if (state.selectedRequest case final request?)
                  Card(
                    child: ListTile(
                      title: Text(request.subject),
                      subtitle: Text(
                        '${request.message}\nStatus: ${request.status.name}\n'
                        '${request.delivery == RiderHelpDelivery.persisted ? 'Confirmed saved with support' : 'Local preview only; delivery is not confirmed'}',
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
                Text(
                  context.l10n.helpTopics,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.directions_car_outlined, size: 16),
                      label: Text(context.l10n.topicTripIssues),
                      onPressed: () => setState(
                        () => _category = RiderHelpCategory.trip,
                      ),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.payments_outlined, size: 16),
                      label: Text(context.l10n.topicPaymentsFares),
                      onPressed: () => setState(
                        () => _category = RiderHelpCategory.payment,
                      ),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.person_outline_rounded, size: 16),
                      label: Text(context.l10n.topicAccountSecurity),
                      onPressed: () => setState(
                        () => _category = RiderHelpCategory.account,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text('Request help',
                    style: Theme.of(context).textTheme.titleLarge),
                DropdownButtonFormField<RiderHelpCategory>(
                  key: const Key('p9-help-category'),
                  initialValue: _category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: RiderHelpCategory.values
                      .map((value) => DropdownMenuItem(
                            value: value,
                            child: Text(value.name),
                          ))
                      .toList(),
                  onChanged: state.isBusy
                      ? null
                      : (value) {
                          if (value != null) setState(() => _category = value);
                        },
                ),
                DropdownButtonFormField<RiderHelpPriority>(
                  key: const Key('p9-help-priority'),
                  initialValue: _priority,
                  decoration: const InputDecoration(labelText: 'Priority'),
                  items: RiderHelpPriority.values
                      .map((value) => DropdownMenuItem(
                            value: value,
                            child: Text(value.name),
                          ))
                      .toList(),
                  onChanged: state.isBusy
                      ? null
                      : (value) {
                          if (value != null) setState(() => _priority = value);
                        },
                ),
                TextField(
                  key: const Key('p9-subject'),
                  controller: _subject,
                  maxLength: 160,
                  decoration: const InputDecoration(labelText: 'Subject'),
                ),
                TextField(
                  key: const Key('p9-message'),
                  controller: _message,
                  maxLines: 3,
                  maxLength: 4000,
                  decoration: const InputDecoration(labelText: 'Message'),
                ),
                TextField(
                  key: const Key('p9-trip-id'),
                  controller: _tripId,
                  decoration:
                      const InputDecoration(labelText: 'Trip ID (optional)'),
                ),
                TextField(
                  key: const Key('p9-payment-id'),
                  controller: _paymentId,
                  decoration:
                      const InputDecoration(labelText: 'Payment ID (optional)'),
                ),
                ElevatedButton(
                  onPressed: state.isBusy
                      ? null
                      : () => controller.createHelp(RiderHelpDraft(
                            category: _category,
                            priority: _priority,
                            subject: _subject.text,
                            message: _message.text,
                            tripId: _tripId.text,
                            paymentId: _paymentId.text,
                          )),
                  child: const Text('Create local help request'),
                ),
                if (state.submissionState ==
                    RiderHelpSubmissionState.submitting)
                  const Text('Submitting this request…'),
                if (state.submissionState ==
                        RiderHelpSubmissionState.uncertain ||
                    state.submissionState ==
                        RiderHelpSubmissionState.conflict) ...[
                  const Text(
                    'This submission is not confirmed as saved with support. '
                    'Retry uses the same request and key.',
                  ),
                  OutlinedButton(
                    key: const Key('p9-help-retry'),
                    onPressed: state.isBusy ? null : controller.retryHelp,
                    child: const Text('Retry same submission'),
                  ),
                ],
                if (state.actionError case final error?)
                  Text(error,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                const Text(
                    'Offline preview only. Local requests are not sent to support.'),
              ],
              ),
            ),
        },
      ),
    );
  }
}
