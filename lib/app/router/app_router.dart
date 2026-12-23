import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/app/router/route_names.dart';
import 'package:ridex/app/theme/app_motion.dart';
import 'package:ridex/core/providers/diagnostics_providers.dart';
import 'package:ridex/core/services/diagnostics/app_error_reporter.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/password_recovery_service.dart';
import 'package:ridex/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:ridex/features/auth/presentation/screens/account_blocked_screen.dart';
import 'package:ridex/features/auth/presentation/screens/admin_placeholder_screen.dart';
import 'package:ridex/features/auth/presentation/screens/profile_error_screen.dart';
import 'package:ridex/features/auth/presentation/screens/sign_in_screen.dart';
import 'package:ridex/features/auth/presentation/screens/sign_up_screen.dart';
import 'package:ridex/features/auth/presentation/screens/reset_password_screen.dart';
import 'package:ridex/features/auth/presentation/screens/verify_otp_screen.dart';
import 'package:ridex/features/auth/presentation/screens/welcome_screen.dart';
import 'package:ridex/features/booking/presentation/screens/destination_selection_screen.dart';
import 'package:ridex/features/booking/presentation/screens/fare_estimate_screen.dart';
import 'package:ridex/features/booking/presentation/screens/payment_method_screen.dart';
import 'package:ridex/features/booking/presentation/screens/booking_confirmation_screen.dart';
import 'package:ridex/features/booking/presentation/screens/canonical_ride_searching_screen.dart';
import 'package:ridex/features/booking/application/rider_booking_integration_gate.dart';
import 'package:ridex/features/booking/presentation/screens/pickup_selection_screen.dart';
import 'package:ridex/features/booking/presentation/screens/vehicle_type_selection_screen.dart';
import 'package:ridex/features/driver_application/presentation/screens/driver_application_status_screen.dart';
import 'package:ridex/features/driver_application/presentation/screens/become_driver_screen.dart';
import 'package:ridex/features/driver_finance/driver_heritage_cash_screen.dart';
import 'package:ridex/features/driver_home/presentation/screens/driver_heritage_home_screen.dart';
import 'package:ridex/features/history/presentation/screens/rider_history_runtime_screens.dart';
import 'package:ridex/features/history/presentation/screens/rider_canonical_trip_detail_screen.dart';
import 'package:ridex/features/onboarding/presentation/screens/onboarding_screen.dart';
import 'package:ridex/features/profile/presentation/screens/driver_profile_screen.dart';
import 'package:ridex/features/profile/presentation/screens/rider_profile_screen.dart';
import 'package:ridex/features/rider_payments/presentation/screens/rider_payment_status_screen.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';
import 'package:ridex/features/settings/presentation/screens/settings_screen.dart';
import 'package:ridex/features/splash/presentation/screens/splash_screen.dart';
import 'package:ridex/features/trips/presentation/screens/driver_canonical_trip_screen.dart';
import 'package:ridex/features/driver_flow/presentation/screens/driver_canonical_offer_request_screen.dart';
import 'package:ridex/features/trips/presentation/screens/canonical_rider_trip_screen.dart';
import 'package:ridex/features/driver_flow/presentation/screens/driver_trip_journey_screen.dart';
import 'package:ridex/features/p9_backend/p9_rider_profile_help_route.dart';
import 'package:ridex/features/p9_backend/p9_driver_admin_route.dart';
import 'package:ridex/features/p9_backend/p9_engagement_routes.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/admin_console/admin_account_screen.dart';
import 'package:ridex/features/admin_console/admin_audit_screen.dart';
import 'package:ridex/features/admin_console/admin_reports_screen.dart';
import 'package:ridex/features/admin_console/admin_support_screen.dart';
import 'package:ridex/features/admin_directory/admin_directory_screen.dart';
import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';
import 'package:ridex/features/admin_operations/admin_operations_screen.dart';
import 'package:ridex/features/admin_trip_finance/admin_trip_finance_screen.dart';
import 'package:ridex/features/driver_account/driver_settings_screen.dart';
import 'package:ridex/features/driver_account/driver_support_screen.dart';
import 'package:ridex/features/driver_finance/driver_earnings_screen.dart';
import 'package:ridex/features/notifications/presentation/screens/notifications_screen.dart';
import 'package:ridex/features/rider_home/presentation/screens/saved_places_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    refreshListenable: RouterRefresh(ref),
    redirect: (context, state) => redirectForSession(
      state,
      ref.read(sessionControllerProvider),
      hasVerifiedRecoveryAuthority: ref
          .read(passwordRecoveryAuthorityProvider.notifier)
          .hasValidAuthorityFor(ref.read(sessionControllerProvider)),
    ),
    routes: [
      GoRoute(
          path: '/',
          name: RouteNames.splash,
          builder: (_, __) => const SplashScreen()),
      GoRoute(
          path: '/onboarding',
          name: RouteNames.onboarding,
          builder: (_, __) => const OnboardingScreen()),
      GoRoute(
          path: '/welcome',
          name: RouteNames.welcome,
          builder: (_, __) => const WelcomeScreen()),
      GoRoute(
          path: '/sign-in',
          name: RouteNames.signIn,
          builder: (_, __) => const SignInScreen()),
      GoRoute(
          path: '/sign-up',
          name: RouteNames.signUp,
          builder: (_, __) => const SignUpScreen()),
      GoRoute(
          path: '/forgot-password',
          name: RouteNames.forgotPassword,
          builder: (_, __) => const ForgotPasswordScreen()),
      GoRoute(
        path: '/reset-password',
        builder: (_, __) => const ResetPasswordScreen(),
      ),
      GoRoute(
        path: '/verify-otp',
        name: RouteNames.verifyOtp,
        builder: (_, state) => VerifyOtpScreen(
          phone: _otpPhoneFromState(state),
        ),
      ),
      GoRoute(
          path: '/account-blocked',
          name: RouteNames.accountBlocked,
          builder: (_, __) => const AccountBlockedScreen()),
      GoRoute(
          path: '/profile-error',
          name: RouteNames.profileError,
          builder: (_, __) => const ProfileErrorScreen()),
      GoRoute(
          path: '/admin',
          name: RouteNames.admin,
          builder: (_, __) => const AdminOperationsScreen()),
      GoRoute(
        path: '/admin/operations',
        builder: (_, __) => const AdminOperationsScreen(operations: true),
      ),
      GoRoute(
          path: '/admin/manage', builder: (_, __) => const AdminManageScreen()),
      GoRoute(
        path: '/admin/riders',
        builder: (_, __) =>
            const AdminDirectoryScreen(section: AdminDirectorySection.riders),
      ),
      GoRoute(
        path: '/admin/drivers',
        builder: (_, __) =>
            const AdminDirectoryScreen(section: AdminDirectorySection.drivers),
      ),
      GoRoute(
        path: '/admin/applications',
        builder: (_, __) => const AdminDirectoryScreen(
            section: AdminDirectorySection.applications),
      ),
      GoRoute(
          path: '/admin/account',
          builder: (_, __) => const AdminAccountScreen()),
      GoRoute(
          path: '/admin/settings',
          builder: (_, __) => const AdminSettingsScreen()),
      GoRoute(
          path: '/admin/audit', builder: (_, __) => const AdminAuditScreen()),
      GoRoute(
          path: '/admin/support',
          builder: (_, __) => const AdminSupportScreen()),
      GoRoute(
        path: '/admin/support/:requestId',
        builder: (_, state) =>
            AdminSupportDetailScreen(id: state.pathParameters['requestId']!),
      ),
      GoRoute(
          path: '/admin/reports',
          builder: (_, __) => const AdminReportsScreen()),
      GoRoute(
        path: '/admin/trips',
        builder: (_, __) => const AdminTripFinanceScreen(
            section: AdminTripFinanceSection.trips),
      ),
      GoRoute(
        path: '/admin/finances',
        builder: (_, __) => const AdminTripFinanceScreen(
            section: AdminTripFinanceSection.finances),
      ),
      GoRoute(
          path: '/admin/payments',
          builder: (_, __) => const AdminPlaceholderScreen()),
      GoRoute(
        path: '/admin/driver-admin',
        name: RouteNames.adminDriverAdminWorkspace,
        builder: (_, __) =>
            const P9DriverAdminRoute(requiredRole: RideRole.admin),
      ),
      GoRoute(
        path: '/rider/notifications',
        name: RouteNames.riderEngagementNotifications,
        builder: (_, __) => const P9EngagementNotificationsRoute(
          requiredRole: RideRole.rider,
        ),
      ),
      GoRoute(
        path: '/driver/notifications',
        name: RouteNames.driverEngagementNotifications,
        builder: (_, __) => const P9EngagementNotificationsRoute(
          requiredRole: RideRole.driver,
        ),
      ),
      GoRoute(
        path: '/rider/ratings',
        name: RouteNames.riderRatingHistory,
        builder: (_, __) =>
            const P9TripRatingHistoryRoute(requiredRole: RideRole.rider),
      ),
      GoRoute(
        path: '/driver/ratings',
        name: RouteNames.driverRatingHistory,
        builder: (_, __) =>
            const P9TripRatingHistoryRoute(requiredRole: RideRole.driver),
      ),
      GoRoute(
        path: '/rider/rating/:tripId',
        name: RouteNames.p9RatingSubmission,
        builder: (_, state) => P9TripRatingSubmissionRoute(
          tripId: state.pathParameters['tripId'] ?? '',
        ),
      ),
      GoRoute(
          path: '/rider/home',
          name: RouteNames.riderHome,
          builder: (_, __) => const RiderHomeScreen()),
      GoRoute(
        path: '/rider/saved-places',
        name: RouteNames.riderSavedPlaces,
        builder: (_, __) => const SavedPlacesScreen(),
      ),
      GoRoute(
          path: '/rider/canonical-payment',
          name: RouteNames.riderCanonicalPayment,
          builder: (_, __) => const RiderCanonicalTripDetailScreen()),
      GoRoute(
        path: '/rider/payment-status/:tripId',
        name: RouteNames.riderPaymentStatus,
        builder: (_, state) => RiderPaymentStatusScreen(
          tripId: state.pathParameters['tripId'] ?? '',
        ),
      ),
      GoRoute(
          path: '/rider/pickup',
          name: RouteNames.pickup,
          builder: (_, __) => const PickupSelectionScreen()),
      GoRoute(
          path: '/rider/destination',
          name: RouteNames.destination,
          builder: (_, __) => const DestinationSelectionScreen()),
      GoRoute(
          path: '/rider/vehicle',
          name: RouteNames.vehicleType,
          builder: (_, __) => const VehicleTypeSelectionScreen()),
      GoRoute(
          path: '/rider/fare',
          name: RouteNames.fareEstimate,
          builder: (_, __) => const FareEstimateScreen()),
      GoRoute(
          path: '/rider/payment-method',
          name: RouteNames.paymentMethod,
          builder: (_, state) => PaymentMethodScreen(
                data: state.extra is PaymentMethodRouteData
                    ? state.extra! as PaymentMethodRouteData
                    : null,
              )),
      GoRoute(
          path: '/rider/confirmation',
          name: RouteNames.confirmation,
          builder: (_, state) => BookingConfirmationScreen(
              bookingRequestId: state.uri.queryParameters['booking'])),
      GoRoute(
        path: '/rider/cash-searching',
        builder: (context, state) => CanonicalRideSearchingScreen(
          bookingRequestId: state.uri.queryParameters['booking'] ?? '',
          restored: state.uri.queryParameters['restored'] == 'true',
          allowAutomaticMatching: riderCashMatchingIntegrationEnabled,
          onAssignmentVerified: (trip) => context.go(
            '/rider/canonical-trip?trip=${Uri.encodeQueryComponent(trip.tripId)}&booking=${Uri.encodeQueryComponent(trip.bookingRequestId)}',
          ),
        ),
      ),
      GoRoute(
        path: '/rider/canonical-trip',
        builder: (_, state) => CanonicalRiderTripScreen(
          tripId: state.uri.queryParameters['trip'] ?? '',
          bookingRequestId: state.uri.queryParameters['booking'] ?? '',
          restored: state.uri.queryParameters['restored'] == 'true',
        ),
      ),
      GoRoute(
          path: '/rider/profile',
          name: RouteNames.riderProfile,
          builder: (_, __) => const RiderProfileScreen()),
      GoRoute(
        path: '/rider/profile-help',
        name: RouteNames.riderProfileHelp,
        builder: (_, __) => const P9RiderProfileHelpRoute(),
      ),
      GoRoute(
        path: '/rider/become-driver',
        builder: (_, __) => const BecomeDriverScreen(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (_, __) => const NotificationsScreen(),
      ),
      GoRoute(
          path: '/driver/profile',
          name: RouteNames.driverProfile,
          builder: (_, __) => const DriverProfileScreen()),
      GoRoute(
          path: '/history',
          name: RouteNames.tripHistory,
          builder: (_, __) => const RoleAwareHistoryRoute()),
      GoRoute(
        path: '/history/:tripId',
        name: RouteNames.tripDetails,
        builder: (_, state) => RoleAwareTripDetailsRoute(
          tripId: state.pathParameters['tripId']!,
        ),
      ),
      GoRoute(
          path: '/settings',
          name: RouteNames.settings,
          builder: (_, __) => const SettingsScreen()),
      GoRoute(
          path: '/driver/home',
          name: RouteNames.driverHome,
          builder: (_, __) => const DriverHeritageHomeScreen()),
      GoRoute(
        path: '/driver/arrival',
        builder: (_, __) => const DriverTripJourneyScreen(),
      ),
      GoRoute(
        path: '/driver/trip',
        builder: (_, __) => const DriverTripJourneyScreen(),
      ),
      GoRoute(
        path: '/driver/settings',
        builder: (_, __) => const DriverSettingsScreen(),
      ),
      GoRoute(
        path: '/driver/support',
        builder: (_, state) => DriverSupportScreen(
          tripId: state.uri.queryParameters['trip'],
          paymentTopic: state.uri.queryParameters['topic'] == 'payment',
        ),
      ),
      GoRoute(
        path: '/driver/earnings',
        builder: (_, __) => const DriverEarningsScreen(),
      ),
      GoRoute(
        path: '/driver/admin',
        name: RouteNames.driverAdminWorkspace,
        builder: (_, __) =>
            const P9DriverAdminRoute(requiredRole: RideRole.driver),
      ),
      GoRoute(
          path: '/rider/driver-application',
          builder: (_, __) => const BecomeDriverScreen()),
      GoRoute(
          path: '/driver/application',
          name: RouteNames.driverApplication,
          builder: (_, __) => const DriverApplicationStatusScreen()),
      GoRoute(
          path: '/driver/request',
          name: RouteNames.driverTripRequest,
          redirect: (_, __) => '/driver/home',
          builder: (_, __) => const DriverCanonicalOfferRequestScreen()),
      GoRoute(
          path: '/driver/canonical-trip',
          name: RouteNames.driverCanonicalTrip,
          builder: (_, __) => const DriverCanonicalTripScreen()),
      GoRoute(
          path: '/driver/completed',
          builder: (_, state) => DriverHeritageCashScreen(
                tripId: state.uri.queryParameters['trip'] ?? '',
              )),
    ],
    errorBuilder: (context, state) => NavigationErrorScreen(
      error: state.error,
      errorReporter: ref.read(appErrorReporterProvider),
    ),
  );
});

