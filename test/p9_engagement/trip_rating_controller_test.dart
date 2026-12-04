import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/fake_trip_rating_repository.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';

void main() {
  late FakeTripRatingRepository repository;
  late TripRatingController controller;

  setUp(() {
    repository = FakeTripRatingRepository(
      currentRiderId: 'rider-1',
      completedTrips: {
        'trip-1': const FakeCompletedTrip(
          riderId: 'rider-1',
          driverId: 'driver-1',
        ),
        'trip-2': const FakeCompletedTrip(
          riderId: 'rider-1',
          driverId: 'driver-2',
        ),
      },
    );

    controller = TripRatingController(repository: repository);
  });

  tearDown(() => controller.dispose());

  test('Successful rating updates submission state', () async {
    await controller.submit(
      tripId: 'trip-1',
      stars: 5,
      comment: 'Excellent trip',
    );

    expect(controller.submissionStatus, RatingSubmissionStatus.success);
    expect(controller.lastSubmittedRating?.stars, 5);
    expect(controller.hasSubmitted('trip-1'), isTrue);
    expect(controller.isSubmitting, isFalse);
  });

  test('Repeated submission is blocked locally', () async {
    await controller.submit(tripId: 'trip-1', stars: 5);
    await controller.submit(tripId: 'trip-1', stars: 4);

    expect(controller.submissionStatus, RatingSubmissionStatus.error);
    expect(controller.submissionFailure, RatingFailure.alreadyRated);

    final history = await repository.listMyRatings();
    expect(history, hasLength(1));
    expect(history.single.stars, 5);
  });

  test('Invalid rating displays an error', () async {
    await controller.submit(tripId: 'trip-1', stars: 6);

    expect(controller.submissionStatus, RatingSubmissionStatus.error);
    expect(controller.submissionFailure, RatingFailure.invalidRating);
  });

  test('History loads authorized ratings', () async {
    await controller.submit(tripId: 'trip-1', stars: 5);
    await controller.submit(tripId: 'trip-2', stars: 4);

    await controller.loadHistory();

    expect(controller.historyStatus, RatingHistoryStatus.ready);
    expect(controller.ratings, hasLength(2));
    expect(controller.ratings.every((r) => r.riderId == 'rider-1'), isTrue);
  });

  test('History failure supports retry', () async {
    repository.nextFailure = RatingFailure.unavailable;

    await controller.loadHistory();

    expect(controller.historyStatus, RatingHistoryStatus.error);
    expect(controller.historyFailure, RatingFailure.unavailable);

    await controller.retryHistory();

    expect(controller.historyStatus, RatingHistoryStatus.ready);
    expect(controller.ratings, isEmpty);
  });

  test('Backend duplicate rejection is handled', () async {
    repository.nextFailure = RatingFailure.alreadyRated;

    await controller.submit(tripId: 'trip-1', stars: 5);

    expect(controller.submissionStatus, RatingSubmissionStatus.error);
    expect(controller.submissionFailure, RatingFailure.alreadyRated);
    expect(controller.hasSubmitted('trip-1'), isTrue);
  });

  test('Expired session clears rating history', () async {
    await controller.submit(tripId: 'trip-1', stars: 5);
    await controller.loadHistory();

    repository.nextFailure = RatingFailure.sessionExpired;
    await controller.submit(tripId: 'trip-2', stars: 4);

    expect(controller.sessionExpired, isTrue);
    expect(controller.ratings, isEmpty);
    expect(controller.lastSubmittedRating, isNull);
  });

  test('Temporary submission error allows retry', () async {
    repository.nextFailure = RatingFailure.unavailable;

    await controller.submit(tripId: 'trip-1', stars: 5);

    expect(controller.submissionStatus, RatingSubmissionStatus.error);
    expect(controller.hasSubmitted('trip-1'), isFalse);

    await controller.submit(tripId: 'trip-1', stars: 5);

    expect(controller.submissionStatus, RatingSubmissionStatus.success);
    expect(controller.hasSubmitted('trip-1'), isTrue);
  });
}
