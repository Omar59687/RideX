import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_finance/driver_finance_providers.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/history/presentation/providers/driver_trip_history_provider.dart';

import 'driver_journey_fixture.dart';
import 'fake_canonical_driver_port.dart' as ids;

const driverFinanceCompletedId = ids.tripId;
const driverFinanceCancelledId = ids.bookingId;
final driverFinanceNow = DateTime.utc(2026, 12, 18, 12);

class DriverFinanceFixture
    implements DriverTripHistoryReader, DriverCashRecordsReader {
  DriverFinanceFixture(
      {this.withReceipt = true, this.empty = false, this.paginate = false});

  final bool withReceipt, empty, paginate;
  final dates = <DriverEarningsWindow>[];
  int pageReads = 0;
  static const pickup = DriverHistoryLocation(
      latitude: 31.95, longitude: 35.92, label: 'Rainbow Street');
  static const destination = DriverHistoryLocation(
      latitude: 31.96, longitude: 35.91, label: 'Abdali Mall');

  DriverTripHistoryTrip trip(String id, {bool cancelled = false}) {
    final created =
        driverFinanceNow.subtract(Duration(hours: cancelled ? 3 : 1));
    return DriverTripHistoryTrip(
      tripId: id,
      driverId: ids.driverId,
      version: 4,
      status: cancelled
          ? DriverTripLifecycleStatus.cancelledByRider
          : DriverTripLifecycleStatus.completed,
      createdAt: created,
      updatedAt: created.add(const Duration(minutes: 20)),
      pickup: pickup,
      destination: cancelled
          ? const DriverHistoryLocation(
              latitude: 31.99, longitude: 35.87, label: 'University of Jordan')
          : destination,
      cashFareFils: 5200,
    );
  }

  @override
  Future<DriverTripHistoryPage> readPage(
      {int limit = 20, DriverTripHistoryCursor? cursor}) async {
    pageReads++;
    final completed = trip(driverFinanceCompletedId);
    final cancelled = trip(driverFinanceCancelledId, cancelled: true);
    return DriverTripHistoryPage(
      trips: empty
          ? []
          : cursor != null
              ? [cancelled]
              : paginate
                  ? [completed]
                  : [completed, cancelled],
      nextCursor: !empty && paginate && cursor == null
          ? DriverTripHistoryCursor(
              createdAt: completed.createdAt, tripId: completed.tripId)
          : null,
    );
  }

  @override
  Future<DriverTripHistoryTrip?> readExactTrip(String tripId) async =>
      switch (tripId) {
        driverFinanceCompletedId => trip(tripId),
        driverFinanceCancelledId => trip(tripId, cancelled: true),
        _ => null,
      };

  @override
  Future<DriverCashReceipt?> readCashReceipt(String tripId) async =>
      withReceipt && tripId == driverFinanceCompletedId
          ? DriverCashReceipt(
              tripId: tripId,
              number: 'RX-5200',
              amountFils: 5200,
              issuedAt: driverFinanceNow.subtract(const Duration(minutes: 39)))
          : null;

  @override
  Future<List<DriverCompletedCashTrip>> readCompletedCashPage(
    DriverEarningsWindow window, {
    String? afterTripId,
  }) async {
    dates.add(window);
    final completed = trip(driverFinanceCompletedId);
    if (empty ||
        afterTripId != null ||
        completed.updatedAt.isBefore(window.start) ||
        completed.updatedAt.isAfter(window.asOf)) {
      return [];
    }
    return [DriverCompletedCashTrip(completed, completed.updatedAt)];
  }

  List<Override> overrides({JourneySession? session}) => [
        sessionControllerProvider
            .overrideWith(() => session ?? JourneySession()),
        driverTripHistoryRepositoryProvider.overrideWithValue(this),
        driverCashClockProvider.overrideWithValue(() => driverFinanceNow),
      ];
}
