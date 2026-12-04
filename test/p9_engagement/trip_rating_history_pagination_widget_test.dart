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
      completedTrips: {},
      seed: [
        for (var i = 1; i <= 45; i++)
          TripRating(
            id: 'rating-$i',
            tripId: 'trip-$i',
            riderId: 'rider-1',
            driverId: 'driver-$i',
            stars: 5,
            createdAt: DateTime.utc(2026, 12, 3, 10, i),
          ),
      ],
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

  testWidgets('Load More appends rating history', (tester) async {
    await openScreen(tester);

    expect(controller.ratings, hasLength(20));
    expect(controller.hasMoreHistory, isTrue);

    await tester.tap(
      find.byKey(const Key('p9-rating-history-load-more')),
    );
    await tester.pumpAndSettle();

    expect(controller.ratings, hasLength(40));
    expect(controller.hasMoreHistory, isTrue);

    final ids = controller.ratings.map((r) => r.id).toSet();
    expect(ids, hasLength(40));
  });

  testWidgets('Load More failure shows Retry and recovers', (tester) async {
    await openScreen(tester);

    repository.nextFailure = RatingFailure.unavailable;

    await tester.tap(
      find.byKey(const Key('p9-rating-history-load-more')),
    );
    await tester.pumpAndSettle();

    expect(controller.ratings, hasLength(20));
    expect(controller.historyLoadMoreFailed, isTrue);

    expect(
      find.byKey(const Key('p9-rating-history-load-more-error')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const Key('p9-rating-history-load-more')),
    );
    await tester.pumpAndSettle();

    expect(controller.ratings, hasLength(40));
    expect(controller.historyLoadMoreFailed, isFalse);
  });

  testWidgets('Load More disappears after final page', (tester) async {
    await openScreen(tester);

    await tester.tap(
      find.byKey(const Key('p9-rating-history-load-more')),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('p9-rating-history-load-more')),
    );
    await tester.pumpAndSettle();

    expect(controller.ratings, hasLength(45));
    expect(controller.hasMoreHistory, isFalse);

    expect(
      find.byKey(const Key('p9-rating-history-load-more')),
      findsNothing,
    );
  });
}
