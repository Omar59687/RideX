import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
import 'package:ridex/features/p9_engagement/trip_rating_history_screen.dart';
import 'package:ridex/features/p9_engagement/trip_rating_submission_screen.dart';

final class P9EngagementNotificationsRoute extends ConsumerWidget {
  const P9EngagementNotificationsRoute({
    super.key,
    required this.requiredRole,
  });

  final RideRole requiredRole;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionControllerProvider);
    final controller = ref.watch(p9EngagementNotificationControllerProvider);
    if (!_sessionMatches(state, requiredRole) || controller == null) {
      return const _EngagementUnavailableScreen();
    }
    return EngagementNotificationsScreen(
      key: ObjectKey(state),
      controller: controller,
    );
  }
}

final class P9TripRatingHistoryRoute extends ConsumerWidget {
  const P9TripRatingHistoryRoute({
    super.key,
    required this.requiredRole,
  });

  final RideRole requiredRole;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionControllerProvider);
    final controller = ref.watch(p9TripRatingControllerProvider);
    if (!_sessionMatches(state, requiredRole) || controller == null) {
      return const _EngagementUnavailableScreen();
    }
    return TripRatingHistoryScreen(
      key: ObjectKey(state),
      controller: controller,
    );
  }
}

final class P9TripRatingSubmissionRoute extends ConsumerWidget {
  const P9TripRatingSubmissionRoute({
    super.key,
    required this.tripId,
  });

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionControllerProvider);
    final controller = ref.watch(p9TripRatingControllerProvider);
    if (!_sessionMatches(state, RideRole.rider) ||
        controller == null ||
        tripId.trim().isEmpty) {
      return const _EngagementUnavailableScreen();
    }
    return TripRatingSubmissionScreen(
      key: ValueKey('${state.user!.id}:$tripId'),
      controller: controller,
      tripId: tripId,
    );
  }
}

bool _sessionMatches(
  SessionState state,
  RideRole role,
) {
  final user = state.user;
  return state.status == SessionStatus.authenticated &&
      user != null &&
      user.isBlocked == false &&
      user.role == role;
}

final class _EngagementUnavailableScreen extends StatelessWidget {
  const _EngagementUnavailableScreen();

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Text('This authenticated feature is unavailable.'),
        ),
      );
}
