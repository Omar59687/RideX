import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_backend/engagement_actor_source.dart';
import 'package:ridex/features/p9_backend/notification_contract.dart';
import 'package:ridex/features/p9_backend/rating_contract.dart';
import 'package:ridex/features/p9_backend/supabase_engagement_notification_bridge.dart';
import 'package:ridex/features/p9_backend/supabase_notification_adapter.dart';
import 'package:ridex/features/p9_backend/supabase_rating_adapter.dart';
import 'package:ridex/features/p9_backend/supabase_trip_rating_bridge.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart'
    as engagement;
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart'
    as ratings;
import 'package:supabase_flutter/supabase_flutter.dart';

const _rider = '11111111-1111-4111-8111-111111111111';
const _otherRider = '22222222-2222-4222-8222-222222222222';
const _driver = '33333333-3333-4333-8333-333333333333';
const _trip = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _trip2 = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const _notification1 = '00000000-0000-4000-8000-000000000001';
const _notification2 = '00000000-0000-4000-8000-000000000002';
const _notification3 = '00000000-0000-4000-8000-000000000003';

void main() {
  group('Sanad notification bridge', () {
    late _Actors actors;
    late _MemoryNotificationTransport transport;
    late SupabaseEngagementNotificationBridge bridge;

    setUp(() {
      actors = _Actors(_actor(_rider, RideRole.rider));
      transport = _MemoryNotificationTransport(_rider, [
        _notification(_notification1, _rider, '2026-12-03T12:00:00Z'),
        _notification(_notification2, _rider, '2026-12-03T11:00:00Z'),
        _notification(_notification3, _rider, '2026-12-03T10:00:00Z'),
        _notification(_notification1, _driver, '2026-12-03T12:00:00Z'),
      ]);
      bridge = SupabaseEngagementNotificationBridge(
        backend: SupabaseNotificationAdapter(transport),
        actors: actors,
      );
    });

    test('Rider and Driver reads use the authenticated recipient', () async {
      final riderPage = await bridge.listPage(
        role: engagement.EngagementRole.rider,
        pageSize: 10,
      );
      expect(riderPage.items, hasLength(3));
      expect(
          riderPage.items
              .every((item) => item.role == engagement.EngagementRole.rider),
          isTrue);
      expect(riderPage.items.map((item) => item.id).toSet(), {
        _notification1,
        _notification2,
        _notification3,
      });
      expect(riderPage.items.first.toString(), isNot(contains('internal')));

      actors.actor = _actor(_driver, RideRole.driver);
      transport.userId = _driver;
      final driverPage = await bridge.listPage(
        role: engagement.EngagementRole.driver,
        pageSize: 10,
      );
      expect(driverPage.items, hasLength(1));
      expect(driverPage.items.single.role, engagement.EngagementRole.driver);
    });

    test('caller role cannot override the trusted current profile role',
        () async {
      await expectLater(
        bridge.listPage(role: engagement.EngagementRole.driver),
        throwsA(
            _notificationFailure(engagement.EngagementFailure.unauthorized)),
      );
    });

    test('detail hides cross-user existence and never exposes safe payload',
        () async {
      await expectLater(
        bridge.getNotification(
          engagement.EngagementRole.rider,
          'foreign-id',
        ),
        throwsA(
            _notificationFailure(engagement.EngagementFailure.unauthorized)),
      );
      final detail = await bridge.getNotification(
        engagement.EngagementRole.rider,
        _notification1,
      );
      expect(detail.title, 'Trip updated');
      expect(detail.body, 'Your trip has an update.');
      expect(detail.toString(), isNot(contains('private_reference')));
    });

    test('opaque cursor advances keyset pages and rejects malformed input',
        () async {
      final first = await bridge.listPage(
        role: engagement.EngagementRole.rider,
        pageSize: 2,
      );
      expect(
          first.items.map((item) => item.id), [_notification1, _notification2]);
      expect(first.nextCursor, isNotNull);
      expect(int.tryParse(first.nextCursor!), isNull);
      final cursorMap = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(first.nextCursor!))),
      ) as Map<String, dynamic>;
      expect(cursorMap['v'], 1);
      expect(cursorMap['id'], _notification2);

      final second = await bridge.listPage(
        role: engagement.EngagementRole.rider,
        cursor: first.nextCursor,
        pageSize: 2,
      );
      expect(second.items.map((item) => item.id), [_notification3]);
      expect(second.nextCursor, isNull);

      expect(
        () => bridge.listPage(
          role: engagement.EngagementRole.rider,
          cursor: 'not-a-cursor',
        ),
        throwsA(_notificationFailure(engagement.EngagementFailure.unavailable)),
      );
      expect(transport.listCalls, 2);
    });

    test('persistent read operations and total unread count use backend state',
        () async {
      expect(await bridge.totalUnreadCount(engagement.EngagementRole.rider), 3);
      await bridge.markRead(engagement.EngagementRole.rider, _notification1);
      expect(transport.readAt(_notification1, _rider), isNotNull);
      expect(await bridge.totalUnreadCount(engagement.EngagementRole.rider), 2);

      await bridge.markAllRead(engagement.EngagementRole.rider);
      expect(await bridge.totalUnreadCount(engagement.EngagementRole.rider), 0);
      expect(transport.allRecipientRowsRead(_rider), isTrue);
    });

    test('account switch discards stale notification page', () async {
      transport.afterList = () {
        actors.actor = _actor(_otherRider, RideRole.rider);
      };
      await expectLater(
        bridge.listPage(role: engagement.EngagementRole.rider),
        throwsA(
            _notificationFailure(engagement.EngagementFailure.sessionExpired)),
      );
    });

    test('network failure is typed and retry succeeds', () async {
      transport.error = StateError('private raw backend details');
      await expectLater(
        bridge.listPage(role: engagement.EngagementRole.rider),
        throwsA(_notificationFailure(engagement.EngagementFailure.unavailable)),
      );
      transport.error = null;
      expect(
        (await bridge.listPage(role: engagement.EngagementRole.rider)).items,
        isNotEmpty,
      );
    });

    test('non-advancing backend pages fail closed', () async {
      transport.repeatFirstPage = true;
      final first = await bridge.listPage(
        role: engagement.EngagementRole.rider,
        pageSize: 2,
      );
      await expectLater(
        bridge.listPage(
          role: engagement.EngagementRole.rider,
          cursor: first.nextCursor,
          pageSize: 2,
        ),
        throwsA(_notificationFailure(engagement.EngagementFailure.unavailable)),
      );
    });
  });

  group('Sanad rating bridge', () {
    late _Actors actors;
    late _MemoryRatingTransport transport;
    late SupabaseTripRatingBridge bridge;

    setUp(() {
      actors = _Actors(_actor(_rider, RideRole.rider));
      transport = _MemoryRatingTransport(_rider);
      bridge = SupabaseTripRatingBridge(
        backend: SupabaseRatingAdapter(transport),
        actors: actors,
      );
    });

    test('completed Trip submission returns only the persisted rating',
        () async {
      final rating = await bridge.submitRating(
        const ratings.SubmitTripRatingRequest(
          tripId: _trip,
          stars: 5,
          comment: '  Excellent  ',
        ),
      );
      expect(rating.id, 'rating-1');
      expect(rating.tripId, _trip);
      expect(rating.riderId, _rider);
      expect(rating.driverId, _driver);
      expect(rating.stars, 5);
      expect(rating.comment, 'Excellent');
      expect(transport.rows, hasLength(1));
    });

    test('duplicate PT409 maps to alreadyRated without a second insert',
        () async {
      const request = ratings.SubmitTripRatingRequest(tripId: _trip, stars: 4);
      await bridge.submitRating(request);
      await expectLater(
        bridge.submitRating(request),
        throwsA(_ratingFailure(ratings.RatingFailure.alreadyRated)),
      );
      expect(transport.rows, hasLength(1));
    });

    test('concurrent submissions leave database uniqueness authoritative',
        () async {
      final results = await Future.wait([
        bridge
            .submitRating(
              const ratings.SubmitTripRatingRequest(tripId: _trip, stars: 5),
            )
            .then<Object?>((value) => value)
            .catchError((Object error) => error),
        bridge
            .submitRating(
              const ratings.SubmitTripRatingRequest(tripId: _trip, stars: 3),
            )
            .then<Object?>((value) => value)
            .catchError((Object error) => error),
      ]);
      expect(results.whereType<ratings.TripRating>(), hasLength(1));
      expect(
        results.whereType<ratings.RatingException>().single.failure,
        ratings.RatingFailure.alreadyRated,
      );
      expect(transport.rows, hasLength(1));
    });

    test('invalid input and unauthorized Trip share safe typed failures',
        () async {
      await expectLater(
        bridge.submitRating(
          const ratings.SubmitTripRatingRequest(tripId: _trip, stars: 0),
        ),
        throwsA(_ratingFailure(ratings.RatingFailure.invalidRating)),
      );
      transport.tripOwners[_trip] = _otherRider;
      await expectLater(
        bridge.submitRating(
          const ratings.SubmitTripRatingRequest(tripId: _trip, stars: 5),
        ),
        throwsA(_ratingFailure(ratings.RatingFailure.unauthorized)),
      );
      expect(transport.rows, isEmpty);
    });

    test('Rider and Driver history are scoped through authorized backend RPC',
        () async {
      await bridge.submitRating(
        const ratings.SubmitTripRatingRequest(tripId: _trip, stars: 5),
      );
      actors.actor = _actor(_driver, RideRole.driver);
      transport.userId = _driver;
      final received = await bridge.listMyRatings();
      expect(received, hasLength(1));
      expect(received.single.riderId, _rider);
      expect(received.single.driverId, _driver);
      expect(transport.lastScope, RatingHistoryScope.received);
    });

    test('bounded unpaged history fails instead of returning a partial list',
        () async {
      transport.rows.addAll(List.generate(
        1001,
        (index) => _ratingRow(
          id: 'rating-${index + 2}',
          tripId: 'trip-${index + 2}',
          riderId: _rider,
          driverId: _driver,
          createdAt:
              DateTime.utc(2026, 12, 3).subtract(Duration(minutes: index + 1)),
        ),
      ));
      await expectLater(
        bridge.listMyRatings(),
        throwsA(_ratingFailure(ratings.RatingFailure.unavailable)),
      );
      expect(transport.listCalls, 10);
    });

    test('paged history uses opaque keyset cursors and trusted role scope',
        () async {
      transport.rows.addAll(List.generate(
        3,
        (index) => _ratingRow(
          id: _uuid('44444444', index + 1),
          tripId: _uuid('55555555', index + 1),
          riderId: _rider,
          driverId: _driver,
          createdAt: DateTime.utc(2026, 12, 3).subtract(
            Duration(minutes: index),
          ),
        ),
      ));

      final first = await bridge.listRatingsPage(pageSize: 2);
      expect(first.items.map((rating) => rating.id), [
        _uuid('44444444', 1),
        _uuid('44444444', 2),
      ]);
      expect(first.nextCursor, isNotNull);
      expect(int.tryParse(first.nextCursor!), isNull);

      final second = await bridge.listRatingsPage(
        cursor: first.nextCursor,
        pageSize: 2,
      );
      expect(second.items.map((rating) => rating.id), [_uuid('44444444', 3)]);
      expect(second.nextCursor, isNull);
      expect(transport.listCalls, 2);
      expect(transport.lastScope, RatingHistoryScope.submitted);

      actors.actor = _actor(_driver, RideRole.driver);
      transport.userId = _driver;
      final driverPage = await bridge.listRatingsPage(pageSize: 2);
      expect(transport.lastScope, RatingHistoryScope.received);
      expect(driverPage.items.every((rating) => rating.driverId == _driver),
          isTrue);
    });

    test('paged history rejects malformed cursors and stale page results',
        () async {
      await expectLater(
        bridge.listRatingsPage(cursor: 'not-a-cursor'),
        throwsA(_ratingFailure(ratings.RatingFailure.unavailable)),
      );
      expect(transport.listCalls, 0);

      transport.rows.add(_ratingRow(
        id: _uuid('44444444', 1),
        tripId: _uuid('55555555', 1),
        riderId: _rider,
        driverId: _driver,
        createdAt: DateTime.utc(2026, 12, 3),
      ));
      transport.afterList = () {
        actors.actor = _actor(_otherRider, RideRole.rider);
      };
      await expectLater(
        bridge.listRatingsPage(),
        throwsA(_ratingFailure(ratings.RatingFailure.sessionExpired)),
      );
    });

    test('session expiry and account switching never return stale success',
        () async {
      actors.error = const EngagementActorReadException(
        EngagementActorReadFailure.sessionExpired,
      );
      await expectLater(
        bridge.listMyRatings(),
        throwsA(_ratingFailure(ratings.RatingFailure.sessionExpired)),
      );
      actors.error = null;
      transport.afterSubmit = () {
        actors.actor = _actor(_otherRider, RideRole.rider);
      };
      await expectLater(
        bridge.submitRating(
          const ratings.SubmitTripRatingRequest(tripId: _trip, stars: 5),
        ),
        throwsA(_ratingFailure(ratings.RatingFailure.sessionExpired)),
      );
    });

    test('uncertain network failures do not produce a fake success', () async {
      transport.error = StateError('sensitive network error');
      await expectLater(
        bridge.submitRating(
          const ratings.SubmitTripRatingRequest(tripId: _trip, stars: 5),
        ),
        throwsA(_ratingFailure(ratings.RatingFailure.unavailable)),
      );
      expect(transport.rows, isEmpty);
    });
  });
}

