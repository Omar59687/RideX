import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/fake_trip_rating_repository.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';
import 'package:ridex/features/p9_engagement/trip_rating_submission_screen.dart';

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
      },
    );

    controller = TripRatingController(repository: repository);
  });

  tearDown(() => controller.dispose());

  Future<void> openScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TripRatingSubmissionScreen(
          controller: controller,
          tripId: 'trip-1',
        ),
      ),
    );

    await tester.pumpAndSettle();
  }

  testWidgets('Submit is disabled until a star is selected', (tester) async {
    await openScreen(tester);

    final button = tester.widget<ElevatedButton>(
      find.byKey(const Key('p9-rating-submit')),
    );
    expect(button.onPressed, isNull);

    await tester.tap(find.byKey(const Key('p9-rating-star-5')));
    await tester.pump();

    final enabledButton = tester.widget<ElevatedButton>(
      find.byKey(const Key('p9-rating-submit')),
    );
    expect(enabledButton.onPressed, isNotNull);
  });

  testWidgets('Valid rating submits and displays success', (tester) async {
    await openScreen(tester);

    await tester.tap(find.byKey(const Key('p9-rating-star-5')));
    await tester.enterText(
      find.byKey(const Key('p9-rating-comment')),
      'Excellent driver',
    );

    await tester.tap(find.byKey(const Key('p9-rating-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('p9-rating-success')), findsOneWidget);
    expect(controller.hasSubmitted('trip-1'), isTrue);

    final history = await repository.listMyRatings();
    expect(history.single.stars, 5);
    expect(history.single.comment, 'Excellent driver');
  });

  testWidgets('Already-rated trip cannot be submitted again', (tester) async {
    await controller.submit(tripId: 'trip-1', stars: 4);

    await openScreen(tester);

    final button = tester.widget<ElevatedButton>(
      find.byKey(const Key('p9-rating-submit')),
    );
    expect(button.onPressed, isNull);

    final history = await repository.listMyRatings();
    expect(history, hasLength(1));
  });

  testWidgets('Submission error is visible and retry succeeds', (tester) async {
    await openScreen(tester);

    repository.nextFailure = RatingFailure.unavailable;

    await tester.tap(find.byKey(const Key('p9-rating-star-4')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('p9-rating-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('p9-rating-error')), findsOneWidget);

    await tester.tap(find.byKey(const Key('p9-rating-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('p9-rating-success')), findsOneWidget);
  });

  testWidgets('Session expiry blocks further rating submission',
      (tester) async {
    await openScreen(tester);

    repository.nextFailure = RatingFailure.sessionExpired;

    await tester.tap(find.byKey(const Key('p9-rating-star-5')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('p9-rating-submit')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('p9-rating-session-expired')),
      findsOneWidget,
    );

    final button = tester.widget<ElevatedButton>(
      find.byKey(const Key('p9-rating-submit')),
    );
    expect(button.onPressed, isNull);
  });
}
