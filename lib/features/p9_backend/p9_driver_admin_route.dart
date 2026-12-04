import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_backend/supabase_driver_admin_bridge.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_controller.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_screen.dart';

/// Route-level composition for the real Driver/Admin backend.
///
/// The repository, actor identity, and persisted mode are overridden together
/// only after the app session and Supabase session match. Keying the scope by
/// SessionState disposes feature state and pending reads on logout or actor
/// replacement.
final class P9DriverAdminRoute extends ConsumerWidget {
  const P9DriverAdminRoute({super.key, required this.requiredRole});

  final RideRole requiredRole;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionControllerProvider);
    final user = state.user;
    if (state.status != SessionStatus.authenticated ||
        user == null ||
        user.isBlocked ||
        user.role != requiredRole) {
      return Scaffold(
        appBar: AppBar(title: const Text('Driver & Admin workspace')),
        body: Center(
          child: Text('This authenticated workspace is unavailable.'),
        ),
      );
    }

    final client = ref.watch(supabaseClientProvider);
    final repository = ref.watch(p9DriverAdminRepositoryProvider);
    final session = client?.auth.currentSession;
    if (client == null ||
        repository is! SupabaseDriverAdminBridge ||
        session == null ||
        session.isExpired ||
        session.user.id != user.id ||
        client.auth.currentUser?.id != user.id) {
      return Scaffold(
        appBar: AppBar(title: const Text('Driver & Admin workspace')),
        body: Center(
          child: Text('This authenticated workspace is unavailable.'),
        ),
      );
    }

    return ProviderScope(
      key: ObjectKey(state),
      overrides: [
        driverAdminSessionProvider.overrideWith((ref) => user.id),
        driverAdminRepositoryProvider.overrideWith((ref) => repository),
        driverAdminModeProvider.overrideWith(
          (ref) => DriverAdminMode.persisted,
        ),
      ],
      child: const DriverAdminWorkspaceScreen(),
    );
  }
}
