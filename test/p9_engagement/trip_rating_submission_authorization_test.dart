import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/fake_trip_rating_repository.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';
import 'package:ridex/features/p9_engagement/trip_rating_submission_screen.dart';

void main() {
  for (final failure in [
    RatingFailure.unauthorized,
    RatingFailure.sessionExpired,
  ]) {
    testWidgets('Rating submission distinguishes $failure', (tester) async {
      final repository = FakeTripRatingRepository(
        currentRiderId: 'rider-1',
        completedTrips: {
          'trip-1': const FakeCompletedTrip(
            riderId: 'rider-1',
            driverId: 'driver-1',
          ),
        },
      );

      final controller = TripRatingController(repository: repository);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: TripRatingSubmissionScreen(
            controller: controller,
            tripId: 'trip-1',
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('p9-rating-star-5')));
      await tester.pump();

      repository.nextFailure = failure;

      await tester.tap(find.byKey(const Key('p9-rating-submit')));
      await tester.pumpAndSettle();

      final unauthorized = failure == RatingFailure.unauthorized;

      expect(controller.accessDenied, unauthorized);
      expect(controller.sessionExpired, !unauthorized);

      expect(
        find.byKey(const Key('p9-rating-unauthorized')),
        unauthorized ? findsOneWidget : findsNothing,
      );

      expect(
        find.byKey(const Key('p9-rating-session-expired')),
        unauthorized ? findsNothing : findsOneWidget,
      );

      expect(
        find.byKey(const Key('p9-rating-success')),
        findsNothing,
      );

      final submitButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('p9-rating-submit')),
      );
      expect(submitButton.onPressed, isNull);

      final commentField = tester.widget<TextField>(
        find.byKey(const Key('p9-rating-comment')),
      );
      expect(commentField.enabled, isFalse);

      final starButton = tester.widget<IconButton>(
        find.byKey(const Key('p9-rating-star-5')),
      );
      expect(starButton.onPressed, isNull);
    });
  }
}
