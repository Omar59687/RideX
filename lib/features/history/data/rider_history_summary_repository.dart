import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/payment_method.dart';

/// Canonical Rider trip history record returned by `user_trip_history_v1` and
/// participant-RLS `trips` / `trip_stops` / `fare_quotes` reads.
///
/// Optional fields are populated strictly from authoritative backend columns
/// when present and never fabricated.
final class RiderHistorySummary {
  RiderHistorySummary({
    required this.tripId,
    required this.version,
    required this.status,
    required this.createdAt,
    required this.paymentId,
    required this.paymentVersion,
    required this.paymentMethod,
    this.pickupLabel,
    this.destinationLabel,
    this.fareFils,
    this.currency,
    this.routeDistanceMeters,
    this.routeDurationSeconds,
    this.completedAt,
    this.vehicleTypeCode,
    List<String> stopLabels = const [],
    this.pickupPoint,
    this.destinationPoint,
    List<LocationPoint> stopPoints = const [],
    this.fareBreakdown,
  })  : stopLabels = List.unmodifiable(stopLabels),
        stopPoints = List.unmodifiable(stopPoints) {
    if (!isCanonicalTripId(tripId) ||
        version < 1 ||
        (paymentId != null && !isCanonicalTripId(paymentId!)) ||
        (paymentVersion != null && paymentVersion! < 1) ||
        ((paymentId == null) != (paymentVersion == null)) ||
        (paymentId != null && paymentMethod == null) ||
        (fareFils != null && fareFils! < 0) ||
        (routeDistanceMeters != null && routeDistanceMeters! < 0) ||
        (routeDurationSeconds != null && routeDurationSeconds! < 0)) {
      throw const FormatException('Invalid Rider history summary.');
    }
  }

  final String tripId;
  final int version;
  final DriverTripLifecycleStatus status;
  final DateTime createdAt;
  final String? paymentId;
  final int? paymentVersion;
  final PaymentMethod? paymentMethod;

  /// Participant-scoped Trip fields (`public.trips`, `public.trip_stops`,
  /// `public.fare_quotes`).
  final String? pickupLabel;
  final String? destinationLabel;
  final int? fareFils;
  final String? currency;
  final int? routeDistanceMeters;
  final int? routeDurationSeconds;
  final DateTime? completedAt;
  final String? vehicleTypeCode;
  final List<String> stopLabels;
  final LocationPoint? pickupPoint;
  final LocationPoint? destinationPoint;
  final List<LocationPoint> stopPoints;
  final FareBreakdown? fareBreakdown;
}

final class RiderHistorySummaryCursor {
  const RiderHistorySummaryCursor({
    required this.createdAt,
    required this.tripId,
  });
  final DateTime createdAt;
  final String tripId;
}

final class RiderHistorySummaryPage {
  RiderHistorySummaryPage({
    required List<RiderHistorySummary> rows,
    this.nextCursor,
  }) : rows = List.unmodifiable(rows);
  final List<RiderHistorySummary> rows;
  final RiderHistorySummaryCursor? nextCursor;
}

final class RiderHistorySummarySessionChanged implements Exception {
  const RiderHistorySummarySessionChanged();
}

abstract interface class RiderHistorySummaryReader {
  Future<RiderHistorySummaryPage> readPage({
    int limit = 20,
    RiderHistorySummaryCursor? cursor,
  });
  Future<RiderHistorySummary?> readExactTrip(String tripId);
}
