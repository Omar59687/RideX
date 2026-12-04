import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/fake_trip_rating_repository.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';
import 'package:ridex/features/p9_engagement/trip_rating_history_screen.dart';

void main() {
  for (final failure in [
    RatingFailure.unauthorized,
    RatingFailure.sessionExpired,
  ]) {
    testWidgets(
      'Rating history distinguishes $failure',
      (tester) async {
        final repository = FakeTripRatingRepository(
          currentRiderId: 'rider-1',
          completedTrips: {},
        );

        repository.nextFailure = failure;

        final controller = TripRatingController(
          repository: repository,
        );

        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: TripRatingHistoryScreen(controller: controller),
          ),
        );

        await tester.pumpAndSettle();

        if (failure == RatingFailure.unauthorized) {
          expect(controller.accessDenied, isTrue);
          expect(controller.sessionExpired, isFalse);
          expect(
            find.byKey(
              const Key('p9-rating-history-unauthorized'),
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(
              const Key('p9-rating-history-session-expired'),
            ),
            findsNothing,
          );
        } else {
          expect(controller.sessionExpired, isTrue);
          expect(controller.accessDenied, isFalse);
          expect(
            find.byKey(
              const Key('p9-rating-history-session-expired'),
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(
              const Key('p9-rating-history-unauthorized'),
            ),
            findsNothing,
          );
        }

        expect(controller.ratings, isEmpty);
        expect(
          find.byKey(const Key('p9-rating-history-list')),
          findsNothing,
        );
      },
    );
  }
}
