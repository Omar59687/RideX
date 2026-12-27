import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';

enum AdminCount {
  riders,
  drivers,
  approved,
  online,
  available,
  reserved,
  assigned,
  offline,
  active,
  completed,
  pending,
  support
}

enum AdminGps { fresh, stale, missing, unavailable }

final class AdminDriverPosition {
  const AdminDriverPosition(
    this.id,
    this.state,
    this.gps,
    this.point, {
    this.positionUntil,
    this.displayName,
    this.vehicleMake,
    this.vehicleModel,
    this.vehicleColor,
    this.vehiclePlate,
  });
  final String id;
  final DriverAvailabilityState state;
  final AdminGps gps;
  final LocationPoint? point;
  final DateTime? positionUntil;
  final String? displayName;
  final String? vehicleMake;
  final String? vehicleModel;
  final String? vehicleColor;
  final String? vehiclePlate;
}

final class AdminActiveTrip {
  const AdminActiveTrip(
    this.id,
    this.status,
    this.pickup,
    this.destination, {
    this.riderName,
    this.driverName,
    this.pickupLabel,
    this.destinationLabel,
    this.fareFils,
    this.currency,
  });
  final String id;
  final DriverTripLifecycleStatus status;
  final LocationPoint pickup, destination;
  final String? riderName;
  final String? driverName;
  final String? pickupLabel;
  final String? destinationLabel;
  final int? fareFils;
  final String? currency;
}

final class AdminOperationsSnapshot {
  AdminOperationsSnapshot({
    required this.observedAt,
    required this.weekStart,
    required Map<AdminCount, int> counts,
    required List<int> week,
    List<AdminDriverPosition> drivers = const [],
    List<AdminActiveTrip> trips = const [],
  })  : counts = Map.unmodifiable(counts),
        week = List.unmodifiable(week),
        drivers = List.unmodifiable(drivers),
        trips = List.unmodifiable(trips);
  final DateTime observedAt, weekStart;
  final Map<AdminCount, int> counts;
  final List<int> week;
  final List<AdminDriverPosition> drivers;
  final List<AdminActiveTrip> trips;
}

abstract interface class AdminOperationsReader {
  bool get isCurrent;
  Future<AdminOperationsSnapshot> read({required bool operations});
}

final class AdminOperationsDenied implements Exception {
  const AdminOperationsDenied();
}
