import 'trip_rating_contract.dart';
import 'trip_rating_pagination.dart';

class FakeCompletedTrip {
  const FakeCompletedTrip({
    required this.riderId,
    required this.driverId,
  });

  final String riderId;
  final String driverId;
}

class FakeTripRatingRepository implements PagedTripRatingRepository {
  FakeTripRatingRepository({
    required this.currentRiderId,
    required this.completedTrips,
    List<TripRating>? seed,
  }) : _ratings = [...?seed];

  final String currentRiderId;

  // Canonical trip ID -> completed trip participants.
  final Map<String, FakeCompletedTrip> completedTrips;

  final List<TripRating> _ratings;

  RatingFailure? nextFailure;
  int _nextId = 1;

  void _checkFailure() {
    final error = nextFailure;
    nextFailure = null;

    if (error != null) {
      throw RatingException(error);
    }
  }

  @override
  Future<TripRating> submitRating(
    SubmitTripRatingRequest request,
  ) async {
    _checkFailure();

    if (request.stars < 1 || request.stars > 5) {
      throw const RatingException(RatingFailure.invalidRating);
    }

    final trip = completedTrips[request.tripId];

    if (trip == null) {
      throw const RatingException(RatingFailure.tripNotCompleted);
    }

    if (trip.riderId != currentRiderId) {
      throw const RatingException(RatingFailure.unauthorized);
    }

    if (_ratings.any(
      (rating) =>
          rating.tripId == request.tripId && rating.riderId == currentRiderId,
    )) {
      throw const RatingException(RatingFailure.alreadyRated);
    }

    final rating = TripRating(
      id: 'rating-${_nextId++}',
      tripId: request.tripId,
      riderId: trip.riderId,
      driverId: trip.driverId,
      stars: request.stars,
      comment: request.comment,
      createdAt: DateTime.now().toUtc(),
    );

    _ratings.add(rating);

    return rating;
  }

  @override
  Future<TripRatingPage> listRatingsPage({
    String? cursor,
    int pageSize = 20,
  }) async {
    _checkFailure();

    if (pageSize < 1 || pageSize > 100) {
      throw const RatingException(RatingFailure.unavailable);
    }

    final offset = cursor == null ? 0 : int.tryParse(cursor);

    if (offset == null ||
        offset < 0 ||
        (cursor != null && offset.toString() != cursor)) {
      throw const RatingException(RatingFailure.unavailable);
    }

    final all =
        _ratings.where((rating) => rating.riderId == currentRiderId).toList();

    all.sort((a, b) {
      final byDate = b.createdAt.compareTo(a.createdAt);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

    if (offset > all.length) {
      throw const RatingException(RatingFailure.unavailable);
    }

    final end = offset + pageSize > all.length ? all.length : offset + pageSize;

    return TripRatingPage(
      items: all.sublist(offset, end),
      nextCursor: end < all.length ? '$end' : null,
    );
  }

  @override
  Future<List<TripRating>> listMyRatings() async {
    _checkFailure();

    final result =
        _ratings.where((rating) => rating.riderId == currentRiderId).toList();

    result.sort((a, b) {
      final byDate = b.createdAt.compareTo(a.createdAt);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

    return List.unmodifiable(result);
  }
}
