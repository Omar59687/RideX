import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/fake_trip_rating_repository.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';
import 'package:ridex/features/p9_engagement/trip_rating_history_screen.dart';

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
        home: TripRatingHistoryScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Displays authorized rating history', (tester) async {
    await repository.submitRating(
      const SubmitTripRatingRequest(
        tripId: 'trip-1',
        stars: 5,
        comment: 'Excellent driver',
      ),
    );

    await openScreen(tester);

    expect(find.text('My Trip Ratings'), findsOneWidget);
    expect(find.text('Trip: trip-1'), findsOneWidget);
    expect(find.text('Excellent driver'), findsOneWidget);
    expect(find.byKey(const Key('p9-rating-history-list')), findsOneWidget);
  });

  testWidgets('Empty history shows empty state', (tester) async {
    await openScreen(tester);

    expect(
      find.byKey(const Key('p9-rating-history-empty')),
      findsOneWidget,
    );
  });

  testWidgets('History failure displays error', (tester) async {
    repository.nextFailure = RatingFailure.unavailable;

    await openScreen(tester);

    expect(controller.historyStatus, RatingHistoryStatus.error);
    expect(
      find.byKey(const Key('p9-rating-history-error')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('p9-rating-history-retry')),
      findsOneWidget,
    );
  });

  testWidgets('Retry recovers from history failure', (tester) async {
    repository.nextFailure = RatingFailure.unavailable;

    await openScreen(tester);

    await tester.tap(
      find.byKey(const Key('p9-rating-history-retry')),
    );
    await tester.pumpAndSettle();

    expect(controller.historyStatus, RatingHistoryStatus.ready);
    expect(
      find.byKey(const Key('p9-rating-history-empty')),
      findsOneWidget,
    );
  });

  testWidgets('Expired session hides rating history', (tester) async {
    repository.nextFailure = RatingFailure.sessionExpired;

    await openScreen(tester);

    expect(controller.sessionExpired, isTrue);
    expect(
      find.byKey(const Key('p9-rating-history-session-expired')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('p9-rating-history-list')),
      findsNothing,
    );
  });
}
