import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

class _RiderProfileHelpScreenState extends ConsumerState<RiderProfileHelpScreen> {
  final _name = TextEditingController();
  final _subject = TextEditingController();
  final _message = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _subject.dispose();
    _message.dispose();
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
                TextButton(onPressed: controller.load, child: const Text('Retry')),
              ]),
            ),
          RiderWorkspacePhase.ready => ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(state.profile!.name,
                    key: const Key('p9-profile-name'),
                    style: Theme.of(context).textTheme.headlineSmall),
                Text(state.profile!.email),
                TextButton(
                  onPressed: widget.onSignOut,
                  child: const Text('Sign out'),
                ),
                const SizedBox(height: 20),
                Text('Edit profile', style: Theme.of(context).textTheme.titleLarge),
                TextField(
                  key: const Key('p9-name'),
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Name'),
                  textCapitalization: TextCapitalization.words,
                ),
                ElevatedButton(
                  onPressed: state.isBusy
                      ? null
                      : () => controller.editProfile(RiderProfileEdit(name: _name.text)),
                  child: const Text('Save name'),
                ),
                const SizedBox(height: 20),
                Text('Help requests', style: Theme.of(context).textTheme.titleLarge),
                if (state.requests.isEmpty) const Text('No help requests in this session.'),
                for (final request in state.requests)
                  ListTile(
                    key: Key('p9-help-${request.id}'),
                    title: Text(request.subject),
                    subtitle: Text(request.status.name),
                    onTap: state.isBusy ? null : () => controller.openHelp(request.id),
                  ),
                if (state.selectedRequest case final request?)
                  Card(
                    child: ListTile(
                      title: Text(request.subject),
                      subtitle: Text('${request.message}\nStatus: ${request.status.name}'),
                    ),
                  ),
                const SizedBox(height: 20),
                Text('Request help', style: Theme.of(context).textTheme.titleLarge),
                TextField(
                  key: const Key('p9-subject'),
                  controller: _subject,
                  decoration: const InputDecoration(labelText: 'Subject'),
                ),
                TextField(
                  key: const Key('p9-message'),
                  controller: _message,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Message'),
                ),
                ElevatedButton(
                  onPressed: state.isBusy
                      ? null
                      : () => controller.createHelp(RiderHelpDraft(
                            subject: _subject.text,
                            message: _message.text,
                          )),
                  child: const Text('Create local help request'),
                ),
                if (state.actionError case final error?)
                  Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                const Text('Offline preview only. Changes are not sent to support.'),
              ],
            ),
        },
      ),
    );
  }
}
