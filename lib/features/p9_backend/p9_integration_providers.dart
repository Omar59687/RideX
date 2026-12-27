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
import 'package:ridex/features/p9_backend/supabase_notification_realtime.dart';
import 'package:ridex/features/p9_backend/supabase_rating_adapter.dart';
import 'package:ridex/features/p9_backend/supabase_engagement_notification_bridge.dart';
import 'package:ridex/features/p9_backend/supabase_trip_rating_bridge.dart';
import 'package:ridex/features/p9_backend/rider_profile_help_bridge.dart';
import 'package:ridex/features/p9_backend/supabase_rider_profile_adapter.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart'
    as engagement_notifications;
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';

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

final p9DriverAdminRepositoryProvider =
    Provider<SupabaseDriverAdminBridge?>((ref) {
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
  if (state.status != SessionStatus.authenticated ||
      state.role != RideRole.rider ||
      state.user?.isBlocked != false ||
      client == null ||
      client.auth.currentSession?.isExpired != false ||
      client.auth.currentUser?.id != state.user?.id) {
    return null;
  }
  final help = ref.watch(p9HelpRequestRepositoryProvider);
  return SupabaseRiderProfileHelpBridge(
    profile: SupabaseRiderProfileAdapter(client),
    help: help ?? const _UnavailableHelpRequestRepository(),
  );
});

final class _UnavailableHelpRequestRepository implements HelpRequestRepository {
  const _UnavailableHelpRequestRepository();

  @override
  Future<BackendHelpRequest> getRequest(String userId, String requestId) =>
      Future.error(
        const HelpRequestAdapterException(HelpRequestFailure.unavailable),
      );

  @override
  Future<HelpRequestPage> listRequests(
    String userId, {
    int limit = 20,
    HelpRequestCursor? cursor,
  }) =>
      Future.error(
        const HelpRequestAdapterException(HelpRequestFailure.unavailable),
      );

  @override
  Future<BackendHelpRequest> submitRequest(
    String userId,
    HelpRequestDraft draft,
  ) =>
      Future.error(
        const HelpRequestAdapterException(HelpRequestFailure.unavailable),
      );
}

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
    Provider<SupabaseTripRatingBridge?>((ref) {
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

final p9EngagementNotificationControllerProvider =
    Provider.autoDispose<EngagementNotificationController?>((ref) {
  final state = ref.watch(sessionControllerProvider);
  final repository = ref.watch(p9EngagementNotificationRepositoryProvider);
  if (state.status != SessionStatus.authenticated ||
      state.user?.isBlocked != false ||
      repository == null) {
    return null;
  }
  final role = switch (state.role) {
    RideRole.rider => engagement_notifications.EngagementRole.rider,
    RideRole.driver => engagement_notifications.EngagementRole.driver,
    _ => null,
  };
  if (role == null) return null;

  final client = ref.watch(supabaseClientProvider);
  final userId = state.user?.id;
  final realtime = (client != null && userId != null && userId.isNotEmpty)
      ? SupabaseNotificationRealtimeSubscription(
          client: client,
          userId: userId,
        )
      : null;

  final controller = EngagementNotificationController(
    repository: repository,
    role: role,
    totalUnreadCountLoader: repository.totalUnreadCount,
    realtimeSubscription: realtime,
  )..startRealtime();
  ref.onDispose(controller.dispose);
  return controller;
});

final p9TripRatingControllerProvider =
    Provider.autoDispose<TripRatingController?>((ref) {
  final state = ref.watch(sessionControllerProvider);
  final repository = ref.watch(p9TripRatingRepositoryProvider);
  if (state.status != SessionStatus.authenticated ||
      state.user?.isBlocked != false ||
      (state.role != RideRole.rider && state.role != RideRole.driver) ||
      repository == null) {
    return null;
  }

  final controller = TripRatingController(repository: repository);
  ref.onDispose(controller.dispose);
  return controller;
});
