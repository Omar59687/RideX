import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/supabase_admin_console.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/services/supabase/supabase_initialization_provenance.dart';
import 'package:ridex/features/admin_console/admin_console_contract.dart';

final adminConsoleGatewayProvider = Provider.autoDispose<AdminConsoleGateway?>((
  ref,
) {
  final session = ref.watch(sessionControllerProvider);
  final client = ref.watch(supabaseClientProvider);
  final service = ref.watch(authServiceProvider);
  final provenance = ref.watch(supabaseInitializationProvenanceProvider);
  final snapshot = provenance.snapshot;
  final sdk = client?.auth.currentSession;
  if (session.status != SessionStatus.authenticated ||
      session.role != RideRole.admin ||
      session.user?.isBlocked != false ||
      client == null ||
      service == null ||
      sdk == null ||
      sdk.isExpired ||
      sdk.user.id != session.user?.id ||
      !service.driverLifecycle.isActive ||
      snapshot.state != SupabaseProvenanceState.trusted) {
    return null;
  }
  final epoch = service.driverLifecycle.epoch;
  var alive = true;
  ref.onDispose(() => alive = false);
  final subscription = service.authStateChanges().listen(
    (_) {
      if (alive &&
          (!identical(client.auth.currentSession, sdk) ||
              service.driverLifecycle.epoch != epoch)) {
        ref.invalidateSelf();
      }
    },
    onError: (Object _) {
      if (alive) {
        ref.invalidateSelf();
      }
    },
  );
  ref.onDispose(subscription.cancel);
  return SupabaseAdminConsole(
    client,
    () =>
        alive &&
        identical(ref.read(sessionControllerProvider), session) &&
        identical(ref.read(supabaseClientProvider), client) &&
        identical(client.auth.currentSession, sdk) &&
        !sdk.isExpired &&
        service.driverLifecycle.isActive &&
        service.driverLifecycle.epoch == epoch &&
        provenance.snapshot.state == SupabaseProvenanceState.trusted &&
        provenance.snapshot.endpoint == snapshot.endpoint,
    sdk.user.id,
  );
});
