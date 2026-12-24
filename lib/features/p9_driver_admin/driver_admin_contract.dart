import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/cash_payment.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';

/// Fail closed. Raw RPC errors, names and identifiers are never exposed here.
enum DriverAdminFailure {
  validation,
  unauthorized,
  expired,
  stale,
  unavailable,
  conflict,
  notFound,
}

sealed class DriverAdminResult<T> {
  const DriverAdminResult();
}

/// Marker that prevents deterministic preview repositories from being
/// presented as persisted if a composition mistakenly selects that mode.
abstract interface class PreviewDriverAdminRepository {}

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

/// Backend P9-Y05: admin_list_driver_applications.
final class DriverApplicationView {
  DriverApplicationView({
    required this.driver,
    required this.createdAt,
    required this.updatedAt,
    required this.version,
    this.rejectionReason,
    this.applicationDetails = const {},
  }) {
    if (version < 1 ||
        !createdAt.isUtc ||
        !updatedAt.isUtc ||
        updatedAt.isBefore(createdAt) ||
        driver.role != RideRole.driver) {
      throw ArgumentError('Invalid canonical Driver application metadata.');
    }
  }

  final AppUser driver;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int version;
  final String? rejectionReason;
  final Map<String, dynamic> applicationDetails;
  DriverApprovalStatus? get status => driver.driverApprovalStatus;
}

/// Backend P9-Y05: admin_list_trips / admin_get_trip.
/// No coordinates, address labels or Cash amount exist in this projection.
final class DriverAdminTripView {
  DriverAdminTripView({
    required this.id,
    this.riderId,
    required this.driverId,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.version,
    this.completedAt,
    this.terminatedAt,
  }) {
    if (id.isEmpty ||
        driverId.isEmpty ||
        (riderId != null && riderId!.trim().isEmpty) ||
        version < 1 ||
        !createdAt.isUtc ||
        !updatedAt.isUtc ||
        updatedAt.isBefore(createdAt) ||
        (completedAt != null && !completedAt!.isUtc) ||
        (terminatedAt != null && !terminatedAt!.isUtc)) {
      throw ArgumentError('Invalid canonical Trip projection.');
    }
  }

  final String id;
  final String? riderId;
  final String driverId;
  final DriverTripLifecycleStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? completedAt;
  final DateTime? terminatedAt;
  final int version;
}

/// Admin-only P9-Y05 cash projection. The typed CashPayment validates JOD,
/// amount and status. It is NOT inferred from a Trip's completed status.
final class DriverAdminCashView {
  DriverAdminCashView({
    required String paymentId,
    required String bookingRequestId,
    required String? tripId,
    required int finalAmountFils,
    required String currency,
    required CashPaymentStatus status,
    required int version,
  }) : payment = CashPayment(
          paymentId: paymentId,
          bookingRequestId: bookingRequestId,
          tripId: tripId,
          amountFils: finalAmountFils,
          currency: currency,
          status: status,
          version: version,
        );

  final CashPayment payment;
}

/// Opaque to screens, typed to preserve Y05 (created_at DESC, id DESC).
final class DriverAdminCursor {
  DriverAdminCursor({required this.createdAt, required this.id}) {
    if (!createdAt.isUtc || id.trim().isEmpty) {
      throw ArgumentError('Invalid Admin cursor.');
    }
  }

  final DateTime createdAt;
  final String id;
}

final class DriverAdminPage<T> {
  DriverAdminPage({required List<T> items, required this.nextCursor})
      : items = List.unmodifiable(items);

  final List<T> items;
  final DriverAdminCursor? nextCursor;
}

/// Explicit version and reason are mandatory for successful review.
/// Y05 endpoint names/limits:
/// admin_list_driver_applications(status, limit<=50, cursor_created_at, cursor_driver_id)
/// admin_decide_driver_application(driver_id, expected_profile_version,
///                                  approve|reject, requested_rejection_reason)
/// admin_list_trips(limit<=100, cursor_created_at, cursor_trip_id)
/// admin_recent_cash_payments() (Admin only, max 50, read-only).
abstract interface class DriverAdminRepository {
  Future<DriverAdminResult<AppUser>> readActor(String actorId);
  Future<DriverAdminResult<DriverProfileView>> readDriverProfile(
    String driverId,
  );
  Future<DriverAdminResult<DriverAdminPage<DriverApplicationView>>>
      readApplications(
    String adminId, {
    required DriverApprovalStatus status,
    required int limit,
    DriverAdminCursor? cursor,
  });
  Future<DriverAdminResult<DriverApplicationView>> reviewApplication(
    String adminId,
    String driverId,
    int expectedVersion,
    DriverApprovalStatus decision, {
    String? rejectionReason,
  });
  Future<DriverAdminResult<DriverAdminPage<DriverAdminTripView>>> readTrips(
    String actorId, {
    required int limit,
    DriverAdminCursor? cursor,
  });
  Future<DriverAdminResult<DriverAdminTripView>> readTrip(
    String actorId,
    String tripId,
  );
  Future<DriverAdminResult<List<DriverAdminCashView>>> readCashPayments(
    String adminId,
  );
}

bool isAllowedDriverAdminActor(AppUser user, String id) =>
    user.id == id &&
    !user.isBlocked &&
    (user.role == RideRole.driver || user.role == RideRole.admin);

String availableText(String? value) =>
    value?.trim().isNotEmpty == true ? value!.trim() : 'Unavailable';

String? validateRejectionReason(String? reason) {
  final value = reason?.trim() ?? '';
  if (value.isEmpty) return 'Enter a rejection reason.';
  if (value.length > 500) return 'Use at most 500 characters.';
  if (value.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
    return 'Remove control characters from the reason.';
  }
  return null;
}