Matcher _notificationFailure(engagement.EngagementFailure failure) =>
    isA<engagement.EngagementException>().having(
      (error) => error.failure,
      'failure',
      failure,
    );

Matcher _ratingFailure(ratings.RatingFailure failure) =>
    isA<ratings.RatingException>().having(
      (error) => error.failure,
      'failure',
      failure,
    );

VerifiedEngagementActor _actor(String userId, RideRole role) =>
    VerifiedEngagementActor(
      userId: userId,
      sessionId: 'session-$userId',
      role: role,
    );

Map<String, dynamic> _notification(
  String id,
  String recipientId,
  String createdAt,
) =>
    {
      'id': id,
      'recipient_user_id': recipientId,
      'type_code': 'trip.updated',
      'title': 'Trip updated',
      'body': 'Your trip has an update.',
      'safe_payload': {'private_reference': 'must-not-cross-to-UI'},
      'created_at': createdAt,
      'read_at': null,
      'expires_at': null,
    };

final class _Actors implements EngagementActorSource {
  _Actors(this.actor);

  VerifiedEngagementActor actor;
  EngagementActorReadException? error;

  @override
  Future<VerifiedEngagementActor> readCurrentActor() async {
    if (error case final failure?) throw failure;
    return actor;
  }
}

final class _MemoryNotificationTransport implements NotificationTransport {
  _MemoryNotificationTransport(this.userId, this.rows);

