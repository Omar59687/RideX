import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/p9_backend/admin_contract.dart';
import 'package:ridex/features/p9_backend/p9_driver_admin_route.dart';
import 'package:ridex/features/p9_backend/supabase_driver_admin_bridge.dart';
import 'package:ridex/features/p9_backend/p9_rider_profile_help_route.dart';
import 'package:ridex/features/p9_backend/p9_engagement_routes.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_contract.dart'
    as feature;
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  for (final entry in <(String, RideRole)>[
    ('/rider/notifications', RideRole.rider),
    ('/rider/ratings', RideRole.rider),
    ('/rider/rating/test-trip', RideRole.rider),
    ('/driver/notifications', RideRole.driver),
    ('/driver/ratings', RideRole.driver),
  ]) {
    final (location, role) = entry;
    test('P9 engagement route $location is restricted to $role', () {
      expect(
        redirectForLocation(location, const SessionState.unauthenticated()),
        '/sign-in',
      );
      final allowed = SessionState.fromUser(_user(role.name, role));
      expect(redirectForLocation(location, allowed), isNull);
      final otherRole =
          role == RideRole.rider ? RideRole.driver : RideRole.rider;
      expect(
        redirectForLocation(
            location, SessionState.fromUser(_user('other', otherRole))),
        role == RideRole.rider ? '/driver/home' : '/rider/home',
      );
    });
  }

  test('legacy Phase 8 engagement paths retain their existing route policy',
      () {
    final rider = SessionState.fromUser(_user('rider', RideRole.rider));
    // Heritage exposes a shared notifications route to the signed-in role.
    expect(redirectForLocation('/notifications', rider), isNull);
    expect(redirectForLocation('/rider/searching', rider), '/rider/home');
    expect(redirectForLocation('/rider/trip', rider), '/rider/home');
    final driver = SessionState.fromUser(_user('driver', RideRole.driver));
    expect(redirectForLocation('/driver/arrival', driver), isNull);
    expect(redirectForLocation('/driver/trip', driver), isNull);
    expect(redirectForLocation('/rider/rating', rider), '/rider/home');
  });

  testWidgets('P9 notification route fails closed without Supabase config',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(
          () => _TestSession(_user('rider', RideRole.rider)),
        ),
        supabaseClientProvider.overrideWithValue(null),
      ],
      child: const MaterialApp(
        home: P9EngagementNotificationsRoute(requiredRole: RideRole.rider),
      ),
    ));
    expect(find.text('This authenticated feature is unavailable.'),
        findsOneWidget);
  });

  testWidgets('P9 rating history route fails closed without Supabase config',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(
          () => _TestSession(_user('driver', RideRole.driver)),
        ),
        supabaseClientProvider.overrideWithValue(null),
      ],
      child: const MaterialApp(
        home: P9TripRatingHistoryRoute(requiredRole: RideRole.driver),
      ),
    ));
    expect(find.text('This authenticated feature is unavailable.'),
        findsOneWidget);
  });

  test('new Rider route is protected by the shared Rider route guard', () {
    expect(
      redirectForLocation(
        '/rider/profile-help',
        const SessionState.unauthenticated(),
      ),
      '/sign-in',
    );
    expect(
      redirectForLocation(
        '/rider/profile-help',
        SessionState.fromUser(_user('driver', RideRole.driver)),
      ),
      '/driver/home',
    );
    expect(const P9RiderProfileHelpRoute(), isA<P9RiderProfileHelpRoute>());
  });

  for (final role in [RideRole.driver, RideRole.admin]) {
    final route =
        role == RideRole.driver ? '/driver/admin' : '/admin/driver-admin';
    test('the $role Driver/Admin route is role-scoped', () {
      expect(
        redirectForLocation(route, const SessionState.unauthenticated()),
        '/sign-in',
      );
      expect(
          redirectForLocation(
              route,
              SessionState.fromUser(_user(
                'rider',
                RideRole.rider,
              ))),
          '/rider/home');
      expect(
          redirectForLocation(
              route,
              SessionState.fromUser(_user(
                role == RideRole.driver ? 'admin' : 'driver',
                role == RideRole.driver ? RideRole.admin : RideRole.driver,
              ))),
          role == RideRole.driver ? '/admin' : '/driver/home');
      expect(
          redirectForLocation(
              route,
              SessionState.fromUser(_user(
                role.name,
                role,
              ))),
          isNull);
    });

    testWidgets('$role persisted route fails closed without Supabase config',
        (tester) async {
      final actor = _user(role.name, role);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(
            () => _TestSession(actor),
          ),
          supabaseClientProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          home: P9DriverAdminRoute(requiredRole: role),
        ),
      ));
      expect(
        find.text('This authenticated workspace is unavailable.'),
        findsOneWidget,
      );
      expect(find.textContaining('Persisted Mode'), findsNothing);
    });

    testWidgets('$role route is registered in the production GoRouter',
        (tester) async {
      final container = ProviderContainer(overrides: [
        sessionControllerProvider.overrideWith(
          () => _TestSession(_user(role.name, role)),
        ),
        supabaseClientProvider.overrideWithValue(null),
      ]);
      addTearDown(container.dispose);
      final router = container.read(appRouterProvider);
      addTearDown(router.dispose);
      router.go(route);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();
      expect(
        find.text('This authenticated workspace is unavailable.'),
        findsOneWidget,
      );
    });
  }

  test('Driver/Admin bridge fails closed without an authenticated session',
      () async {
    final client = SupabaseClient(
      'https://ridex.invalid',
      'test-anon-key',
    );
    addTearDown(client.dispose);
    final bridge = SupabaseDriverAdminBridge(
      client: client,
      admin: _Admin(),
      readSession: () => const SessionState.unauthenticated(),
      driverHistory: () => null,
    );
    final result = await bridge.readActor(
      '2a000000-0000-4000-8000-000000000001',
    );
    expect(result, isA<feature.DriverAdminDenied<AppUser>>());
  });
}

final class _TestSession extends SessionController {
  _TestSession(this.actor);

  final AppUser actor;

  @override
  SessionState build() => SessionState.fromUser(actor);
}

AppUser _user(String id, RideRole role) => AppUser(
      id: id,
      name: 'Test User',
      email: 'test@example.test',
      role: role,
      driverApprovalStatus:
          role == RideRole.driver ? DriverApprovalStatus.approved : null,
    );

final class _Admin implements AdminBackend {
  @override
  Future<AdminPage<AdminDriverApplication>> listApplications(String adminId,
          {String status = 'pending', int limit = 20, AdminCursor? cursor}) =>
      throw UnimplementedError();
  @override
  Future<AdminDriverApplication> getApplication(
          String adminId, String driverId) =>
      throw UnimplementedError();
  @override
  Future<AdminDriverApplication> decideApplication(
          String adminId, String driverId, int expectedVersion, String decision,
          {String? rejectionReason}) =>
      throw UnimplementedError();
  @override
  Future<AdminPage<AdminTripRecord>> listTrips(String adminId,
          {int limit = 20, AdminCursor? cursor}) =>
      throw UnimplementedError();
  @override
  Future<AdminTripRecord> getTrip(String adminId, String tripId) =>
      throw UnimplementedError();
  @override
  Future<List<AdminCashPayment>> listCashPayments(String adminId) =>
      throw UnimplementedError();
}
