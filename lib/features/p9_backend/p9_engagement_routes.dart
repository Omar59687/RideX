import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
import 'package:ridex/features/p9_engagement/trip_rating_history_screen.dart';
import 'package:ridex/features/p9_engagement/trip_rating_submission_screen.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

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
      return _EngagementUnavailableScreen(role: requiredRole);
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
      return _EngagementUnavailableScreen(role: requiredRole);
    }
    return TripRatingHistoryScreen(
      key: ObjectKey(state),
      controller: controller,
      isDriverView: requiredRole == RideRole.driver,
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
      return const _EngagementUnavailableScreen(role: RideRole.rider);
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
  const _EngagementUnavailableScreen({this.role});

  final RideRole? role;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final homeRoute = switch (role) {
      RideRole.driver => '/driver/home',
      RideRole.admin => '/admin',
      RideRole.rider || null => '/rider/home',
    };

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: palette.line),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: palette.soft,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.lock_outline_rounded,
                        size: 30,
                        color: palette.iris,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isArabic
                          ? 'هذه الميزة غير متاحة حالياً.'
                          : 'This authenticated feature is unavailable.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isArabic
                          ? 'تحقق من تسجيل دخولك أو أعد المحاولة لاحقاً.'
                          : 'Please verify your session or try again later.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: palette.secondary,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        key: const Key('p9-unavailable-back-button'),
                        onPressed: () {
                          if (Navigator.of(context).canPop()) {
                            Navigator.of(context).pop();
                          } else if (GoRouter.maybeOf(context) != null) {
                            context.go(homeRoute);
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: HeritageHomePalette.light.iris,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          isArabic ? 'العودة للرئيسية' : 'Back to Home',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
