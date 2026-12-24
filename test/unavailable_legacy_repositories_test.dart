import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/repositories/booking_repository.dart';
import 'package:ridex/core/repositories/trips_repository.dart';

void main() {
  test('unavailable booking repository never returns demo data', () async {
    const repository = UnavailableBookingRepository();
    final draft = BookingDraft();

    await expectLater(repository.getSavedLocations(), throwsStateError);
    await expectLater(repository.getVehicleTypes(), throwsStateError);
    await expectLater(repository.estimateFare(draft), throwsStateError);
  });

  test('unavailable trips repository never returns demo trips', () async {
    const repository = UnavailableTripsRepository();
    final draft = BookingDraft();
    final trip = MockTrip(
      id: 'fixture-only',
      booking: draft,
      status: TripStatus.searching,
      driver: MockData.driver,
      finalFare: 0,
    );

    await expectLater(repository.createTrip(draft), throwsStateError);
    await expectLater(repository.getTripHistory(), throwsStateError);
    await expectLater(repository.getTripById('fixture-only'), throwsStateError);
    await expectLater(repository.completeTrip(trip), throwsStateError);
  });
}
