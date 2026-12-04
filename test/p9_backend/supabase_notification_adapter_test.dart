import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_backend/notification_contract.dart';
import 'package:ridex/features/p9_backend/supabase_notification_adapter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late _FakeNotificationTransport transport;
  late SupabaseNotificationAdapter adapter;

  setUp(() {
    transport = _FakeNotificationTransport();
    adapter = SupabaseNotificationAdapter(transport);
  });

  test('lists typed notifications and advances a stable cursor', () async {
    final page = await adapter.listNotifications('rider-1', limit: 1);

    expect(page.items.single.id, 'n-1');
    expect(page.items.single.safePayload, {'destination': 'trip'});
    expect(page.nextCursor?.id, 'n-1');

    final next = await adapter.listNotifications(
      'rider-1',
      limit: 1,
      cursor: page.nextCursor,
    );
    expect(transport.lastCursor?.id, 'n-1');
    expect(next.items.single.id, 'n-1');
  });

  test('rejects an out of range page before transport', () async {
    await expectLater(
      adapter.listNotifications('rider-1', limit: 101),
      throwsA(
        isA<NotificationAdapterException>().having(
          (error) => error.failure,
          'failure',
          NotificationFailure.unavailable,
        ),
      ),
    );
    expect(transport.listCalls, 0);
  });

  test('persists single and bulk read state through transport operations',
      () async {
    expect((await adapter.markRead('rider-1', 'n-1')).isRead, isTrue);
    expect(await adapter.markAllRead('rider-1'), 1);
    expect(await adapter.unreadCount('rider-1'), 0);
  });

  test('rejects missing or changed sessions and discards stale results',
      () async {
    transport.valid = false;
    await expectLater(
      adapter.unreadCount('rider-1'),
      throwsA(isA<NotificationAdapterException>()),
    );

    transport.valid = true;
    transport.afterList = () => transport.userId = 'rider-2';
    await expectLater(
      adapter.listNotifications('rider-1'),
      throwsA(
        isA<NotificationAdapterException>().having(
          (error) => error.failure,
          'failure',
          NotificationFailure.expired,
        ),
      ),
    );
  });

  test('maps forbidden database operations to unauthorized', () async {
    transport.error = const PostgrestException(
      message: 'forbidden',
      code: '42501',
    );
    await expectLater(
      adapter.getNotification('rider-1', 'foreign'),
      throwsA(
        isA<NotificationAdapterException>().having(
          (error) => error.failure,
          'failure',
          NotificationFailure.unauthorized,
        ),
      ),
    );
  });
}

final class _FakeNotificationTransport implements NotificationTransport {
  String userId = 'rider-1';
  String sessionId = 'session-1';
  bool valid = true;
  int listCalls = 0;
  int unread = 2;
  NotificationCursor? lastCursor;
  Object? error;
  void Function()? afterList;

  Map<String, dynamic> get _notification => {
        'id': 'n-1',
        'type_code': 'trip.completed',
        'title': 'Trip complete',
        'body': 'Your trip is complete.',
        'safe_payload': {'destination': 'trip'},
        'created_at': '2026-12-03T12:00:00Z',
        'read_at': null,
        'expires_at': null,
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
  Future<List<Map<String, dynamic>>> list({
    required int limit,
    NotificationCursor? cursor,
  }) async {
    listCalls++;
    lastCursor = cursor;
    _maybeFail();
    afterList?.call();
    return [_notification];
  }

  @override
  Future<Map<String, dynamic>> get(String id) async {
    _maybeFail();
    return _notification;
  }

  @override
  Future<int> unreadCount() async {
    _maybeFail();
    return unread;
  }

  @override
  Future<Map<String, dynamic>> markRead(String id) async {
    _maybeFail();
    unread = 1;
    return {..._notification, 'read_at': '2026-12-03T12:01:00Z'};
  }

  @override
  Future<int> markAllRead() async {
    _maybeFail();
    final updated = unread;
    unread = 0;
    return updated;
  }
}
