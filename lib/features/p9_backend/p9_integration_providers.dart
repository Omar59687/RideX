import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/history/presentation/providers/driver_trip_history_provider.dart';
import 'package:ridex/features/p9_backend/engagement_actor_source.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';
import 'package:ridex/features/p9_backend/supabase_admin_adapter.dart';
import 'package:ridex/features/p9_backend/supabase_driver_admin_bridge.dart';
import 'package:ridex/features/p9_backend/supabase_help_request_adapter.dart';
import 'package:ridex/features/p9_backend/supabase_notification_adapter.dart';
import 'package:ridex/features/p9_backend/supabase_rating_adapter.dart';
import 'package:ridex/features/p9_backend/supabase_engagement_notification_bridge.dart';
import 'package:ridex/features/p9_backend/supabase_trip_rating_bridge.dart';
import 'package:ridex/features/p9_backend/rider_profile_help_bridge.dart';
import 'package:ridex/features/p9_backend/supabase_rider_profile_adapter.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart'
    as engagement_ratings;
import 'package:ridex/features/p9_driver_admin/driver_admin_contract.dart';

final p9HelpRequestRepositoryProvider = Provider<HelpRequestRepository?>(
  (ref) {
    final state = ref.watch(sessionControllerProvider);
    final client = ref.watch(supabaseClientProvider);
    if (state.status != SessionStatus.authenticated ||
        state.role != RideRole.rider ||
        state.user?.isBlocked != false ||
        client == null ||
        client.auth.currentSession?.isExpired != false ||
        client.auth.currentUser?.id != state.user?.id) {
      return null;
    }
    return SupabaseHelpRequestAdapter(SupabaseHelpRequestTransport(client));
  },
);

final p9DriverAdminRepositoryProvider = Provider<DriverAdminRepository?>((ref) {
  final state = ref.watch(sessionControllerProvider);
  final client = ref.watch(supabaseClientProvider);
  if (state.status != SessionStatus.authenticated ||
      (state.role != RideRole.driver && state.role != RideRole.admin) ||
      state.user?.isBlocked != false ||
      client == null ||
      client.auth.currentSession?.isExpired != false ||
      client.auth.currentUser?.id != state.user?.id) {
    return null;
  }
  final history = ref.watch(driverTripHistoryRepositoryProvider);
  final admin = SupabaseAdminAdapter(SupabaseAdminTransport(client));
  return SupabaseDriverAdminBridge(
    client: client,
    admin: admin,
    readSession: () => ref.read(sessionControllerProvider),
    driverHistory: () => history,
  );
});

/// The older offline feature contract remains unused as a persisted source.
/// This provider exists only as a typed target for an explicit route scope.
final p9RiderProfileRepositoryProvider =
    Provider<RiderProfileHelpRepository?>((ref) {
  final state = ref.watch(sessionControllerProvider);
  final client = ref.watch(supabaseClientProvider);
  final help = ref.watch(p9HelpRequestRepositoryProvider);
  if (state.status != SessionStatus.authenticated ||
      state.role != RideRole.rider ||
      state.user?.isBlocked != false ||
      client == null ||
      help == null ||
      client.auth.currentSession?.isExpired != false ||
      client.auth.currentUser?.id != state.user?.id) {
    return null;
  }
  return SupabaseRiderProfileHelpBridge(
    profile: SupabaseRiderProfileAdapter(client),
    help: help,
  );
});

final p9EngagementNotificationRepositoryProvider =
    Provider<SupabaseEngagementNotificationBridge?>((ref) {
  final state = ref.watch(sessionControllerProvider);
  final client = ref.watch(supabaseClientProvider);
  if (state.status != SessionStatus.authenticated ||
      (state.role != RideRole.rider && state.role != RideRole.driver) ||
      state.user?.isBlocked != false ||
      client == null ||
      client.auth.currentSession?.isExpired != false ||
      client.auth.currentUser?.id != state.user?.id) {
    return null;
  }
  return SupabaseEngagementNotificationBridge(
    backend: SupabaseNotificationAdapter(SupabaseNotificationTransport(client)),
    actors: SupabaseEngagementActorSource(client),
  );
});

final p9TripRatingRepositoryProvider =
    Provider<engagement_ratings.TripRatingRepository?>((ref) {
  final state = ref.watch(sessionControllerProvider);
  final client = ref.watch(supabaseClientProvider);
  if (state.status != SessionStatus.authenticated ||
      (state.role != RideRole.rider && state.role != RideRole.driver) ||
      state.user?.isBlocked != false ||
      client == null ||
      client.auth.currentSession?.isExpired != false ||
      client.auth.currentUser?.id != state.user?.id) {
    return null;
  }
  return SupabaseTripRatingBridge(
    backend: SupabaseRatingAdapter(SupabaseRatingTransport(client)),
    actors: SupabaseEngagementActorSource(client),
  );
});
