import 'app_user.dart';
import 'driver_availability.dart';

final class DriverAccountVehicle {
  const DriverAccountVehicle({
    required this.id, required this.ownerId, required this.make,
    required this.model, required this.color, required this.plate,
    required this.category, required this.seats, required this.active,
    required this.version, this.year,
  });
  final String id, ownerId, make, model, color, plate, category;
  final int seats, version;
  final int? year;
  final bool active;
}

final class DriverAccount {
  DriverAccount(this.user, List<DriverAccountVehicle> vehicles,
      {this.availability, this.selectedVehicleId})
      : vehicles = List.unmodifiable(vehicles);
  final AppUser user;
  final List<DriverAccountVehicle> vehicles;
  final DriverAvailabilityState? availability;
  final String? selectedVehicleId;

  DriverAccountVehicle? get currentVehicle {
    final active = vehicles.where((vehicle) => vehicle.active);
    if (active.length != 1) return null;
    final vehicle = active.single;
    return selectedVehicleId == null || selectedVehicleId == vehicle.id
        ? vehicle : null;
  }
}

abstract interface class DriverAccountRepository {
  Future<DriverAccount> read();
  Future<DriverAccount> saveName(String expected, String name);
  Future<DriverAccount> activateVehicle(DriverAccountVehicle vehicle);
}
