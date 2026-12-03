import 'dart:convert';

import 'package:ridex/features/p9_backend/rating_contract.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class RatingTransport {
  String? get currentUserId;
  String? get currentSessionId;
  bool get hasValidSession;
  Future<Map<String, dynamic>> submit({required RatingDraft draft});
  Future<List<Map<String, dynamic>>> list({
    required RatingHistoryScope scope,
    required int limit,
    RatingCursor? cursor,
  });
  Future<Map<String, dynamic>> get(String ratingId);
}

final class SupabaseRatingTransport implements RatingTransport {
  SupabaseRatingTransport(this._client);

  final SupabaseClient _client;

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  String? get currentSessionId {
    final token = _client.auth.currentSession?.accessToken;
    if (token == null) return null;
    try {
      final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1]))),
      ) as Map<String, dynamic>;
      return claims['session_id'] as String?;
    } on Object {
      return null;
    }
  }

  @override
  bool get hasValidSession {
    final session = _client.auth.currentSession;
    return session != null && !session.isExpired && currentSessionId != null;
  }

  @override
  Future<Map<String, dynamic>> submit({required RatingDraft draft}) async =>
      _row(await _client.rpc('rider_create_rating', params: {
        'target_trip_id': draft.tripId,
        'requested_score': draft.score,
        'requested_comment': draft.normalizedComment,
        'requested_feedback_tags': draft.normalizedFeedbackTags,
      }));

  @override
  Future<List<Map<String, dynamic>>> list({
    required RatingHistoryScope scope,
    required int limit,
    RatingCursor? cursor,
  }) async =>
      _rows(await _client.rpc('user_list_ratings', params: {
        'requested_scope': scope.name,
        'requested_limit': limit,
        'cursor_created_at': cursor?.createdAt.toUtc().toIso8601String(),
        'cursor_id': cursor?.id,
      }));

  @override
  Future<Map<String, dynamic>> get(String ratingId) async =>
      _row(await _client.rpc('user_get_rating', params: {
        'target_rating_id': ratingId,
      }));

  List<Map<String, dynamic>> _rows(Object? value) => (value as List<dynamic>)
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList(growable: false);

  Map<String, dynamic> _row(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.length == 1 && value.single is Map) {
      return Map<String, dynamic>.from(value.single as Map);
    }
    throw const FormatException('Unexpected rating response.');
  }
}

final class SupabaseRatingAdapter implements RatingRepository {
  SupabaseRatingAdapter(this._transport);

  final RatingTransport _transport;

  @override
  Future<BackendRating> submitRating(String riderId, RatingDraft draft) async {
    if (draft.validationFailure != null) {
      throw const RatingAdapterException(RatingFailure.validation);
    }
    return _run(
        riderId, () async => _parse(await _transport.submit(draft: draft)));
  }

  @override
  Future<RatingPage> listHistory(
    String userId,
    RatingHistoryScope scope, {
    int limit = 20,
    RatingCursor? cursor,
  }) async {
    if (limit < 1 || limit > 100) {
      throw const RatingAdapterException(RatingFailure.validation);
    }
    return _run(userId, () async {
      final rows =
          await _transport.list(scope: scope, limit: limit, cursor: cursor);
      return RatingPage(
        items: rows.map(_parse).toList(growable: false),
        limit: limit,
      );
    });
  }

  @override
  Future<BackendRating> getRating(String userId, String ratingId) =>
      _run(userId, () async => _parse(await _transport.get(ratingId)));

  Future<T> _run<T>(String userId, Future<T> Function() operation) async {
    final sessionId = _requireSession(userId);
    try {
      final result = await operation();
      _requireSameSession(userId, sessionId);
      return result;
    } on RatingAdapterException {
      rethrow;
    } on Object catch (error) {
      if (!_transport.hasValidSession ||
          _transport.currentUserId != userId ||
          _transport.currentSessionId != sessionId ||
          error is AuthException ||
          (error is PostgrestException &&
              const {'PGRST301', 'PGRST302', 'PGRST303', '28000', '28P01'}
                  .contains(error.code))) {
        throw const RatingAdapterException(RatingFailure.expired);
      }
      if (error is PostgrestException) {
        if (error.code == 'PT409') {
          throw const RatingAdapterException(RatingFailure.duplicate);
        }
        if (const {'22023', '22P02'}.contains(error.code)) {
          throw const RatingAdapterException(RatingFailure.validation);
        }
        if (const {'42501', '401', '403'}.contains(error.code)) {
          throw const RatingAdapterException(RatingFailure.unauthorized);
        }
      }
      throw const RatingAdapterException(RatingFailure.unavailable);
    }
  }

  String _requireSession(String userId) {
    if (!_transport.hasValidSession ||
        _transport.currentUserId != userId ||
        _transport.currentSessionId == null) {
      throw const RatingAdapterException(RatingFailure.expired);
    }
    return _transport.currentSessionId!;
  }

  void _requireSameSession(String userId, String sessionId) {
    if (!_transport.hasValidSession ||
        _transport.currentUserId != userId ||
        _transport.currentSessionId != sessionId) {
      throw const RatingAdapterException(RatingFailure.expired);
    }
  }

  BackendRating _parse(Map<String, dynamic> row) {
    try {
      final tags = row['feedback_tags'] as List<dynamic>;
      return BackendRating(
        id: row['id'] as String,
        tripId: row['trip_id'] as String,
        raterUserId: row['rater_user_id'] as String,
        rateeUserId: row['ratee_user_id'] as String,
        score: (row['score'] as num).toInt(),
        comment: row['comment'] as String?,
        feedbackTags: tags.cast<String>(),
        createdAt: DateTime.parse(row['created_at'] as String).toUtc(),
      );
    } on Object {
      throw const RatingAdapterException(RatingFailure.unavailable);
    }
  }
}
