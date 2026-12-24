import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/vehicle_type.dart';

abstract class BookingRepository {
  Future<List<RideLocation>> getSavedLocations();
  Future<List<VehicleType>> getVehicleTypes();
  Future<double> estimateFare(BookingDraft draft);
}

/// Prevents legacy demo booking data from becoming a production fallback.
class UnavailableBookingRepository implements BookingRepository {
  const UnavailableBookingRepository();

  @override
  Future<double> estimateFare(BookingDraft draft) =>
      Future.error(StateError('Canonical fare service is unavailable.'));

  @override
  Future<List<RideLocation>> getSavedLocations() =>
      Future.error(StateError('Saved locations are unavailable.'));

  @override
  Future<List<VehicleType>> getVehicleTypes() =>
      Future.error(StateError('Ride categories are unavailable.'));
}
