enum AdminTripFilter { all, active, completed, cancelled }

enum AdminFinancePeriod { today, week, month }

enum AdminTripFinanceFailure { expired, denied, unavailable }

final class AdminTripFinanceException implements Exception {
  const AdminTripFinanceException(this.failure);
  final AdminTripFinanceFailure failure;
}

final class AdminTripCursor {
  const AdminTripCursor(this.createdAt, this.id);
  final DateTime createdAt;
  final String id;
}

final class AdminTripView {
  const AdminTripView({
    required this.id,
    required this.status,
    required this.createdAt,
    required this.version,
    this.completedAt,
    this.riderName,
    this.driverName,
    this.pickup,
    this.destination,
    this.fareFils,
    this.paymentMethod,
    this.cashStatus,
  });
  final String id, status;
  final DateTime createdAt;
  final DateTime? completedAt;
  final int version;
  final String? riderName,
      driverName,
      pickup,
      destination,
      paymentMethod,
      cashStatus;
  final int? fareFils;
}

final class AdminTripPage {
  const AdminTripPage(this.items, this.todayCounts, this.next);
  final List<AdminTripView> items;
  // Null means the aggregate is unavailable.
  final Map<String, int>? todayCounts;
  final AdminTripCursor? next;
}

final class AdminFinanceBucket {
  const AdminFinanceBucket(this.start, this.fils);
  final DateTime start;
  final int fils;
}

final class AdminCashEntry {
  const AdminCashEntry(
    this.tripId,
    this.completedAt,
    this.fils,
    this.status,
    this.driverName,
  );
  final String tripId, status;
  final DateTime completedAt;
  final int fils;
  final String? driverName;
}

final class AdminFinanceSnapshot {
  const AdminFinanceSnapshot({
    required this.period,
    required this.totalFils,
    required this.confirmedFils,
    required this.unconfirmedFils,
    required this.unverifiedCount,
    required this.buckets,
    required this.recent,
  });
  final AdminFinancePeriod period;
  final int totalFils, confirmedFils, unconfirmedFils, unverifiedCount;
  final List<AdminFinanceBucket> buckets;
  final List<AdminCashEntry> recent;
}

abstract interface class AdminTripFinanceGateway {
  bool get isCurrent;
  Future<AdminTripPage> readTrips(
    AdminTripFilter filter,
    String query, {
    AdminTripCursor? cursor,
  });
  Future<AdminTripView> readTrip(String id);
  Future<AdminFinanceSnapshot> readFinance(AdminFinancePeriod period);
}
