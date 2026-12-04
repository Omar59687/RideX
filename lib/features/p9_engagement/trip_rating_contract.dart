enum RatingFailure {
  unauthorized,
  sessionExpired,
  tripNotCompleted,
  alreadyRated,
  invalidRating,
  unavailable,
}

class RatingException implements Exception {
  const RatingException(this.failure);

  final RatingFailure failure;
}

class TripRating {
  const TripRating({
    required this.id,
    required this.tripId,
    required this.riderId,
    required this.driverId,
    required this.stars,
    required this.createdAt,
    this.comment,
  });

  final String id;
  final String tripId;
  final String riderId;
  final String driverId;
  final int stars;
  final String? comment;
  final DateTime createdAt;
}

class SubmitTripRatingRequest {
  const SubmitTripRatingRequest({
    required this.tripId,
    required this.stars,
    this.comment,
  });

  final String tripId;
  final int stars;
  final String? comment;
}

abstract interface class TripRatingRepository {
  Future<TripRating> submitRating(SubmitTripRatingRequest request);

  Future<List<TripRating>> listMyRatings();
}
