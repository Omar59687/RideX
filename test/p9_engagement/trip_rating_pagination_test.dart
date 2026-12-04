import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/fake_trip_rating_repository.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';

void main() {
  late FakeTripRatingRepository repository;

  setUp(() {
    repository = FakeTripRatingRepository(
      currentRiderId: 'rider-1',
      completedTrips: {},
      seed: [
        for (var i = 1; i <= 25; i++)
          TripRating(
            id: 'rating-$i',
            tripId: 'trip-$i',
            riderId: 'rider-1',
            driverId: 'driver-$i',
            stars: 5,
            createdAt: DateTime.utc(2026, 12, 3, 10, i),
          ),
        TripRating(
          id: 'private-rating',
          tripId: 'private-trip',
          riderId: 'rider-2',
          driverId: 'driver-99',
          stars: 3,
          createdAt: DateTime.utc(2026, 12, 3, 12),
        ),
      ],
    );
  });

  test('First page returns 10 ratings and next cursor', () async {
    final page = await repository.listRatingsPage(pageSize: 10);

    expect(page.items, hasLength(10));
    expect(page.items.first.id, 'rating-25');
    expect(page.nextCursor, '10');
    expect(page.hasMore, isTrue);
  });

  test('Second page continues without duplicates', () async {
    final first = await repository.listRatingsPage(pageSize: 10);

    final second = await repository.listRatingsPage(
      cursor: first.nextCursor,
      pageSize: 10,
    );

    expect(second.items, hasLength(10));
    expect(second.items.first.id, 'rating-15');
    expect(second.nextCursor, '20');

    final firstIds = first.items.map((item) => item.id).toSet();
    final secondIds = second.items.map((item) => item.id).toSet();

    expect(firstIds.intersection(secondIds), isEmpty);
  });

  test('Last page has no next cursor', () async {
    final page = await repository.listRatingsPage(
      cursor: '20',
      pageSize: 10,
    );

    expect(page.items, hasLength(5));
    expect(page.hasMore, isFalse);
    expect(page.nextCursor, isNull);
  });

  test('Pagination never exposes another Rider ratings', () async {
    final page = await repository.listRatingsPage(pageSize: 100);

    expect(page.items, hasLength(25));
    expect(
      page.items.every((rating) => rating.riderId == 'rider-1'),
      isTrue,
    );
    expect(
      page.items.any((rating) => rating.id == 'private-rating'),
      isFalse,
    );
  });

  test('Invalid cursors and page sizes are rejected', () async {
    for (final cursor in ['abc', '-1', '999', '01']) {
      await expectLater(
        repository.listRatingsPage(cursor: cursor),
        throwsA(
          isA<RatingException>().having(
            (error) => error.failure,
            'failure',
            RatingFailure.unavailable,
          ),
        ),
      );
    }

    for (final size in [0, -1, 101]) {
      await expectLater(
        repository.listRatingsPage(pageSize: size),
        throwsA(isA<RatingException>()),
      );
    }
  });

  test('Failed page request can be retried', () async {
    repository.nextFailure = RatingFailure.unavailable;

    await expectLater(
      repository.listRatingsPage(pageSize: 10),
      throwsA(isA<RatingException>()),
    );

    final page = await repository.listRatingsPage(pageSize: 10);

    expect(page.items, hasLength(10));
    expect(page.hasMore, isTrue);
  });
}
