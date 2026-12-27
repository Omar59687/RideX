import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_rider/heritage_help_support_screen.dart';
import 'package:ridex/features/p9_rider/rider_workspace_controller.dart';

/// Authenticated composition for the Rider Help & Support screen (Option A).
/// Route guards prevent other roles; this scope rechecks the live app session.
final class P9RiderProfileHelpRoute extends ConsumerWidget {
  const P9RiderProfileHelpRoute({super.key, this.initialTripId});

  final String? initialTripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    final repository = ref.watch(p9RiderProfileRepositoryProvider);
    final user = session.user;
    if (session.status != SessionStatus.authenticated ||
        user == null ||
        repository == null) {
      return const Scaffold(
        body: SafeArea(
          child: Center(
            child: Text(
                'Help & support is unavailable without an active Rider session.'),
          ),
        ),
      );
    }

    return ProviderScope(
      // Replacing SessionState recreates this scope and clears feature-local
      // caches and pending state after logout or account replacement.
      key: ObjectKey(session),
      overrides: [
        riderWorkspaceSessionProvider.overrideWithValue(user.id),
        riderProfileHelpRepositoryProvider.overrideWithValue(repository),
      ],
      child: HeritageHelpSupportScreen(initialTripId: initialTripId),
    );
  }
}
