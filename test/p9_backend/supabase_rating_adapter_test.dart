import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_backend/rating_contract.dart';
import 'package:ridex/features/p9_backend/supabase_rating_adapter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late _FakeRatingTransport transport;
  late SupabaseRatingAdapter adapter;

  setUp(() {
    transport = _FakeRatingTransport();
    adapter = SupabaseRatingAdapter(transport);
  });

  test('submits a validated draft and returns persisted identities', () async {
    final rating = await adapter.submitRating(
      'rider-1',
      RatingDraft(
        tripId: 'trip-1',
        score: 5,
        comment: '  Great trip  ',
        feedbackTags: const ['safe_driver', 'clean_car'],
      ),
    );

    expect(rating.id, 'rating-1');
    expect(rating.raterUserId, 'rider-1');
    expect(rating.rateeUserId, 'driver-1');
    expect(rating.comment, 'Great trip');
    expect(transport.submittedDraft?.normalizedComment, 'Great trip');
  });

  test('rejects invalid score, comment, tags and page bound before RPC',
      () async {
    for (final draft in [
      RatingDraft(tripId: 'trip-1', score: 0),
      RatingDraft(tripId: 'trip-1', score: 6),
      RatingDraft(tripId: 'trip-1', score: 5, comment: 'x' * 1001),
      RatingDraft(tripId: 'trip-1', score: 5, feedbackTags: const ['Bad tag']),
      RatingDraft(
        tripId: 'trip-1',
        score: 5,
        feedbackTags: List.filled(11, 'valid_tag'),
      ),
    ]) {
      await expectLater(
        adapter.submitRating('rider-1', draft),
        throwsA(
          isA<RatingAdapterException>().having(
            (error) => error.failure,
            'failure',
            RatingFailure.validation,
          ),
        ),
      );
    }
    await expectLater(
      adapter.listHistory('rider-1', RatingHistoryScope.submitted, limit: 101),
      throwsA(isA<RatingAdapterException>()),
    );
    expect(transport.submitCalls, 0);
    expect(transport.listCalls, 0);
  });

  test('maps typed duplicate conflict without treating it as success',
      () async {
    transport.error = const PostgrestException(
      message: 'rating_duplicate',
      code: 'PT409',
    );

    await expectLater(
      adapter.submitRating(
        'rider-1',
        RatingDraft(tripId: 'trip-1', score: 2),
      ),
      throwsA(
        isA<RatingAdapterException>().having(
          (error) => error.failure,
          'failure',
          RatingFailure.duplicate,
        ),
      ),
    );
  });

  test('reads actual submitted or received history with cursor', () async {
    final page = await adapter.listHistory(
      'rider-1',
      RatingHistoryScope.submitted,
      limit: 1,
    );

    expect(page.items.single.id, 'rating-1');
    expect(page.nextCursor?.id, 'rating-1');
    transport.userId = 'driver-1';
    final next = await adapter.listHistory(
      'driver-1',
      RatingHistoryScope.received,
      limit: 1,
      cursor: page.nextCursor,
    );
    expect(transport.lastScope, RatingHistoryScope.received);
    expect(transport.lastCursor?.id, 'rating-1');
    expect(next.items.single.score, 5);
  });

  test('maps database validation and authorization errors', () async {
    transport.error = const PostgrestException(
      message: 'invalid score',
      code: '22023',
    );
    await expectLater(
      adapter.submitRating('rider-1', RatingDraft(tripId: 'trip-1', score: 5)),
      throwsA(
        isA<RatingAdapterException>().having(
          (error) => error.failure,
          'failure',
          RatingFailure.validation,
        ),
      ),
    );

    transport.error = const PostgrestException(
      message: 'forbidden',
      code: '42501',
    );
    await expectLater(
      adapter.getRating('rider-1', 'foreign'),
      throwsA(
        isA<RatingAdapterException>().having(
          (error) => error.failure,
          'failure',
          RatingFailure.unauthorized,
        ),
      ),
    );
  });

  test('rejects expired, switched and stale sessions', () async {
    transport.valid = false;
    await expectLater(
      adapter.listHistory('rider-1', RatingHistoryScope.submitted),
      throwsA(
        isA<RatingAdapterException>().having(
          (error) => error.failure,
          'failure',
          RatingFailure.expired,
        ),
      ),
    );

    transport.valid = true;
    transport.afterSubmit = () => transport.userId = 'rider-2';
    await expectLater(
      adapter.submitRating(
        'rider-1',
        RatingDraft(tripId: 'trip-1', score: 5),
      ),
      throwsA(
        isA<RatingAdapterException>().having(
          (error) => error.failure,
          'failure',
          RatingFailure.expired,
        ),
      ),
    );
  });
}

final class _FakeRatingTransport implements RatingTransport {
  String userId = 'rider-1';
  String sessionId = 'session-1';
  bool valid = true;
  int submitCalls = 0;
  int listCalls = 0;
  RatingDraft? submittedDraft;
  RatingHistoryScope? lastScope;
  RatingCursor? lastCursor;
  Object? error;
  void Function()? afterSubmit;

  Map<String, dynamic> get _rating => {
        'id': 'rating-1',
        'trip_id': 'trip-1',
        'rater_user_id': 'rider-1',
        'ratee_user_id': 'driver-1',
        'score': 5,
        'comment': 'Great trip',
        'feedback_tags': ['safe_driver', 'clean_car'],
        'created_at': '2026-12-03T12:00:00Z',
      };

  @override
  String? get currentUserId => userId;

  @override
  String? get currentSessionId => sessionId;

  @override
  bool get hasValidSession => valid;

  void _maybeFail() {
    if (error != null) throw error!;
  }

  @override
  Future<Map<String, dynamic>> submit({required RatingDraft draft}) async {
    submitCalls++;
    submittedDraft = draft;
    _maybeFail();
    afterSubmit?.call();
    return _rating;
  }

  @override
  Future<List<Map<String, dynamic>>> list({
    required RatingHistoryScope scope,
    required int limit,
    RatingCursor? cursor,
  }) async {
    listCalls++;
    lastScope = scope;
    lastCursor = cursor;
    _maybeFail();
    return [_rating];
  }

  @override
  Future<Map<String, dynamic>> get(String ratingId) async {
    _maybeFail();
    return _rating;
  }
}
