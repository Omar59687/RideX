import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';

import 'driver_admin_contract.dart';

/// Deterministic in-memory fixture, not a persistent or production adapter.
/// Construct a fresh instance per test/demo session.
final class FakeDriverAdminRepository implements DriverAdminRepository {
  FakeDriverAdminRepository({
    required Iterable<AppUser> actors,
    Map<String, DriverVehicle> vehicles = const {},
    Iterable<DriverAdminTripView> trips = const [],
  })  : _actors = {for (final actor in actors) actor.id: actor},
        _vehicles = Map.of(vehicles),
        _trips = {for (final trip in trips) trip.id: trip};

  final Map<String, AppUser> _actors;
  final Map<String, DriverVehicle> _vehicles;
  final Map<String, DriverAdminTripView> _trips;

  /// Set to unauthorized / expired / unavailable to exercise failure paths.
  final Map<String, DriverAdminFailure> actorFailures = {};
  DriverAdminFailure? nextDecisionFailure;

  DriverAdminDenied<T>? _authorize<T>(String id, {RideRole? requiredRole}) {
    final injected = actorFailures[id];
    if (injected != null) return DriverAdminDenied<T>(injected);
    final user = _actors[id];
    if (user == null || !isAllowedDriverAdminActor(user, id)) {
      return const DriverAdminDenied(DriverAdminFailure.unauthorized);
    }
    if (requiredRole != null && user.role != requiredRole) {
      return const DriverAdminDenied(DriverAdminFailure.unauthorized);
    }
    return null;
  }

  DriverAdminResult<DriverAdminPage<T>> _page<T>(
    List<T> entries, int offset, int limit) {
    if (offset < 0 || limit < 1 || limit > 20) {
      return const DriverAdminDenied(DriverAdminFailure.unavailable);
    }
    final start = offset < entries.length ? offset : entries.length;
    final end = start + limit < entries.length ? start + limit : entries.length;
    return DriverAdminSuccess(DriverAdminPage<T>(
      items: entries.sublist(start, end),
      nextOffset: end < entries.length ? end : null,
    ));
  }

  @override
  Future<DriverAdminResult<AppUser>> readActor(String actorId) async {
    final denied = _authorize<AppUser>(actorId);
    if (denied != null) return denied;
    return DriverAdminSuccess(_actors[actorId]!);
  }

  @override
  Future<DriverAdminResult<DriverProfileView>> readDriverProfile(
      String driverId) async {
    final denied = _authorize<DriverProfileView>(driverId,
        requiredRole: RideRole.driver);
    if (denied != null) return denied;
    return DriverAdminSuccess(DriverProfileView(
      driver: _actors[driverId]!,
      vehicle: _vehicles[driverId],
    ));
  }

  @override
  Future<DriverAdminResult<DriverAdminPage<DriverApplicationView>>>
      readApplications(String adminId,
          {required int offset, required int limit}) async {
    final denied = _authorize<DriverAdminPage<DriverApplicationView>>(
      adminId, requiredRole: RideRole.admin);
    if (denied != null) return denied;
    final drivers = _actors.values
        .where((actor) => actor.role == RideRole.driver)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return _page(drivers.map(DriverApplicationView.new).toList(), offset, limit);
  }

  @override
  Future<DriverAdminResult<DriverApplicationView>> reviewApplication(
    String adminId, String driverId, DriverApprovalStatus decision) async {
    final denied = _authorize<DriverApplicationView>(
      adminId, requiredRole: RideRole.admin);
    if (denied != null) return denied;
    if (nextDecisionFailure case final failure?) {
      nextDecisionFailure = null;
      return DriverAdminDenied(failure);
    }
    final previous = _actors[driverId];
    if (previous == null || previous.role != RideRole.driver) {
      return const DriverAdminDenied(DriverAdminFailure.notFound);
    }
    if (previous.isBlocked ||
        previous.driverApprovalStatus != DriverApprovalStatus.pending ||
        decision == DriverApprovalStatus.pending) {
      return const DriverAdminDenied(DriverAdminFailure.conflict);
    }
    final updated = AppUser(
      id: previous.id,
      name: previous.name,
      email: previous.email,
      role: previous.role,
      isBlocked: previous.isBlocked,
      driverApprovalStatus: decision,
      avatarUrl: previous.avatarUrl,
    );
    _actors[driverId] = updated;
    return DriverAdminSuccess(DriverApplicationView(updated));
  }

  @override
  Future<DriverAdminResult<DriverAdminPage<DriverAdminTripView>>> readTrips(
    String actorId, {required int offset, required int limit}) async {
    final denied = _authorize<DriverAdminPage<DriverAdminTripView>>(actorId);
    if (denied != null) return denied;
    final actor = _actors[actorId]!;
    final authorized = _trips.values
        .where((trip) => actor.role == RideRole.admin || trip.driverId == actorId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return _page(authorized, offset, limit);
  }

  @override
  Future<DriverAdminResult<DriverAdminTripView>> readTrip(
      String actorId, String tripId) async {
    final denied = _authorize<DriverAdminTripView>(actorId);
    if (denied != null) return denied;
    final trip = _trips[tripId];
    if (trip == null) {
      return const DriverAdminDenied(DriverAdminFailure.notFound);
    }
    final actor = _actors[actorId]!;
    if (actor.role != RideRole.admin && trip.driverId != actorId) {
      return const DriverAdminDenied(DriverAdminFailure.unauthorized);
    }
    return DriverAdminSuccess(trip);
  }
}