class NavigationErrorScreen extends StatefulWidget {
  const NavigationErrorScreen({
    super.key,
    required this.error,
    required this.errorReporter,
  });

  final Object? error;
  final AppErrorReporter errorReporter;

  @override
  State<NavigationErrorScreen> createState() => _NavigationErrorScreenState();
}

class _NavigationErrorScreenState extends State<NavigationErrorScreen> {
  @override
  void initState() {
    super.initState();
    final error = widget.error;
    if (error != null) {
      widget.errorReporter.report(
        operation: 'opening an application route',
        error: error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "We couldn't open this page",
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Return to the previous screen and try again.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String? _otpPhoneFromState(GoRouterState state) {
  final extra = state.extra;
  if (extra is VerifyOtpExtra) return extra.phone;
  if (extra is String) return extra;
  if (extra is Map && extra['phone'] is String) {
    return extra['phone'] as String;
  }
  return state.uri.queryParameters['phone'];
}

class RouterRefresh extends ChangeNotifier {
  RouterRefresh(this.ref) {
    ref.listen(sessionControllerProvider, (_, __) => notifyListeners());
  }

  final Ref ref;
}

CustomTransitionPage<void> buildTransitionPage(
    {required LocalKey key, required Widget child}) {
  return CustomTransitionPage<void>(
    key: key,
    transitionDuration: AppMotion.standard,
    child: child,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: AppMotion.standardCurve,
        reverseCurve: AppMotion.exitCurve,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.03), end: Offset.zero)
              .animate(curved),
          child: child,
        ),
      );
    },
  );
}
