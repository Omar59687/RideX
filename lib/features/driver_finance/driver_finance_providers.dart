import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/history/presentation/providers/driver_trip_history_provider.dart';

final driverCashClockProvider =
    Provider<DateTime Function()>((ref) => DateTime.now);

final driverCashRecordsProvider =
    Provider.autoDispose<DriverCashRecordsReader?>((ref) {
  final source = ref.watch(driverTripHistoryRepositoryProvider);
  if (source case final DriverCashRecordsReader reader) return reader;
  return null;
});

final driverCashReceiptProvider = FutureProvider.autoDispose
    .family<DriverCashReceipt?, String>((ref, id) async {
  final session = ref.watch(sessionControllerProvider);
  final source = ref.watch(driverCashRecordsProvider);
  if (source == null || !isCanonicalTripId(id)) return null;
  var current = true;
  ref.onDispose(() => current = false);
  final receipt = await source.readCashReceipt(id);
  if (!current ||
      !identical(session, ref.read(sessionControllerProvider)) ||
      receipt?.tripId != id) {
    return null;
  }
  return receipt;
});

final driverCashEarningsProvider = FutureProvider.autoDispose
    .family<DriverCashEarnings?, DriverEarningsPeriod>(
  (ref, period) async {
    final session = ref.watch(sessionControllerProvider);
    final source = ref.watch(driverCashRecordsProvider);
    final driver = session.user?.id;
    if (source == null || driver == null) return null;
    var alive = true;
    ref.onDispose(() => alive = false);
    bool current() =>
        alive && identical(session, ref.read(sessionControllerProvider));
    final window =
        DriverEarningsWindow(period, ref.watch(driverCashClockProvider)());
    final upperBound = window.asOf.add(driverCashClockSkewTolerance);
    final trips = <DriverCompletedCashTrip>[];
    final receipts = <String, DriverCashReceipt>{};
    String? cursor;
    while (current()) {
      final page =
          await source.readCompletedCashPage(window, afterTripId: cursor);
      if (!current()) return null;
      if (page.length > driverCashPageSize) {
        throw const DriverTripHistoryException(
            DriverTripHistoryFailure.invalidResponse);
      }
      final inWindowTrips = <DriverCompletedCashTrip>[];
      for (final record in page) {
        final trip = record.trip;
        if (trip.driverId != driver ||
            trip.status != DriverTripLifecycleStatus.completed ||
            (cursor != null && trip.tripId.compareTo(cursor) <= 0)) {
          throw const DriverTripHistoryException(
              DriverTripHistoryFailure.invalidResponse);
        }
        cursor = trip.tripId;
        if (record.completedAt.isBefore(window.start) ||
            record.completedAt.isAfter(upperBound)) {
          continue;
        }
        inWindowTrips.add(record);
      }
      trips.addAll(inWindowTrips);
      for (var start = 0; start < inWindowTrips.length; start += 4) {
        if (!current()) return null;
        final batch = await Future.wait(
            inWindowTrips.skip(start).take(4).map((record) async {
          try {
            final receipt = await source.readCashReceipt(record.trip.tripId);
            return receipt?.tripId == record.trip.tripId ? receipt : null;
          } on DriverTripHistoryException catch (error) {
            if (error.failure == DriverTripHistoryFailure.staleSession ||
                error.failure == DriverTripHistoryFailure.unauthorized) {
              rethrow;
            }
            return null;
          }
        }));
        if (!current()) return null;
        for (final receipt in batch.nonNulls) {
          receipts[receipt.tripId] = receipt;
        }
      }
      if (page.length < driverCashPageSize) break;
    }
    trips.sort((left, right) => right.completedAt.compareTo(left.completedAt));
    return current() ? DriverCashEarnings(trips, receipts) : null;
  },
);

final driverFinanceTripProvider = FutureProvider.autoDispose
    .family<DriverTripHistoryTrip?, String>((ref, id) async {
  if (!isCanonicalTripId(id)) return null;
  final session = ref.watch(sessionControllerProvider);
  final source = ref.watch(driverTripHistoryRepositoryProvider);
  if (source == null) return null;
  var current = true;
  ref.onDispose(() => current = false);
  final trip = await source.readExactTrip(id);
  return current &&
          identical(session, ref.read(sessionControllerProvider)) &&
          trip?.tripId == id &&
          trip?.driverId == session.user?.id
      ? trip
      : null;
});

const _cancelledTripStatuses = {
  DriverTripLifecycleStatus.cancelledByRider,
  DriverTripLifecycleStatus.cancelledByDriver,
  DriverTripLifecycleStatus.cancelledByAdmin,
};

final driverPeriodCancelledTripsProvider = FutureProvider.autoDispose
    .family<List<DriverTripHistoryTrip>, DriverEarningsPeriod>(
  (ref, period) async {
    final session = ref.watch(sessionControllerProvider);
    final source = ref.watch(driverTripHistoryRepositoryProvider);
    final driver = session.user?.id;
    if (source == null || driver == null) return const [];
    var alive = true;
    ref.onDispose(() => alive = false);
    bool current() =>
        alive && identical(session, ref.read(sessionControllerProvider));
    final window =
        DriverEarningsWindow(period, ref.watch(driverCashClockProvider)());
    final upperBound = window.asOf.add(driverCashClockSkewTolerance);
    final cancelled = <DriverTripHistoryTrip>[];
    try {
      DriverTripHistoryCursor? cursor;
      for (var pageIndex = 0; pageIndex < 4 && current(); pageIndex++) {
        final page = await source.readPage(limit: 50, cursor: cursor);
        if (!current()) return const [];
        for (final trip in page.trips) {
          if (trip.driverId != driver) continue;
          if (!_cancelledTripStatuses.contains(trip.status)) continue;
          final timestamp = trip.updatedAt;
          if (!timestamp.isBefore(window.start) &&
              !timestamp.isAfter(upperBound)) {
            cancelled.add(trip);
          }
        }
        final nextCursor = page.nextCursor;
        if (nextCursor == null || page.trips.isEmpty) break;
        final oldest = page.trips.reduce(
          (a, b) => a.createdAt.isBefore(b.createdAt) ? a : b,
        );
        if (oldest.createdAt.isBefore(window.start)) break;
        cursor = nextCursor;
      }
      cancelled
          .sort((left, right) => right.updatedAt.compareTo(left.updatedAt));
      return current() ? cancelled : const [];
    } on Object {
      return const [];
    }
  },
);

/// Lightweight rider contact details for an active trip on the Driver Pay /
/// Cash screen. Returned from `driver_active_trip_rider_contact`.
final class DriverActiveRiderContact {
  const DriverActiveRiderContact({this.displayName, this.phone});

  final String? displayName;
  final String? phone;

  static String? _clean(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static DriverActiveRiderContact? fromJson(Object? payload) {
    if (payload is! Map) return null;
    final displayName = _clean(payload['display_name']);
    final phone = _clean(payload['phone']);
    if (displayName == null && phone == null) return null;
    return DriverActiveRiderContact(
      displayName: displayName,
      phone: phone,
    );
  }
}

final driverActiveTripRiderContactProvider = FutureProvider.autoDispose
    .family<DriverActiveRiderContact?, String>((ref, tripId) async {
  if (!isCanonicalTripId(tripId)) return null;
  final supabaseClient = ref.watch(supabaseClientProvider);
  if (supabaseClient == null) return null;
  try {
    final result = await supabaseClient.rpc(
      'driver_active_trip_rider_contact',
      params: {'target_trip_id': tripId},
    );
    return DriverActiveRiderContact.fromJson(result);
  } on Object {
    return null;
  }
});
