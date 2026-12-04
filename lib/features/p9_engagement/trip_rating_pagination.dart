import 'trip_rating_contract.dart';

class TripRatingPage {
  TripRatingPage({
    required List<TripRating> items,
    required this.nextCursor,
  }) : items = List.unmodifiable(items);

  final List<TripRating> items;
  final String? nextCursor;

  bool get hasMore => nextCursor != null;
}

abstract interface class PagedTripRatingRepository
    implements TripRatingRepository {
  Future<TripRatingPage> listRatingsPage({
    String? cursor,
    int pageSize = 20,
  });
}
