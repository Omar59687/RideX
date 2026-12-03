import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_backend/engagement_actor_source.dart';
import 'package:ridex/features/p9_backend/rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart'
    as engagement;

/// Adapts Sanad's rating API to the persisted P9-Y03 contract.
/// `listMyRatings` drains at most 1,000 rows and fails if another page exists;
/// it never returns a partial history as though it were complete.
final class SupabaseTripRatingBridge
    implements engagement.TripRatingRepository {
  SupabaseTripRatingBridge({
    required RatingRepository backend,
    required EngagementActorSource actors,
  })  : _backend = backend,
        _actors = actors;

  static const _historyPageSize = 100;
  static const _historyPageCap = 10;

  final RatingRepository _backend;
  final EngagementActorSource _actors;

  @override
  Future<engagement.TripRating> submitRating(
    engagement.SubmitTripRatingRequest request,
  ) async {
    final comment = request.comment?.trim();
    if (!_isUuid(request.tripId) ||
        request.stars < 1 ||
        request.stars > 5 ||
        (comment != null && comment.length > 1000)) {
      throw const engagement.RatingException(
        engagement.RatingFailure.invalidRating,
      );
    }

    final actor = await _readActor(allowedRole: RideRole.rider);
    try {
      final persisted = await _backend.submitRating(
        actor.userId,
        RatingDraft(
          tripId: request.tripId,
          score: request.stars,
          comment: comment,
        ),
      );
      await _verifyUnchanged(actor, RideRole.rider);
      if (persisted.raterUserId != actor.userId ||
          persisted.tripId != request.tripId ||
          persisted.score != request.stars) {
        throw const engagement.RatingException(
          engagement.RatingFailure.unavailable,
        );
      }
      return _toEngagement(persisted);
    } on engagement.RatingException {
      rethrow;
    } on RatingAdapterException catch (error) {
      await _verifyAfterFailure(actor, RideRole.rider);
      throw engagement.RatingException(switch (error.failure) {
        RatingFailure.duplicate => engagement.RatingFailure.alreadyRated,
        RatingFailure.validation => engagement.RatingFailure.invalidRating,
        RatingFailure.unauthorized => engagement.RatingFailure.unauthorized,
        RatingFailure.expired => engagement.RatingFailure.sessionExpired,
        RatingFailure.unavailable => engagement.RatingFailure.unavailable,
      });
    } on EngagementActorReadException catch (error) {
      throw _mapActorFailure(error.failure);
    } on Object {
      await _verifyAfterFailure(actor, RideRole.rider);
      throw const engagement.RatingException(
        engagement.RatingFailure.unavailable,
      );
    }
  }

  @override
  Future<List<engagement.TripRating>> listMyRatings() async {
    final actor = await _readActor();
    final scope = switch (actor.role) {
      RideRole.rider => RatingHistoryScope.submitted,
      RideRole.driver => RatingHistoryScope.received,
      RideRole.admin => throw const engagement.RatingException(
          engagement.RatingFailure.unauthorized,
        ),
    };

    try {
      final all = <engagement.TripRating>[];
      final seenIds = <String>{};
      final seenTrips = <String>{};
      RatingCursor? cursor;
      for (var pageNumber = 0; pageNumber < _historyPageCap; pageNumber++) {
        final page = await _backend.listHistory(
          actor.userId,
          scope,
          limit: _historyPageSize,
          cursor: cursor,
        );
        if (page.items.length > _historyPageSize) _unavailable();
        _validatePage(page.items, cursor, seenIds);
        for (final item in page.items) {
          if (!seenTrips.add(item.tripId)) _unavailable();
          all.add(_toEngagement(item));
        }
        final next = page.nextCursor;
        if (next == null) {
          await _verifyUnchanged(actor, actor.role);
          return List.unmodifiable(all);
        }
        if (page.items.length != _historyPageSize || page.items.isEmpty) {
          _unavailable();
        }
        final last = page.items.last;
        if (!next.createdAt.isAtSameMomentAs(last.createdAt) ||
            next.id != last.id ||
            (cursor?.createdAt.isAtSameMomentAs(next.createdAt) == true &&
                cursor?.id == next.id)) {
          _unavailable();
        }
        cursor = next;
      }
      // A remaining cursor means the API cannot safely claim this unpaged
      // interface received the entire history.
      _unavailable();
    } on engagement.RatingException {
      rethrow;
    } on RatingAdapterException catch (error) {
      await _verifyAfterFailure(actor, actor.role);
      throw engagement.RatingException(switch (error.failure) {
        RatingFailure.duplicate => engagement.RatingFailure.alreadyRated,
        RatingFailure.validation => engagement.RatingFailure.invalidRating,
        RatingFailure.unauthorized => engagement.RatingFailure.unauthorized,
        RatingFailure.expired => engagement.RatingFailure.sessionExpired,
        RatingFailure.unavailable => engagement.RatingFailure.unavailable,
      });
    } on EngagementActorReadException catch (error) {
      throw _mapActorFailure(error.failure);
    } on Object {
      await _verifyAfterFailure(actor, actor.role);
      throw const engagement.RatingException(
        engagement.RatingFailure.unavailable,
      );
    }
  }

  Future<VerifiedEngagementActor> _readActor({RideRole? allowedRole}) async {
    try {
      final actor = await _actors.readCurrentActor();
      if (actor.role == RideRole.admin ||
          (allowedRole != null && actor.role != allowedRole)) {
        throw const engagement.RatingException(
          engagement.RatingFailure.unauthorized,
        );
      }
      return actor;
    } on engagement.RatingException {
      rethrow;
    } on EngagementActorReadException catch (error) {
      throw _mapActorFailure(error.failure);
    } on Object {
      throw const engagement.RatingException(
        engagement.RatingFailure.unavailable,
      );
    }
  }

  Future<void> _verifyUnchanged(
    VerifiedEngagementActor original,
    RideRole expectedRole,
  ) async {
    final current = await _readActor(allowedRole: expectedRole);
    if (current.userId != original.userId ||
        current.sessionId != original.sessionId ||
        current.role != original.role) {
      throw const engagement.RatingException(
        engagement.RatingFailure.sessionExpired,
      );
    }
  }

  Future<void> _verifyAfterFailure(
    VerifiedEngagementActor original,
    RideRole expectedRole,
  ) async {
    try {
      await _verifyUnchanged(original, expectedRole);
    } on engagement.RatingException catch (error) {
      if (error.failure == engagement.RatingFailure.sessionExpired ||
          error.failure == engagement.RatingFailure.unauthorized) {
        rethrow;
      }
    }
  }

  engagement.RatingException _mapActorFailure(
    EngagementActorReadFailure failure,
  ) =>
      engagement.RatingException(switch (failure) {
        EngagementActorReadFailure.unauthorized =>
          engagement.RatingFailure.unauthorized,
        EngagementActorReadFailure.sessionExpired =>
          engagement.RatingFailure.sessionExpired,
        EngagementActorReadFailure.unavailable =>
          engagement.RatingFailure.unavailable,
      });

  engagement.TripRating _toEngagement(BackendRating rating) =>
      engagement.TripRating(
        id: rating.id,
        tripId: rating.tripId,
        riderId: rating.raterUserId,
        driverId: rating.rateeUserId,
        stars: rating.score,
        comment: rating.comment,
        createdAt: rating.createdAt,
      );

  void _validatePage(
    List<BackendRating> items,
    RatingCursor? cursor,
    Set<String> seenIds,
  ) {
    DateTime? previousAt = cursor?.createdAt;
    String? previousId = cursor?.id;
    for (final item in items) {
      if (!seenIds.add(item.id)) _unavailable();
      if (previousAt != null && previousId != null) {
        final sameTime = item.createdAt.isAtSameMomentAs(previousAt);
        if (item.createdAt.isAfter(previousAt) ||
            (sameTime && item.id.compareTo(previousId) >= 0)) {
          _unavailable();
        }
      }
      previousAt = item.createdAt;
      previousId = item.id;
    }
  }

  bool _isUuid(String value) => RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
      .hasMatch(value);

  Never _unavailable() => throw const engagement.RatingException(
        engagement.RatingFailure.unavailable,
      );
}
