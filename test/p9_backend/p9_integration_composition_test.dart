import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/p9_backend/admin_contract.dart';
import 'package:ridex/features/p9_backend/supabase_driver_admin_bridge.dart';
import 'package:ridex/features/p9_backend/p9_rider_profile_help_route.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_contract.dart'
    as feature;
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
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
