import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_backend/admin_contract.dart';
import 'package:ridex/features/p9_backend/supabase_admin_adapter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late _AdminTransport transport;
  late SupabaseAdminAdapter adapter;
  setUp(() {
    transport = _AdminTransport();
    adapter = SupabaseAdminAdapter(transport);
  });

  test('lists applications with bounded deterministic cursor', () async {
    transport.result = [_application('driver-1')];
    final page = await adapter.listApplications('admin-1', limit: 1);
    expect(page.items.single.driverUserId, 'driver-1');
    expect(page.nextCursor?.id, 'driver-1');
    expect(transport.lastName, 'admin_list_driver_applications_with_details');
    expect(transport.lastParams, {
      'requested_status': 'pending',
      'requested_limit': 1,
      'cursor_created_at': null,
      'cursor_driver_id': null,
    });
  });

  test('submits versioned decision and returns persisted result', () async {
    transport.responses = {
      'admin_decide_driver_application': {'user_id': 'driver-1', 'version': 5},
      'admin_get_driver_application': _application(
        'driver-1',
        status: 'approved',
        version: 5,
      ),
    };
    final result = await adapter.decideApplication(
      'admin-1',
      'driver-1',
      4,
      'approve',
    );
    expect(result.status, 'approved');
    expect(result.version, 5);
    expect(transport.calls, [
      'admin_decide_driver_application',
      'admin_get_driver_application',
    ]);
    expect(transport.lastParams?['target_driver_user_id'], 'driver-1');
  });

  test('does not read a decision after the Admin session changes', () async {
    final pending = Completer<Object?>();
    transport.pending = pending;
    final decision = adapter.decideApplication(
      'admin-1',
      'driver-1',
      4,
      'approve',
    );
    transport.sessionId = 'replacement-session';
    pending.complete({'user_id': 'driver-1', 'version': 5});
    await expectLater(
      decision,
      throwsA(
        isA<AdminAdapterException>().having(
          (e) => e.failure,
          'failure',
          AdminFailure.expired,
        ),
      ),
    );
    expect(transport.calls, ['admin_decide_driver_application']);
  });

  test('rejects an unconfirmed decision projection', () async {
    transport.responses = {
      'admin_decide_driver_application': {'user_id': 'driver-1', 'version': 5},
      'admin_get_driver_application': _application(
        'driver-1',
        status: 'pending',
        version: 5,
      ),
    };
    await expectLater(
      adapter.decideApplication('admin-1', 'driver-1', 4, 'approve'),
      throwsA(
        isA<AdminAdapterException>().having(
          (e) => e.failure,
          'failure',
          AdminFailure.stale,
        ),
      ),
    );
  });

  test('maps stale writes and rejects invalid decision input', () async {
    transport.error = const PostgrestException(message: 'stale', code: '40001');
    await expectLater(
      adapter.decideApplication('admin-1', 'driver-1', 1, 'approve'),
      throwsA(isA<AdminAdapterException>()
          .having((e) => e.failure, 'failure', AdminFailure.stale)),
    );
    await expectLater(
      Future<void>.sync(
          () => adapter.decideApplication('admin-1', 'driver-1', 0, 'approve')),
      throwsA(isA<AdminAdapterException>()
          .having((e) => e.failure, 'failure', AdminFailure.validation)),
    );
  });

  test('validates the Cash-only response projection', () async {
    transport.result = [
      {
        'payment_id': 'payment-1',
        'trip_id': null,
        'booking_request_id': 'booking-1',
        'final_amount_fils': 1500,
        'currency': 'JOD',
        'cash_status': 'cashSelected',
        'version': 1,
      }
    ];
    expect((await adapter.listCashPayments('admin-1')).single.status,
        'cashSelected');
    transport.result = [
      {
        'payment_id': 'payment-1',
        'trip_id': null,
        'booking_request_id': 'booking-1',
        'final_amount_fils': 1500,
        'currency': 'JOD',
        'cash_status': 'cashSelected',
        'version': 1,
        'provider_name': 'must-not-leak',
      }
    ];
    await expectLater(adapter.listCashPayments('admin-1'),
        throwsA(isA<AdminAdapterException>()));
  });

  test('rejects a result when the account changes during I/O', () async {
    final completer = Completer<Object?>();
    transport.pending = completer;
    final future = adapter.getTrip('admin-1', 'trip-1');
    await Future<void>.delayed(Duration.zero);
    transport.userId = 'admin-2';
    completer.complete([_trip('trip-1')]);
    await expectLater(
      future,
      throwsA(isA<AdminAdapterException>()
          .having((e) => e.failure, 'failure', AdminFailure.expired)),
    );
  });
}

Map<String, dynamic> _application(String id,
        {String status = 'pending', int version = 1}) =>
    {
      'driver_user_id': id,
      'display_name': 'Driver',
      'email': 'driver@example.test',
      'approval_status': status,
      'rejection_reason': null,
      'created_at': '2026-12-03T10:00:00Z',
      'updated_at': '2026-12-03T10:00:00Z',
      'version': version,
    };

Map<String, dynamic> _trip(String id) => {
      'trip_id': id,
      'rider_id': 'rider-1',
      'driver_id': 'driver-1',
      'status': 'completed',
      'created_at': '2026-12-03T10:00:00Z',
      'updated_at': '2026-12-03T10:00:00Z',
      'completed_at': '2026-12-03T10:00:00Z',
      'terminated_at': null,
      'version': 2,
    };

final class _AdminTransport implements AdminTransport {
  @override
  String? userId = 'admin-1';
  @override
  String? sessionId = 'session-1';
  @override
  bool hasValidSession = true;
  Object? result = <Map<String, dynamic>>[];
  Object? error;
  Map<String, Object?> responses = {};
  final calls = <String>[];
  Completer<Object?>? pending;
  String? lastName;
  Map<String, dynamic>? lastParams;

  @override
  Future<Object?> rpc(String name, [Map<String, dynamic>? params]) async {
    calls.add(name);
    lastName = name;
    lastParams = params;
    if (pending != null) return pending!.future;
    if (error case final failure?) throw failure;
    return responses[name] ?? result;
  }
}
