import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';

import 'driver_admin_contract.dart';

/// In-memory fixture only. Seeded values are not persisted or server evidence.
final class FakeDriverAdminRepository
    implements DriverAdminRepository, PreviewDriverAdminRepository {
  FakeDriverAdminRepository({
    required Iterable<AppUser> actors,
    Map<String, DriverVehicle> vehicles = const {},
    Iterable<DriverAdminTripView> trips = const [],
    Iterable<DriverAdminCashView> cashPayments = const [],
    Map<String, DateTime> applicationCreatedAt = const {},
  })  : _vehicles = Map.of(vehicles),
        _trips = {for (final trip in trips) trip.id: trip},
        _cashPayments = List.unmodifiable(cashPayments) {
    final source = actors.toList();
    for (var i = 0; i < source.length; i++) {
      final actor = source[i];
      _actors[actor.id] = actor;
      if (actor.role == RideRole.driver) {
        final created = (applicationCreatedAt[actor.id] ??
                DateTime.utc(2026, 12, 3).subtract(Duration(minutes: i)))
            .toUtc();
        _applications[actor.id] = DriverApplicationView(
          driver: actor,
          createdAt: created,
          updatedAt: created,
          version: 1,
        );
      }
    }
  }

  final Map<String, AppUser> _actors = {};
  final Map<String, DriverApplicationView> _applications = {};
  final Map<String, DriverVehicle> _vehicles;
  final Map<String, DriverAdminTripView> _trips;
  final List<DriverAdminCashView> _cashPayments;

  /// Deterministically inject the typed failures for offline QA.
  final Map<String, DriverAdminFailure> actorFailures = {};
  DriverAdminFailure? nextDecisionFailure;

  DriverAdminDenied<T>? _authorize<T>(String id, {RideRole? requiredRole}) {
    final injected = actorFailures[id];
    if (injected != null) return DriverAdminDenied<T>(injected);
    final actor = _actors[id];
    if (actor == null ||
        !isAllowedDriverAdminActor(actor, id) ||
        (requiredRole != null && actor.role != requiredRole)) {
      return const DriverAdminDenied(DriverAdminFailure.unauthorized);
    }
    return null;
  }

  DriverAdminResult<DriverAdminPage<T>> _page<T>(
    List<T> sorted,
    int limit,
    DriverAdminCursor? cursor,
    DateTime Function(T) createdAt,
    String Function(T) identity,
  ) {
    if (limit < 1 || limit > 20) {
      return const DriverAdminDenied(DriverAdminFailure.validation);
    }
    final filtered = cursor == null
        ? sorted
        : sorted.where((value) {
            final created = createdAt(value);
            return created.isBefore(cursor.createdAt) ||
                (created.isAtSameMomentAs(cursor.createdAt) &&
                    identity(value).compareTo(cursor.id) < 0);
          }).toList();
    final count = filtered.length < limit ? filtered.length : limit;
    final rows = filtered.take(count).toList(growable: false);
    final last = rows.isEmpty ? null : rows.last;
    return DriverAdminSuccess(
      DriverAdminPage<T>(
        items: rows,
        nextCursor: last != null && filtered.length > count
            ? DriverAdminCursor(createdAt: createdAt(last), id: identity(last))
            : null,
      ),
    );
  }

  int _compareByCreatedAt(
    DateTime aDate,
    String aId,
    DateTime bDate,
    String bId,
  ) {
    final date = bDate.compareTo(aDate);
    return date != 0 ? date : bId.compareTo(aId);
  }

  @override
  Future<DriverAdminResult<AppUser>> readActor(String actorId) async {
    final denied = _authorize<AppUser>(actorId);
    return denied ?? DriverAdminSuccess(_actors[actorId]!);
  }

  @override
  Future<DriverAdminResult<DriverProfileView>> readDriverProfile(
    String driverId,
  ) async {
    final denied = _authorize<DriverProfileView>(
      driverId,
      requiredRole: RideRole.driver,
    );
    if (denied != null) return denied;
    return DriverAdminSuccess(
      DriverProfileView(
        driver: _actors[driverId]!,
        vehicle: _vehicles[driverId],
      ),
    );
  }

  @override
  Future<DriverAdminResult<DriverAdminPage<DriverApplicationView>>>
      readApplications(
    String adminId, {
    required DriverApprovalStatus status,
    required int limit,
    DriverAdminCursor? cursor,
  }) async {
    final denied = _authorize<DriverAdminPage<DriverApplicationView>>(
      adminId,
      requiredRole: RideRole.admin,
    );
    if (denied != null) return denied;
    final list = _applications.values.where((a) => a.status == status).toList()
      ..sort(
        (a, b) => _compareByCreatedAt(
          a.createdAt,
          a.driver.id,
          b.createdAt,
          b.driver.id,
        ),
      );
    return _page(list, limit, cursor, (a) => a.createdAt, (a) => a.driver.id);
  }

  @override
  Future<DriverAdminResult<DriverApplicationView>> reviewApplication(
    String adminId,
    String driverId,
    int expectedVersion,
    DriverApprovalStatus decision, {
    String? rejectionReason,
  }) async {
    final denied = _authorize<DriverApplicationView>(
      adminId,
      requiredRole: RideRole.admin,
    );
    if (denied != null) return denied;
    if (nextDecisionFailure case final failure?) {
      nextDecisionFailure = null;
      return DriverAdminDenied(failure);
    }
    if (expectedVersion < 1 ||
        decision == DriverApprovalStatus.pending ||
        (decision == DriverApprovalStatus.rejected &&
            validateRejectionReason(rejectionReason) != null) ||
        (decision == DriverApprovalStatus.approved &&
            rejectionReason?.trim().isNotEmpty == true)) {
      return const DriverAdminDenied(DriverAdminFailure.validation);
    }
    final old = _applications[driverId];
    if (old == null) {
      return const DriverAdminDenied(DriverAdminFailure.notFound);
    }
    if (old.driver.isBlocked) {
      return const DriverAdminDenied(DriverAdminFailure.unauthorized);
    }
    if (old.version != expectedVersion) {
      return const DriverAdminDenied(DriverAdminFailure.stale);
    }
    final previous = old.driver;
    final updatedUser = AppUser(
      id: previous.id,
      name: previous.name,
      email: previous.email,
      role: previous.role,
      isBlocked: previous.isBlocked,
      driverApprovalStatus: decision,
      avatarUrl: previous.avatarUrl,
    );
    final updated = DriverApplicationView(
      driver: updatedUser,
      version: old.version + 1,
      createdAt: old.createdAt,
      updatedAt: old.updatedAt.add(const Duration(microseconds: 1)),
      rejectionReason: decision == DriverApprovalStatus.rejected
          ? rejectionReason!.trim()
          : null,
    );
    _applications[driverId] = updated;
    _actors[driverId] = updatedUser;
    return DriverAdminSuccess(updated);
  }

  @override
  Future<DriverAdminResult<DriverAdminPage<DriverAdminTripView>>> readTrips(
    String actorId, {
    required int limit,
    DriverAdminCursor? cursor,
  }) async {
    final denied = _authorize<DriverAdminPage<DriverAdminTripView>>(actorId);
    if (denied != null) return denied;
    final actor = _actors[actorId]!;
    final visible = _trips.values
        .where((t) => actor.role == RideRole.admin || t.driverId == actorId)
        .toList()
      ..sort(
        (a, b) => _compareByCreatedAt(a.createdAt, a.id, b.createdAt, b.id),
      );
    return _page(visible, limit, cursor, (t) => t.createdAt, (t) => t.id);
  }

  @override
  Future<DriverAdminResult<DriverAdminTripView>> readTrip(
    String actorId,
    String tripId,
  ) async {
    final denied = _authorize<DriverAdminTripView>(actorId);
    if (denied != null) return denied;
    final record = _trips[tripId];
    if (record == null) {
      return const DriverAdminDenied(DriverAdminFailure.notFound);
    }
    final actor = _actors[actorId]!;
    if (actor.role != RideRole.admin && record.driverId != actorId) {
      return const DriverAdminDenied(DriverAdminFailure.unauthorized);
    }
    return DriverAdminSuccess(record);
  }

  @override
  Future<DriverAdminResult<List<DriverAdminCashView>>> readCashPayments(
    String adminId,
  ) async {
    final denied = _authorize<List<DriverAdminCashView>>(
      adminId,
      requiredRole: RideRole.admin,
    );
    if (denied != null) return denied;
    return DriverAdminSuccess(List.unmodifiable(_cashPayments.take(50)));
  }
}
