enum AdminFailure { validation, unauthorized, expired, stale, unavailable }

final class AdminAdapterException implements Exception {
  const AdminAdapterException(this.failure);
  final AdminFailure failure;
}

final class AdminDriverApplication {
  const AdminDriverApplication({
    required this.driverUserId,
    required this.displayName,
    required this.email,
    required this.status,
    required this.rejectionReason,
    required this.createdAt,
    required this.updatedAt,
    required this.version,
    this.applicationDetails = const {},
  });

  final String driverUserId;
  final String displayName;
  final String email;
  final String status;
  final String? rejectionReason;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int version;
  final Map<String, dynamic> applicationDetails;
}

final class AdminTripRecord {
  const AdminTripRecord({
    required this.tripId,
    required this.riderId,
    required this.driverId,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.completedAt,
    required this.terminatedAt,
    required this.version,
  });

  final String tripId;
  final String riderId;
  final String driverId;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? completedAt;
  final DateTime? terminatedAt;
  final int version;
}

final class AdminCashPayment {
  const AdminCashPayment({
    required this.paymentId,
    required this.tripId,
    required this.bookingRequestId,
    required this.finalAmountFils,
    required this.currency,
    required this.status,
    required this.version,
  });

  final String paymentId;
  final String? tripId;
  final String bookingRequestId;
  final int finalAmountFils;
  final String currency;
  final String status;
  final int version;
}

final class AdminCursor {
  const AdminCursor(this.createdAt, this.id);
  final DateTime createdAt;
  final String id;
}

final class AdminPage<T> {
  AdminPage({required List<T> items, required this.limit, this.nextCursor})
      : items = List.unmodifiable(items);
  final List<T> items;
  final int limit;
  final AdminCursor? nextCursor;
}

abstract interface class AdminBackend {
  Future<AdminPage<AdminDriverApplication>> listApplications(
    String adminId, {
    String status = 'pending',
    int limit = 20,
    AdminCursor? cursor,
  });
  Future<AdminDriverApplication> getApplication(
      String adminId, String driverId);
  Future<AdminDriverApplication> decideApplication(
      String adminId, String driverId, int expectedVersion, String decision,
      {String? rejectionReason});
  Future<AdminPage<AdminTripRecord>> listTrips(String adminId,
      {int limit = 20, AdminCursor? cursor});
  Future<AdminTripRecord> getTrip(String adminId, String tripId);
  Future<List<AdminCashPayment>> listCashPayments(String adminId);
}
