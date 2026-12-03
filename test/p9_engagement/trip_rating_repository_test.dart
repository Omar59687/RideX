import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';
import 'package:ridex/features/p9_engagement/fake_trip_rating_repository.dart';

void main() {
  late FakeTripRatingRepository repository;

  setUp(() {
    repository = FakeTripRatingRepository(
      currentRiderId: 'rider-1',
      completedTrips: {
        'trip-1': const FakeCompletedTrip(
          riderId: 'rider-1',
          driverId: 'driver-1',
        ),
        'trip-2': const FakeCompletedTrip(
          riderId: 'rider-2',
          driverId: 'driver-2',
        ),
        'trip-3': const FakeCompletedTrip(
          riderId: 'rider-1',
          driverId: 'driver-3',
        ),
      },
    );
  });

  test('Completed trip accepts a valid rating', () async {
    final rating = await repository.submitRating(
      const SubmitTripRatingRequest(
        tripId: 'trip-1',
        stars: 5,
        comment: 'Great driver!',
      ),
    );

    expect(rating.tripId, 'trip-1');
    expect(rating.riderId, 'rider-1');
    expect(rating.driverId, 'driver-1');
    expect(rating.stars, 5);
    expect(rating.comment, 'Great driver!');
  });

  test('Duplicate rating is rejected', () async {
    const request = SubmitTripRatingRequest(
      tripId: 'trip-1',
      stars: 4,
    );

    await repository.submitRating(request);

    await expectLater(
      repository.submitRating(request),
      throwsA(
        isA<RatingException>().having(
          (error) => error.failure,
          'failure',
          RatingFailure.alreadyRated,
        ),
      ),
    );
  });

  test('Incomplete or unknown trip is rejected', () async {
    await expectLater(
      repository.submitRating(
        const SubmitTripRatingRequest(
          tripId: 'unknown-trip',
          stars: 5,
        ),
      ),
      throwsA(
        isA<RatingException>().having(
          (error) => error.failure,
          'failure',
          RatingFailure.tripNotCompleted,
        ),
      ),
    );
  });

  test('Cannot rate another Rider trip', () async {
    await expectLater(
      repository.submitRating(
        const SubmitTripRatingRequest(
          tripId: 'trip-2',
          stars: 5,
        ),
      ),
      throwsA(
        isA<RatingException>().having(
          (error) => error.failure,
          'failure',
          RatingFailure.unauthorized,
        ),
      ),
    );
  });

  test('Invalid star counts are rejected', () async {
    for (final stars in [0, -1, 6, 10]) {
      await expectLater(
        repository.submitRating(
          SubmitTripRatingRequest(
            tripId: 'trip-1',
            stars: stars,
          ),
        ),
        throwsA(
          isA<RatingException>().having(
            (error) => error.failure,
            'failure',
            RatingFailure.invalidRating,
          ),
        ),
      );
    }
  });

  test('History contains only current Rider ratings', () async {
    await repository.submitRating(
      const SubmitTripRatingRequest(
        tripId: 'trip-1',
        stars: 5,
      ),
    );

    await repository.submitRating(
      const SubmitTripRatingRequest(
        tripId: 'trip-3',
        stars: 4,
      ),
    );

    final history = await repository.listMyRatings();

    expect(history, hasLength(2));
    expect(
      history.every((rating) => rating.riderId == 'rider-1'),
      isTrue,
    );
  });

  test('Transient failure supports retry', () async {
    repository.nextFailure = RatingFailure.unavailable;

    await expectLater(
      repository.submitRating(
        const SubmitTripRatingRequest(
          tripId: 'trip-1',
          stars: 5,
        ),
      ),
      throwsA(isA<RatingException>()),
    );

    final rating = await repository.submitRating(
      const SubmitTripRatingRequest(
        tripId: 'trip-1',
        stars: 5,
      ),
    );

    expect(rating.stars, 5);
  });
}
