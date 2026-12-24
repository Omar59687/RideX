import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/payment_method.dart';

enum DriverTripHistoryFailure {
  unauthorized,
  unavailable,
  invalidResponse,
  staleSession,
}

final class DriverTripHistoryException implements Exception {
  const DriverTripHistoryException(this.failure);
  final DriverTripHistoryFailure failure;

  @override
  String toString() => 'Driver trip history unavailable ($failure)';
}

/// A route point copied from the canonical Trip row or TripStop row.
/// A missing label remains missing; coordinates are the only fallback.
final class DriverHistoryLocation {
  const DriverHistoryLocation({
    required this.latitude,
    required this.longitude,
    this.label,
  });

  final double latitude;
  final double longitude;
  final String? label;

  String get displayValue => label?.trim().isNotEmpty == true
      ? label!.trim()
      : '$latitude, $longitude';
}

final class DriverTripHistoryStop {
  const DriverTripHistoryStop({
    required this.sequence,
    required this.location,
  });

  final int sequence;
  final DriverHistoryLocation location;
}

final class DriverTripHistoryTrip {
  DriverTripHistoryTrip({
    required this.tripId,
    required this.driverId,
    required this.version,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.pickup,
    required this.destination,
    this.paymentMethod,
    this.lockedFareFils,
    int? currentFareFils,
    int? cashFareFils,
    List<DriverTripHistoryStop> stops = const [],
  })  : currentFareFils = currentFareFils ?? cashFareFils,
        stops = List.unmodifiable(stops) {
    if (!isCanonicalTripId(tripId) ||
        !isCanonicalTripId(driverId) ||
        version < 1 ||
        !createdAt.isUtc ||
        !updatedAt.isUtc ||
        createdAt.isAfter(updatedAt) ||
        (lockedFareFils != null && lockedFareFils! < 0) ||
        (currentFareFils != null && currentFareFils < 0) ||
        (currentFareFils != null && lockedFareFils == null)) {
      throw const DriverTripHistoryException(
        DriverTripHistoryFailure.invalidResponse,
      );
    }
    for (var index = 0; index < this.stops.length; index++) {
      if (this.stops[index].sequence != index + 1) {
        throw const DriverTripHistoryException(
          DriverTripHistoryFailure.invalidResponse,
        );
      }
    }
  }

  final String tripId;
  final String driverId;
  final int version;
  final DriverTripLifecycleStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DriverHistoryLocation pickup;
  final DriverHistoryLocation destination;

  /// Trip snapshot only, not a payment settlement or payout record.
  final PaymentMethod? paymentMethod;
  final int? lockedFareFils;
  final int? currentFareFils;
  int? get cashFareFils => currentFareFils ?? lockedFareFils;
  final List<DriverTripHistoryStop> stops;
}

final class DriverTripHistoryCursor {
  DriverTripHistoryCursor({
    required this.createdAt,
    required this.tripId,
  }) {
    if (!createdAt.isUtc || !isCanonicalTripId(tripId)) {
      throw const DriverTripHistoryException(
        DriverTripHistoryFailure.invalidResponse,
      );
    }
  }

  final DateTime createdAt;
  final String tripId;
}

final class DriverTripHistoryPage {
  DriverTripHistoryPage({
    required List<DriverTripHistoryTrip> trips,
    required this.nextCursor,
  }) : trips = List.unmodifiable(trips);

  final List<DriverTripHistoryTrip> trips;
  final DriverTripHistoryCursor? nextCursor;
}

abstract interface class DriverTripHistoryReader {
  Future<DriverTripHistoryPage> readPage({
    int limit = 20,
    DriverTripHistoryCursor? cursor,
  });

  /// Null deliberately means no visible row: absent, foreign and RLS-hidden
  /// Trips must share the same presentation.
  Future<DriverTripHistoryTrip?> readExactTrip(String tripId);
}
