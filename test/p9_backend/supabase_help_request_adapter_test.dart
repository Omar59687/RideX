import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';
import 'package:ridex/features/p9_backend/supabase_help_request_adapter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late _FakeHelpTransport transport;
  late SupabaseHelpRequestAdapter adapter;

  setUp(() {
    transport = _FakeHelpTransport();
    adapter = SupabaseHelpRequestAdapter(transport);
  });

  test('submits and returns the persisted request fields', () async {
    final result = await adapter.submitRequest('rider-1', _draft());

    expect(result.id, 'help-1');
    expect(result.status, HelpRequestStatus.open);
    expect(result.requesterUserId, 'rider-1');
    expect(transport.lastDraft?.normalizedIdempotencyKey, 'request-key-1');
  });

  test('rejects invalid request fields before the transport call', () async {
    final invalid = _draft(subject: ' ', idempotencyKey: '');

    await expectLater(
      adapter.submitRequest('rider-1', invalid),
      throwsA(isA<HelpRequestAdapterException>().having(
        (error) => error.failure,
        'failure',
        HelpRequestFailure.validation,
      )),
    );
    expect(transport.submitCalls, 0);
  });

  test('maps duplicate, forbidden, validation, and network failures', () async {
    for (final testCase in <(Object, HelpRequestFailure)>[
      (
        const PostgrestException(
          message: 'help_request_idempotency_conflict',
          code: 'PT409',
        ),
        HelpRequestFailure.duplicate,
      ),
      (
        const PostgrestException(message: 'forbidden', code: '42501'),
        HelpRequestFailure.unauthorized,
      ),
      (
        const PostgrestException(message: 'invalid', code: '22023'),
        HelpRequestFailure.validation,
      ),
      (StateError('offline'), HelpRequestFailure.unavailable),
    ]) {
      transport.error = testCase.$1;
      await expectLater(
        adapter.submitRequest('rider-1', _draft()),
        throwsA(isA<HelpRequestAdapterException>().having(
          (error) => error.failure,
          'failure',
          testCase.$2,
        )),
      );
    }
  });

  test('returns an empty page and validates the page bound', () async {
    transport.rows = [];
    expect((await adapter.listRequests('rider-1')).items, isEmpty);
    await expectLater(
      adapter.listRequests('rider-1', limit: 101),
      throwsA(isA<HelpRequestAdapterException>().having(
        (error) => error.failure,
        'failure',
        HelpRequestFailure.validation,
      )),
    );
    expect(transport.listCalls, 1);
  });

  test('lists bounded pages and passes the stable cursor', () async {
    transport.rows = [_row('help-1')];
    final first = await adapter.listRequests('rider-1', limit: 1);
    final cursor = first.nextCursor!;
    expect(cursor.id, 'help-1');

    transport.rows = [_row('help-2')];
    final next = await adapter.listRequests(
      'rider-1',
      limit: 1,
      cursor: cursor,
    );
    expect(transport.lastCursor?.id, 'help-1');
    expect(next.items.single.id, 'help-2');
  });

  test('exact detail returns persisted status and version', () async {
    transport.detail = _row('help-1', status: 'resolved', version: 3);
    final detail = await adapter.getRequest('rider-1', 'help-1');

    expect(detail.status, HelpRequestStatus.resolved);
    expect(detail.version, 3);
    expect(detail.resolvedAt, isNotNull);
  });

  test('expired sessions and account switching discard stale responses',
      () async {
    transport.valid = false;
    await expectLater(
      adapter.listRequests('rider-1'),
      throwsA(isA<HelpRequestAdapterException>().having(
        (error) => error.failure,
        'failure',
        HelpRequestFailure.expired,
      )),
    );

    transport.valid = true;
    transport.afterList = () => transport.userId = 'rider-2';
    await expectLater(
      adapter.listRequests('rider-1'),
      throwsA(isA<HelpRequestAdapterException>().having(
        (error) => error.failure,
        'failure',
        HelpRequestFailure.expired,
      )),
    );
  });
}

HelpRequestDraft _draft(
        {String subject = 'Trip help',
        String idempotencyKey = 'request-key-1'}) =>
    HelpRequestDraft(
      category: HelpRequestCategory.trip,
      subject: subject,
      message: 'Please review my trip.',
      priority: HelpRequestPriority.normal,
      idempotencyKey: idempotencyKey,
      tripId: '11111111-1111-4111-8111-111111111111',
    );

Map<String, dynamic> _row(
  String id, {
  String status = 'open',
  int version = 1,
}) =>
    {
      'id': id,
      'requester_user_id': 'rider-1',
      'category_code': 'trip',
      'subject': 'Trip help',
      'message': 'Please review my trip.',
      'priority': 'normal',
      'trip_id': '11111111-1111-4111-8111-111111111111',
      'payment_id': null,
      'status': status,
      'created_at': '2026-12-03T12:00:00Z',
      'updated_at': '2026-12-03T12:00:00Z',
      'resolved_at': status == 'resolved' ? '2026-12-03T12:05:00Z' : null,
      'version': version,
    };

final class _FakeHelpTransport implements HelpRequestTransport {
  String userId = 'rider-1';
  String sessionId = 'session-1';
  bool valid = true;
  int submitCalls = 0;
  int listCalls = 0;
  Object? error;
  HelpRequestDraft? lastDraft;
  HelpRequestCursor? lastCursor;
  List<Map<String, dynamic>> rows = [_row('help-1')];
  Map<String, dynamic> detail = _row('help-1');
  void Function()? afterList;

  @override
  String? get currentUserId => userId;

  @override
  String? get currentSessionId => sessionId;

  @override
  bool get hasValidSession => valid;

  void _maybeFail() {
    if (error case final failure?) throw failure;
  }

  @override
  Future<Map<String, dynamic>> submit(HelpRequestDraft draft) async {
    submitCalls++;
    lastDraft = draft;
    _maybeFail();
    return _row('help-1');
  }

  @override
  Future<List<Map<String, dynamic>>> list({
    required int limit,
    HelpRequestCursor? cursor,
  }) async {
    listCalls++;
    lastCursor = cursor;
    _maybeFail();
    afterList?.call();
    return rows;
  }

  @override
  Future<Map<String, dynamic>> get(String requestId) async {
    _maybeFail();
    return detail;
  }
}