  String userId;
  final List<Map<String, dynamic>> rows;
  String get sessionId => 'session-$userId';
  bool valid = true;
  Object? error;
  void Function()? afterList;
  bool repeatFirstPage = false;
  int listCalls = 0;

  @override
  String? get currentUserId => userId;

  @override
  String? get currentSessionId => sessionId;

  @override
  bool get hasValidSession => valid;

  void _checkError() {
    if (error != null) throw error!;
  }

  List<Map<String, dynamic>> _ownedRows() =>
      rows.where((row) => row['recipient_user_id'] == userId).toList()
        ..sort((a, b) {
          final byDate = DateTime.parse(b['created_at'] as String)
              .compareTo(DateTime.parse(a['created_at'] as String));
          return byDate != 0
              ? byDate
              : (b['id'] as String).compareTo(a['id'] as String);
        });

  String? readAt(String id, String recipient) => rows.firstWhere((row) =>
          row['id'] == id && row['recipient_user_id'] == recipient)['read_at']
      as String?;

  bool allRecipientRowsRead(String recipient) => rows
      .where((row) => row['recipient_user_id'] == recipient)
      .every((row) => row['read_at'] != null);

  @override
  Future<List<Map<String, dynamic>>> list({
    required int limit,
    NotificationCursor? cursor,
  }) async {
    listCalls++;
    _checkError();
    var owned = _ownedRows();
    if (cursor != null && !repeatFirstPage) {
      owned = owned.where((row) {
        final createdAt = DateTime.parse(row['created_at'] as String).toUtc();
        return createdAt.isBefore(cursor.createdAt) ||
            (createdAt.isAtSameMomentAs(cursor.createdAt) &&
                (row['id'] as String).compareTo(cursor.id) < 0);
      }).toList();
    }
    final result = owned.take(limit).map(Map<String, dynamic>.from).toList();
    afterList?.call();
    return result;
  }

