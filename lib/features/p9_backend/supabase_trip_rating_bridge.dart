import 'dart:convert';

import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_backend/engagement_actor_source.dart';
import 'package:ridex/features/p9_backend/rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart'
    as engagement;
import 'package:ridex/features/p9_engagement/trip_rating_pagination.dart'
    as engagement_paging;

/// Adapts Sanad's rating API to the persisted P9-Y03 contract.
/// `listMyRatings` drains at most 1,000 rows and fails if another page exists;
/// it never returns a partial history as though it were complete.
final class SupabaseTripRatingBridge
    implements engagement_paging.PagedTripRatingRepository {
  SupabaseTripRatingBridge({
    required RatingRepository backend,
    required EngagementActorSource actors,
  })  : _backend = backend,
        _actors = actors;

  static const _historyPageSize = 100;
  static const _historyPageCap = 10;
  static const _cursorLimit = 512;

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

  @override
  Future<engagement_paging.TripRatingPage> listRatingsPage({
    String? cursor,
    int pageSize = 20,
  }) async {
    if (pageSize < 1 || pageSize > 100) {
      throw const engagement.RatingException(
        engagement.RatingFailure.unavailable,
      );
    }
    final decodedCursor = _decodeCursor(cursor);
    final actor = await _readActor();
    final scope = switch (actor.role) {
      RideRole.rider => RatingHistoryScope.submitted,
      RideRole.driver => RatingHistoryScope.received,
      RideRole.admin => throw const engagement.RatingException(
          engagement.RatingFailure.unauthorized,
        ),
    };

    try {
      final page = await _backend.listHistory(
        actor.userId,
        scope,
        limit: pageSize,
        cursor: decodedCursor,
      );
      _validatePagedHistory(
        page.items,
        pageSize: pageSize,
        cursor: decodedCursor,
        actorId: actor.userId,
        scope: scope,
      );
      final next = page.nextCursor;
      if (next == null) {
        await _verifyUnchanged(actor, actor.role);
        return engagement_paging.TripRatingPage(
          items: page.items.map(_toEngagement).toList(growable: false),
          nextCursor: null,
        );
      }
      final last = page.items.last;
      if (page.items.length != pageSize ||
          !next.createdAt.isAtSameMomentAs(last.createdAt) ||
          next.id != last.id) {
        _unavailable();
      }
      final encodedNext = _encodeCursor(next);
      if (encodedNext == cursor) _unavailable();
      await _verifyUnchanged(actor, actor.role);
      return engagement_paging.TripRatingPage(
        items: page.items.map(_toEngagement).toList(growable: false),
        nextCursor: encodedNext,
      );
    } on engagement.RatingException {
      rethrow;
    } on RatingAdapterException catch (error) {
      await _verifyAfterFailure(actor, actor.role);
      throw _mapRatingFailure(error.failure);
    } on EngagementActorReadException catch (error) {
      throw _mapActorFailure(error.failure);
    } on Object {
      await _verifyAfterFailure(actor, actor.role);
      throw const engagement.RatingException(
        engagement.RatingFailure.unavailable,
      );
    }
  }

  RatingCursor? _decodeCursor(String? cursor) {
    if (cursor == null) return null;
    try {
      if (cursor.isEmpty ||
          cursor.length > _cursorLimit ||
          !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(cursor)) {
        _unavailable();
      }
      final value = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(cursor))),
      );
      if (value is! Map<String, dynamic> ||
          value.length != 3 ||
          value['v'] != 1 ||
          value['createdAt'] is! String ||
          value['id'] is! String) {
        _unavailable();
      }
      final id = value['id'] as String;
      if (!_isUuid(id)) _unavailable();
      final createdAt = DateTime.parse(value['createdAt'] as String).toUtc();
      final decoded = RatingCursor(createdAt: createdAt, id: id.toLowerCase());
      if (_encodeCursor(decoded) != cursor) _unavailable();
      return decoded;
    } on engagement.RatingException {
      rethrow;
    } on Object {
      _unavailable();
    }
  }

  String _encodeCursor(RatingCursor cursor) => base64Url
      .encode(utf8.encode(jsonEncode({
        'v': 1,
        'createdAt': cursor.createdAt.toUtc().toIso8601String(),
        'id': cursor.id.toLowerCase(),
      })))
      .replaceAll('=', '');

  void _validatePagedHistory(
    List<BackendRating> items, {
    required int pageSize,
    required RatingCursor? cursor,
    required String actorId,
    required RatingHistoryScope scope,
  }) {
    if (items.length > pageSize) _unavailable();
    final seenIds = <String>{};
    final seenTrips = <String>{};
    DateTime? previousAt = cursor?.createdAt;
    String? previousId = cursor?.id;
    for (final rating in items) {
      if (!_isUuid(rating.id) ||
          !_isUuid(rating.tripId) ||
          rating.score < 1 ||
          rating.score > 5 ||
          !seenIds.add(rating.id) ||
          !seenTrips.add(rating.tripId)) {
        _unavailable();
      }
      final ownerMatches = switch (scope) {
        RatingHistoryScope.submitted => rating.raterUserId == actorId,
        RatingHistoryScope.received => rating.rateeUserId == actorId,
      };
      if (!ownerMatches) _unavailable();
      if (previousAt != null && previousId != null) {
        final sameTime = rating.createdAt.isAtSameMomentAs(previousAt);
        if (rating.createdAt.isAfter(previousAt) ||
            (sameTime && rating.id.compareTo(previousId) >= 0)) {
          _unavailable();
        }
      }
      previousAt = rating.createdAt;
      previousId = rating.id;
    }
  }

  engagement.RatingException _mapRatingFailure(RatingFailure failure) =>
      engagement.RatingException(switch (failure) {
        RatingFailure.duplicate => engagement.RatingFailure.alreadyRated,
        RatingFailure.validation => engagement.RatingFailure.invalidRating,
        RatingFailure.unauthorized => engagement.RatingFailure.unauthorized,
        RatingFailure.expired => engagement.RatingFailure.sessionExpired,
        RatingFailure.unavailable => engagement.RatingFailure.unavailable,
      });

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
