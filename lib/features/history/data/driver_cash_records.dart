import 'driver_trip_history_contract.dart';

enum DriverEarningsPeriod { today, week, month }

/// Jordan civil time is UTC+03 for the current operational periods.
final class DriverEarningsWindow {
  DriverEarningsWindow(this.period, DateTime now)
      : asOf = now.toUtc(),
        localDate = now.toUtc().add(jordanOffset);

  static const jordanOffset = Duration(hours: 3);
  final DriverEarningsPeriod period;
  final DateTime asOf, localDate;

  DateTime get start {
    final day = DateTime.utc(localDate.year, localDate.month, localDate.day);
    final civilStart = switch (period) {
      DriverEarningsPeriod.today => day,
      DriverEarningsPeriod.week =>
        day.subtract(Duration(days: (day.weekday + 1) % 7)),
      DriverEarningsPeriod.month => DateTime.utc(day.year, day.month),
    };
    return civilStart.subtract(jordanOffset);
  }
}

final class DriverCashReceipt {
  const DriverCashReceipt({
    required this.tripId,
    required this.number,
    required this.amountFils,
    required this.issuedAt,
  });

  final String tripId, number;
  final int amountFils;
  final DateTime issuedAt;
}

final class DriverCompletedCashTrip {
  const DriverCompletedCashTrip(this.trip, this.completedAt);

  final DriverTripHistoryTrip trip;
  final DateTime completedAt;
}

abstract interface class DriverCashRecordsReader {
  Future<DriverCashReceipt?> readCashReceipt(String tripId);

  /// At most 20 owned Cash trips, sorted by UUID for stable keyset paging.
  Future<List<DriverCompletedCashTrip>> readCompletedCashPage(
    DriverEarningsWindow window, {
    String? afterTripId,
  });
}

const driverCashPageSize = 20;

/// Safe tolerance for minor clock skew between Postgres server timestamps
/// and the device clock immediately after completing a trip.
const driverCashClockSkewTolerance = Duration(minutes: 5);

final class DriverCashEarnings {
  DriverCashEarnings(List<DriverCompletedCashTrip> trips,
      Map<String, DriverCashReceipt> receipts)
      : trips = List.unmodifiable(trips),
        receipts = Map.unmodifiable(receipts);

  final List<DriverCompletedCashTrip> trips;
  final Map<String, DriverCashReceipt> receipts;

  bool get complete => receipts.length == trips.length;
  int get verifiedFils =>
      receipts.values.fold(0, (total, receipt) => total + receipt.amountFils);
}
