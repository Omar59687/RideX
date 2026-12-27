import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/admin_operations_provider.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/admin_operations/admin_operations_contract.dart';

const adminTripOne = 'd3300000-0000-4000-8000-000000000001';
const adminTripTwo = 'd3300000-0000-4000-8000-000000000002';

class AdminFixtureSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
    id: 'd3000000-0000-4000-8000-000000000020',
    name: 'Fixture Admin', email: 'admin@example.test', role: RideRole.admin,
  ));

  void revoke() => state = const SessionState.unauthenticated();
}

class AdminOperationsFixture implements AdminOperationsReader {
  int calls = 0;
  bool denied = false;
  bool failed = false;
  Future<AdminOperationsSnapshot>? pending;

  @override
  bool get isCurrent => true;

  @override
  Future<AdminOperationsSnapshot> read({required bool operations}) async {
    calls++;
    if (denied) throw const AdminOperationsDenied();
    if (failed) throw StateError('snapshot unavailable');
    final queued = pending;
    if (queued != null) return queued;
    return snapshot(operations);
  }

  AdminOperationsSnapshot snapshot(bool operations) {
    final now = DateTime.utc(2026, 12, 18, 12);
    final pickup = LocationPoint(latitude: 31.95, longitude: 35.93);
    final destination = LocationPoint(latitude: 31.96, longitude: 35.94);
    return AdminOperationsSnapshot(
      observedAt: now, weekStart: DateTime.utc(2026, 12, 12),
      week: const [46, 62, 54, 84, 72, 96, 88],
      counts: const {
        AdminCount.riders: 1248, AdminCount.drivers: 86, AdminCount.approved: 72,
        AdminCount.available: 24, AdminCount.reserved: 2, AdminCount.assigned: 2,
        AdminCount.offline: 44, AdminCount.online: 20, AdminCount.active: 2,
        AdminCount.completed: 0, AdminCount.pending: 4,
      },
      drivers: operations ? [
        AdminDriverPosition('d3000000-0000-4000-8000-000000000011',
            DriverAvailabilityState.available, AdminGps.fresh, pickup,
            positionUntil: now.add(const Duration(seconds: 60))),
        const AdminDriverPosition('d3000000-0000-4000-8000-000000000012',
            DriverAvailabilityState.onTrip, AdminGps.stale, null),
        const AdminDriverPosition('d3000000-0000-4000-8000-000000000013',
            DriverAvailabilityState.available, AdminGps.missing, null),
      ] : const [],
      trips: operations ? [
        AdminActiveTrip(adminTripOne, DriverTripLifecycleStatus.inProgress, pickup, destination),
        AdminActiveTrip(adminTripTwo, DriverTripLifecycleStatus.driverArriving, destination, pickup),
      ] : const [],
    );
  }

  List<Override> overrides({AdminFixtureSession? session}) => [
    sessionControllerProvider.overrideWith(() => session ?? AdminFixtureSession()),
    adminOperationsReaderProvider.overrideWithValue(this),
    mapPlatformSupportedProvider.overrideWithValue(false),
  ];
}
