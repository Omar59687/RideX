import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/cash_payment.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';

/// Typed failures: callers must never render raw database errors.
enum DriverAdminFailure { unauthorized, expired, unavailable, conflict, notFound }

sealed class DriverAdminResult<T> {
  const DriverAdminResult();
}

final class DriverAdminSuccess<T> extends DriverAdminResult<T> {
  const DriverAdminSuccess(this.value);
  final T value;
}

final class DriverAdminDenied<T> extends DriverAdminResult<T> {
  const DriverAdminDenied(this.reason);
  final DriverAdminFailure reason;
}

final class DriverVehicle {
  const DriverVehicle({this.make, this.model, this.plate, this.color});
  final String? make;
  final String? model;
  final String? plate;
  final String? color;
}

final class DriverProfileView {
  const DriverProfileView({required this.driver, this.vehicle});
  final AppUser driver;
  final DriverVehicle? vehicle;
}

final class DriverApplicationView {
  const DriverApplicationView(this.driver);
  final AppUser driver;
  DriverApprovalStatus? get status => driver.driverApprovalStatus;
}

/// Cash comes from the authorized canonical backend reader only. When no
/// verified Cash object exists, [cash] is null: never calculate a fare.
final class DriverAdminTripView {
  const DriverAdminTripView({
    required this.id,
    required this.driverId,
    required this.status,
    this.pickup,
    this.destination,
    this.cash,
  });
  final String id;
  final String driverId;
  final DriverTripLifecycleStatus status;
  final String? pickup;
  final String? destination;
  final CashPayment? cash;
}

final class DriverAdminPage<T> {
  DriverAdminPage({required List<T> items, required this.nextOffset})
      : items = List.unmodifiable(items);
  final List<T> items;
  final int? nextOffset;
}

/// All actor IDs must be checked against the active authenticated session by
/// the eventual adapter, including AFTER awaited requests. This contract is
/// only a frontend seam; it does not authorize backend operations itself.
abstract interface class DriverAdminRepository {
  Future<DriverAdminResult<AppUser>> readActor(String actorId);
  Future<DriverAdminResult<DriverProfileView>> readDriverProfile(String driverId);
  Future<DriverAdminResult<DriverAdminPage<DriverApplicationView>>> readApplications(
    String adminId, {required int offset, required int limit});
  Future<DriverAdminResult<DriverApplicationView>> reviewApplication(
    String adminId, String driverId, DriverApprovalStatus decision);
  Future<DriverAdminResult<DriverAdminPage<DriverAdminTripView>>> readTrips(
    String actorId, {required int offset, required int limit});
  Future<DriverAdminResult<DriverAdminTripView>> readTrip(
    String actorId, String tripId);
}

bool isAllowedDriverAdminActor(AppUser user, String id) =>
    user.id == id &&
    !user.isBlocked &&
    (user.role == RideRole.driver || user.role == RideRole.admin);

String availableText(String? value) =>
    value?.trim().isNotEmpty == true ? value!.trim() : 'Unavailable';
