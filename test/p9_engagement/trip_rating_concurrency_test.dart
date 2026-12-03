import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';

class DelayedRatingRepository implements TripRatingRepository {
  final Completer<TripRating> pending = Completer<TripRating>();
  int submissionCalls = 0;

  @override
  Future<TripRating> submitRating(
    SubmitTripRatingRequest request,
  ) {
    submissionCalls++;
    return pending.future;
  }

  @override
  Future<List<TripRating>> listMyRatings() async => [];
}

void main() {
  late DelayedRatingRepository repository;
  late TripRatingController controller;

  setUp(() {
    repository = DelayedRatingRepository();
    controller = TripRatingController(repository: repository);
  });

  tearDown(() => controller.dispose());

  test('Concurrent submissions trigger only one repository call', () async {
    final first = controller.submit(
      tripId: 'trip-1',
      stars: 5,
    );

    final second = controller.submit(
      tripId: 'trip-1',
      stars: 4,
    );

    expect(repository.submissionCalls, 1);
    expect(controller.isSubmitting, isTrue);
    expect(controller.submissionStatus, RatingSubmissionStatus.submitting);

    repository.pending.complete(
      TripRating(
        id: 'rating-1',
        tripId: 'trip-1',
        riderId: 'rider-1',
        driverId: 'driver-1',
        stars: 5,
        createdAt: DateTime.utc(2026, 12, 3),
      ),
    );

    await Future.wait([first, second]);

    expect(repository.submissionCalls, 1);
    expect(controller.submissionStatus, RatingSubmissionStatus.success);
    expect(controller.hasSubmitted('trip-1'), isTrue);
  });

  test('Successful submission cannot be repeated', () async {
    final first = controller.submit(
      tripId: 'trip-1',
      stars: 5,
    );

    repository.pending.complete(
      TripRating(
        id: 'rating-1',
        tripId: 'trip-1',
        riderId: 'rider-1',
        driverId: 'driver-1',
        stars: 5,
        createdAt: DateTime.utc(2026, 12, 3),
      ),
    );

    await first;

    await controller.submit(
      tripId: 'trip-1',
      stars: 3,
    );

    expect(repository.submissionCalls, 1);
    expect(controller.submissionFailure, RatingFailure.alreadyRated);
  });
}
