import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/supabase_driver_trip_history_repository.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/services/supabase/supabase_initialization_provenance.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';

/// The Driver reader exists only for this authenticated, trusted client/session
/// and is invalidated as soon as the SDK session or app identity changes.
final driverTripHistoryRepositoryProvider =
    Provider.autoDispose<DriverTripHistoryReader?>((ref) {
  final appSession = ref.watch(sessionControllerProvider);
  final client = ref.watch(supabaseClientProvider);
  final provenance = ref.watch(supabaseInitializationProvenanceProvider);
  final snapshot = provenance.snapshot;
  final driver = appSession.user;
  final sdkSession = client?.auth.currentSession;
  if (appSession.status != SessionStatus.authenticated ||
      appSession.role != RideRole.driver ||
      driver?.isBlocked != false ||
      client == null ||
      sdkSession == null ||
      sdkSession.isExpired ||
      sdkSession.user.id != driver?.id ||
      snapshot.state != SupabaseProvenanceState.trusted) {
    return null;
  }

  final driverId = driver!.id;
  var disposed = false;
  ref.onDispose(() => disposed = true);
  bool hasMatchingSession() {
    final current = client.auth.currentSession;
    return current != null &&
        !current.isExpired &&
        current.user.id.toLowerCase() == driverId.toLowerCase();
  }

  final subscription = client.auth.onAuthStateChange.listen((_) {
    if (!hasMatchingSession()) {
      ref.invalidateSelf();
    }
  });
  ref.onDispose(subscription.cancel);
  bool isCurrent() =>
      !disposed &&
      identical(ref.read(sessionControllerProvider), appSession) &&
      identical(ref.read(supabaseClientProvider), client) &&
      hasMatchingSession() &&
      provenance.snapshot.state == SupabaseProvenanceState.trusted &&
      provenance.snapshot.endpoint == snapshot.endpoint;

  return SupabaseDriverTripHistoryRepository(
    client: client,
    driverId: driverId,
    readSession: () => ref.read(sessionControllerProvider),
    isCurrent: isCurrent,
  );
});