  @override
  Future<Map<String, dynamic>> get(String id) async {
    _checkError();
    final match = rows.where(
      (row) => row['id'] == id && row['recipient_user_id'] == userId,
    );
    if (match.isEmpty) {
      throw const PostgrestException(message: 'forbidden', code: '42501');
    }
    return Map<String, dynamic>.from(match.first);
  }

  @override
  Future<int> unreadCount() async {
    _checkError();
    return _ownedRows().where((row) => row['read_at'] == null).length;
  }

  @override
  Future<Map<String, dynamic>> markRead(String id) async {
    _checkError();
    final match = rows.where(
      (row) => row['id'] == id && row['recipient_user_id'] == userId,
    );
    if (match.isEmpty) {
      throw const PostgrestException(message: 'forbidden', code: '42501');
    }
    final row = match.first;
    row['read_at'] ??= '2026-12-03T13:00:00Z';
    return Map<String, dynamic>.from(row);
  }

  @override
  Future<int> markAllRead() async {
    _checkError();
    var count = 0;
    for (final row in _ownedRows()) {
      if (row['read_at'] == null) {
        row['read_at'] = '2026-12-03T13:00:00Z';
        count++;
      }
    }
    return count;
  }
}

final class _MemoryRatingTransport implements RatingTransport {
  _MemoryRatingTransport(this.userId);

