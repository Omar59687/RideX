import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/rider_booking_search.dart';
import 'package:ridex/core/models/rider_assigned_trip.dart';
import 'package:ridex/core/models/rider_trip_tracking_event.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/repositories/rider_booking_search_repository.dart';
import 'package:ridex/core/repositories/rider_trip_tracking_repository.dart';
import 'package:ridex/features/rider_home/data/saved_places_store.dart';

/// Deterministic test-only canonical reads proving there is no active ride.
/// Production never uses these fixtures.
List<Override> emptyCanonicalRiderHomeOverrides() => [
      riderBookingSearchRepositoryProvider.overrideWith(
        (ref) => const _EmptyRiderBookings(),
      ),
      riderTripTrackingRepositoryProvider.overrideWithValue(
        const _EmptyRiderTrips(),
      ),
      savedPlacesProvider.overrideWith((ref, riderId) async => const []),
    ];

class _EmptyRiderBookings
    implements
        RiderBookingSearchRepository,
        RiderActiveBookingDiscoveryRepository {
  const _EmptyRiderBookings();

  @override
  Future<RiderBookingSearchSnapshot?> findActiveBooking() async => null;

  @override
  Future<RiderBookingSearchSnapshot?> readBooking({
    required String bookingRequestId,
  }) async =>
      null;
}

class _EmptyRiderTrips
    implements RiderTripTrackingRepository, RiderActiveTripDiscoveryRepository {
  const _EmptyRiderTrips();

  @override
  Future<RiderAssignedTrip?> findActiveTrip() async => null;

  @override
  Future<RiderAssignedTrip?> findByBooking(
          {required String bookingRequestId}) async =>
      null;

  @override
  Future<RiderAssignedTrip?> findByTrip({required String tripId}) async => null;

  @override
  Stream<RiderTripTrackingEvent> watch({required String tripId}) =>
      const Stream.empty();
}
