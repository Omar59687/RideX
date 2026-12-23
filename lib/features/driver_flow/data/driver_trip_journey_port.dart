import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'canonical_driver_repository.dart';

final class DriverJourneyPlace {
  const DriverJourneyPlace(this.label, this.point);

  final String label;
  final LocationPoint point;
}

final class DriverJourneyDetails {
  DriverJourneyDetails({
    required this.pickup,
    required this.destination,
    required List<DriverJourneyPlace> stops,
    this.arrivedAt,
    this.passengerName,
    this.passengerPhone,
    this.passengerEmail,
  }) : stops = List.unmodifiable(stops);

  final DriverJourneyPlace pickup, destination;
  final List<DriverJourneyPlace> stops;
  final DateTime? arrivedAt;
  final String? passengerName;
  final String? passengerPhone;
  final String? passengerEmail;
}

/// Scoped to the same normal-user port as canonical assignment restoration.
abstract interface class DriverTripJourneyPort implements CanonicalDriverPort {
  Future<void> dispose();
  Future<DriverJourneyDetails?> readJourney(CanonicalDriverTrip trip);
  Future<Map<String, Object?>?> readJourneyVehicle(String vehicleId);
  Future<void> advanceCashTrip(
    CanonicalDriverTrip trip,
    DriverTripLifecycleStatus next,
    String key,
  );
}