  String userId;
  String get sessionId => 'session-$userId';
  bool valid = true;
  Object? error;
  void Function()? afterSubmit;
  void Function()? afterList;
  int listCalls = 0;
  RatingHistoryScope? lastScope;
  final Map<String, String> tripOwners = {_trip: _rider, _trip2: _rider};
  final Map<String, String> tripDrivers = {_trip: _driver, _trip2: _driver};
  final Map<String, String> tripStatus = {
    _trip: 'completed',
    _trip2: 'completed'
  };
  final List<Map<String, dynamic>> rows = [];

  @override
  String? get currentUserId => userId;

  @override
  String? get currentSessionId => sessionId;

  @override
  bool get hasValidSession => valid;

  void _checkError() {
    if (error != null) throw error!;
  }

  @override
  Future<Map<String, dynamic>> submit({required RatingDraft draft}) async {
    _checkError();
    if (tripOwners[draft.tripId] != userId ||
        tripStatus[draft.tripId] != 'completed' ||
        userId != _rider) {
      throw const PostgrestException(message: 'forbidden', code: '42501');
    }
    if (rows.any((row) => row['trip_id'] == draft.tripId)) {
      throw const PostgrestException(
        message: 'rating_duplicate',
        code: 'PT409',
      );
    }
    final row = _ratingRow(
      id: 'rating-${rows.length + 1}',
      tripId: draft.tripId,
      riderId: userId,
      driverId: tripDrivers[draft.tripId]!,
      score: draft.score,
      comment: draft.normalizedComment,
      createdAt:
          DateTime.utc(2026, 12, 3).subtract(Duration(seconds: rows.length)),
    );
    rows.insert(0, row);
    afterSubmit?.call();
    return Map<String, dynamic>.from(row);
  }

  @override
  Future<List<Map<String, dynamic>>> list({
    required RatingHistoryScope scope,
    required int limit,
    RatingCursor? cursor,
  }) async {
    _checkError();
    listCalls++;
    lastScope = scope;
    if ((scope == RatingHistoryScope.submitted && userId != _rider) ||
        (scope == RatingHistoryScope.received && userId != _driver)) {
      throw const PostgrestException(message: 'forbidden', code: '42501');
    }
    var scoped = rows.where((row) {
      return scope == RatingHistoryScope.submitted
          ? row['rater_user_id'] == userId
          : row['ratee_user_id'] == userId;
    }).toList()
      ..sort((a, b) {
        final byDate = DateTime.parse(b['created_at'] as String)
            .compareTo(DateTime.parse(a['created_at'] as String));
        return byDate != 0
            ? byDate
            : (b['id'] as String).compareTo(a['id'] as String);
      });
    if (cursor != null) {
      scoped = scoped.where((row) {
        final createdAt = DateTime.parse(row['created_at'] as String).toUtc();
        return createdAt.isBefore(cursor.createdAt) ||
            (createdAt.isAtSameMomentAs(cursor.createdAt) &&
                (row['id'] as String).compareTo(cursor.id) < 0);
      }).toList();
    }
    final result = scoped.take(limit).map(Map<String, dynamic>.from).toList();
    afterList?.call();
    return result;
  }

  @override
  Future<Map<String, dynamic>> get(String ratingId) async {
    _checkError();
    final found = rows.where((row) => row['id'] == ratingId);
    if (found.isEmpty) {
      throw const PostgrestException(message: 'forbidden', code: '42501');
    }
    final row = found.first;
    if (row['rater_user_id'] != userId && row['ratee_user_id'] != userId) {
      throw const PostgrestException(message: 'forbidden', code: '42501');
    }
    return Map<String, dynamic>.from(row);
  }
}

Map<String, dynamic> _ratingRow({
  required String id,
  required String tripId,
  required String riderId,
  required String driverId,
  int score = 5,
  String? comment = 'Excellent',
  required DateTime createdAt,
}) =>
    {
      'id': id,
      'trip_id': tripId,
      'rater_user_id': riderId,
      'ratee_user_id': driverId,
      'score': score,
      'comment': comment,
      'feedback_tags': <String>[],
      'created_at': createdAt.toUtc().toIso8601String(),
    };

String _uuid(String prefix, int suffix) =>
    '$prefix-0000-4000-8000-${suffix.toString().padLeft(12, '0')}';
