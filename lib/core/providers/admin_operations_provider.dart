import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/repositories/supabase_admin_operations_reader.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/services/supabase/supabase_initialization_provenance.dart';
import 'package:ridex/features/admin_operations/admin_operations_contract.dart';
import 'repositories_providers.dart';
import 'session_providers.dart';

bool hasAdminOperationsRole(SessionState session) =>
    session.status == SessionStatus.authenticated &&
    session.role == RideRole.admin &&
    session.user?.isBlocked == false;

final adminOperationsReaderProvider =
    Provider.autoDispose<AdminOperationsReader?>((ref) {
  final session = ref.watch(sessionControllerProvider);
  if (!hasAdminOperationsRole(session)) return null;
  final client = ref.watch(supabaseClientProvider);
  final service = ref.watch(authServiceProvider);
  final provenance = ref.watch(supabaseInitializationProvenanceProvider);
  final snapshot = provenance.snapshot;
  final sdk = client?.auth.currentSession;
  if (client == null ||
      service == null ||
      sdk == null ||
      sdk.isExpired ||
      sdk.user.id != session.user?.id ||
      !service.driverLifecycle.isActive ||
      snapshot.state != SupabaseProvenanceState.trusted) {
    return null;
  }
  final epoch = service.driverLifecycle.epoch;
  var current = true;
  ref.onDispose(() => current = false);
  final subscription = service.authStateChanges().listen((_) {
    if (current &&
        (!identical(client.auth.currentSession, sdk) ||
            service.driverLifecycle.epoch != epoch)) {
      ref.invalidateSelf();
    }
  }, onError: (Object _) {
    if (current) ref.invalidateSelf();
  });
  ref.onDispose(subscription.cancel);
  return SupabaseAdminOperationsReader(
      client,
      () =>
          current &&
          identical(ref.read(sessionControllerProvider), session) &&
          identical(ref.read(supabaseClientProvider), client) &&
          identical(client.auth.currentSession, sdk) &&
          !sdk.isExpired &&
          service.driverLifecycle.isActive &&
          service.driverLifecycle.epoch == epoch &&
          provenance.snapshot.state == SupabaseProvenanceState.trusted &&
          provenance.snapshot.endpoint == snapshot.endpoint);
});
