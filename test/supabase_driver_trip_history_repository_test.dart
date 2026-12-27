import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/supabase_driver_trip_history_repository.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _driver = 'a8000000-0000-0000-0000-000000000001';
const _otherDriver = 'a8000000-0000-0000-0000-000000000002';
const _trip1 = 'a8100000-0000-0000-0000-000000000001';
const _trip2 = 'a8100000-0000-0000-0000-000000000002';

final class _Backend {
  late HttpServer server;
  late SupabaseClient client;
  final requests = <(String, Uri)>[];
  final tripsStarted = Completer<void>();
  Completer<void>? tripBarrier;
  List<Map<String, dynamic>> pageRows = [];
  Map<String, dynamic>? exactTrip;
  bool blocked = false;
  bool exactP0002 = false;
  List<Map<String, dynamic>> receiptRows = [];

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add((request.method, request.uri));
      request.response.headers.contentType = ContentType.json;
      Object? response;
      if (request.uri.path.endsWith('/users')) {
        response = [
          {'id': _driver, 'role': 'driver', 'is_blocked': blocked},
        ];
      } else if (request.uri.path.endsWith('/driver_profiles')) {
        response = [
          {'user_id': _driver, 'approval_status': 'approved'},
        ];
      } else if (request.uri.path.endsWith('/trips')) {
        if (!tripsStarted.isCompleted) tripsStarted.complete();
        await tripBarrier?.future;
        if (request.uri.queryParameters['id']?.startsWith('eq.') == true &&
            exactP0002) {
          request.response.statusCode = 404;
          response = {'code': 'P0002', 'message': 'hidden Trip'};
          request.response.write(jsonEncode(response));
          await request.response.close();
          return;
        }
        response = request.uri.queryParameters['id']?.startsWith('eq.') == true
            ? (exactTrip == null ? <Map<String, dynamic>>[] : [exactTrip!])
            : pageRows;
      } else if (request.uri.path.endsWith('/rpc/user_trip_receipt_summary')) {
        response = receiptRows;
      } else if (request.uri.path.endsWith('/trip_stops')) {
        response = [
          {
            'sequence': 1,
            'label': 'Stored stop label',
            'location': {
              'latitude': 31.955,
              'longitude': 35.935,
            },
          },
        ];
      } else {
        request.response.statusCode = 404;
        response = {'message': 'unexpected request'};
      }
      request.response.write(jsonEncode(response));
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'offline-publishable',
    );
    await setDriver(_driver);
  }

  Future<void> setDriver(String id) => client.auth.setInitialSession(
        jsonEncode({
          'access_token': 'offline-session',
          'token_type': 'bearer',
          'expires_at': DateTime.now()
                  .add(const Duration(hours: 1))
                  .millisecondsSinceEpoch ~/
              1000,
          'user': {'id': id, 'aud': 'authenticated'},
        }),
      );

  Future<void> close() async {
    await client.dispose();
    await server.close(force: true);
  }
}

Map<String, dynamic> _trip({
  required String id,
  required String driverId,
  required String createdAt,
}) =>
    {
      'id': id,
      'driver_id': driverId,
      'version': 3,
      'status': 'completed',
      'created_at': createdAt,
      'updated_at': createdAt,
      'pickup': {
        'latitude': 31.95,
        'longitude': 35.93,
        'label': 'Stored pickup',
      },
      'destination': {'latitude': 31.96, 'longitude': 35.94},
    };

void main() {
  late _Backend backend;
  HttpOverrides? oldOverrides;
  final session = SessionState.fromUser(const AppUser(
    id: _driver,
    name: 'Synthetic Driver',
    email: 'driver@example.invalid',
    role: RideRole.driver,
    driverApprovalStatus: DriverApprovalStatus.approved,
  ));

  setUp(() async {
    oldOverrides = HttpOverrides.current;
    HttpOverrides.global = _NoProxyHttpOverrides();
    backend = _Backend();
    await backend.start();
  });
  tearDown(() async {
    await backend.close();
    HttpOverrides.global = oldOverrides;
  });

  SupabaseDriverTripHistoryRepository repository() =>
      SupabaseDriverTripHistoryRepository(
        client: backend.client,
        driverId: _driver,
        readSession: () => session,
        isCurrent: () => true,
      );

  test(
      'Cash receipt requires an owned completed Cash trip and matching RPC payload',
      () async {
    backend.exactTrip = {
      ..._trip(
          id: _trip1,
          driverId: _otherDriver,
          createdAt: '2026-12-18T07:00:00Z'),
      'payment_method': 'cash',
    };
    expect(await repository().readCashReceipt(_trip1), isNull);
    expect(backend.requests.where((request) => request.$1 == 'POST'), isEmpty);

    backend.exactTrip!['driver_id'] = _driver;
    backend.receiptRows = [
      {
        'id': _trip2,
        'trip_id': _trip2,
        'receipt_number': 'RX-1',
        'amount_paid_fils': 5201,
        'currency': 'JOD',
        'issued_at': '2026-12-18T07:20:00Z',
        'payment_method': 'cash',
      }
    ];
    await expectLater(repository().readCashReceipt(_trip1),
        throwsA(isA<DriverTripHistoryException>()));
    backend.receiptRows.single['trip_id'] = _trip1;
    expect((await repository().readCashReceipt(_trip1))?.amountFils, 5201);
  });

  test('Cash earnings bounds paging by completion time, driver and UUID',
      () async {
    backend.pageRows = [
      {
        ..._trip(
            id: _trip2, driverId: _driver, createdAt: '2026-12-17T07:00:00Z'),
        'completed_at': '2026-12-18T07:20:00Z',
        'payment_method': 'cash',
      }
    ];
    final window = DriverEarningsWindow(
        DriverEarningsPeriod.today, DateTime.utc(2026, 12, 18, 12));
    final page =
        await repository().readCompletedCashPage(window, afterTripId: _trip1);
    expect(page.single.trip.tripId, _trip2);
    final filters = backend.requests.last.$2.queryParametersAll;
    expect(filters['driver_id'], ['eq.$_driver']);
    expect(filters['status'], ['eq.completed']);
    expect(filters['payment_method'], ['eq.cash']);
    expect(filters['id'], ['gt.$_trip1']);
    expect(filters['completed_at'], [
      'gte.2026-12-17T21:00:00.000Z',
      'lte.${window.asOf.add(driverCashClockSkewTolerance).toIso8601String()}',
    ]);
  });

  test(
      'Cash earnings orders by id ascending and succeeds with 2+ trips in a period',
      () async {
    backend.pageRows = [
      {
        ..._trip(
            id: _trip1, driverId: _driver, createdAt: '2026-12-18T06:00:00Z'),
        'completed_at': '2026-12-18T06:20:00Z',
        'payment_method': 'cash',
      },
      {
        ..._trip(
            id: _trip2, driverId: _driver, createdAt: '2026-12-18T07:00:00Z'),
        'completed_at': '2026-12-18T07:20:00Z',
        'payment_method': 'cash',
      },
    ];
    final window = DriverEarningsWindow(
        DriverEarningsPeriod.today, DateTime.utc(2026, 12, 18, 12));
    final page = await repository().readCompletedCashPage(window);
    expect(page.map((record) => record.trip.tripId), [_trip1, _trip2]);
    final order = backend.requests.last.$2.queryParameters['order'];
    expect(order, contains('id.asc'));
  });

  test(
      'Cash earnings tolerates minor server clock skew and empty location label',
      () async {
    final now = DateTime.utc(2026, 12, 18, 12);
    backend.pageRows = [
      {
        ..._trip(
            id: _trip1, driverId: _driver, createdAt: '2026-12-18T11:30:00Z'),
        'pickup': {'latitude': 31.95, 'longitude': 35.93, 'label': ''},
        'destination': {'latitude': 31.96, 'longitude': 35.94, 'label': '   '},
        'completed_at': now.add(const Duration(seconds: 60)).toIso8601String(),
        'payment_method': 'cash',
      }
    ];
    final window = DriverEarningsWindow(DriverEarningsPeriod.today, now);
    final page = await repository().readCompletedCashPage(window);
    expect(page.single.trip.tripId, _trip1);
    expect(page.single.trip.pickup.label, isNull);
    expect(page.single.trip.destination.label, isNull);
  });

  test('same-user JWT refresh stays authorized and caches profile check',
      () async {
    final repo = repository();
    backend.exactTrip = {
      ..._trip(
          id: _trip1, driverId: _driver, createdAt: '2026-12-18T07:00:00Z'),
      'completed_at': '2026-12-18T07:20:00Z',
      'payment_method': 'cash',
    };
    backend.pageRows = [backend.exactTrip!];
    backend.receiptRows = [
      {
        'id': _trip1,
        'trip_id': _trip1,
        'receipt_number': 'RX-1',
        'amount_paid_fils': 2400,
        'currency': 'JOD',
        'issued_at': '2026-12-18T07:20:00Z',
        'payment_method': 'cash',
      }
    ];
    await backend.setDriver(_driver); // replaces Session instance for same user
    final window = DriverEarningsWindow(
        DriverEarningsPeriod.today, DateTime.utc(2026, 12, 18, 12));
    final page = await repo.readCompletedCashPage(window);
    expect(page, hasLength(1));
    final receipt = await repo.readCashReceipt(_trip1);
    expect(receipt?.amountFils, 2400);
    final userChecks =
        backend.requests.where((r) => r.$2.path.endsWith('/users')).length;
    expect(userChecks, 1);
  });

  test('keyset pages use exact Driver filter and stable order', () async {
    const timestamp = '2026-11-28T10:00:00.000Z';
    backend.pageRows = [
      _trip(id: _trip2, driverId: _driver, createdAt: timestamp),
      _trip(id: _trip1, driverId: _driver, createdAt: timestamp),
    ];
    final reader = repository();

    final first = await reader.readPage(limit: 1);
    expect(first.trips.map((trip) => trip.tripId), [_trip2]);
    expect(first.nextCursor?.tripId, _trip2);
    final listRequest = backend.requests.lastWhere((request) =>
        request.$2.path.endsWith('/trips') &&
        !request.$2.queryParameters.containsKey('id'));
    expect(listRequest.$2.queryParameters['driver_id'], 'eq.$_driver');
    expect(
      listRequest.$2.queryParameters['order'],
      'created_at.desc.nullslast,id.desc.nullslast',
    );
    expect(listRequest.$2.queryParameters['limit'], '2');
    expect(
        listRequest.$2.queryParameters['select'], isNot(contains('payment')));
    expect(
        listRequest.$2.queryParameters['select'], isNot(contains('rider_id')));

    backend.pageRows = [
      _trip(id: _trip1, driverId: _driver, createdAt: timestamp),
    ];
    final second = await reader.readPage(limit: 1, cursor: first.nextCursor);
    expect(second.trips.single.tripId, _trip1);
    expect(second.nextCursor, isNull);
    final pageRequest = backend.requests.lastWhere((request) =>
        request.$2.path.endsWith('/trips') &&
        request.$2.queryParameters.containsKey('or'));
    expect(pageRequest.$2.queryParameters['or'], contains('id.lt.$_trip2'));
  });

  test('empty visible page is a valid empty result', () async {
    backend.pageRows = [];
    final page = await repository().readPage();
    expect(page.trips, isEmpty);
    expect(page.nextCursor, isNull);
  });

  test('blocked profile is rejected before Trip reads', () async {
    backend.blocked = true;
    await expectLater(
      repository().readPage(),
      throwsA(isA<DriverTripHistoryException>().having(
        (error) => error.failure,
        'failure',
        DriverTripHistoryFailure.unauthorized,
      )),
    );
    expect(
      backend.requests.any((request) => request.$2.path.endsWith('/trips')),
      isFalse,
    );
  });

  test('foreign Driver row returned by a broken adapter is rejected', () async {
    backend.pageRows = [
      _trip(
        id: _trip1,
        driverId: _otherDriver,
        createdAt: '2026-11-28T10:00:00.000Z',
      ),
    ];
    await expectLater(
      repository().readPage(),
      throwsA(isA<DriverTripHistoryException>()),
    );
  });

  test('exact detail binds canonical Trip ID and omits passenger notes',
      () async {
    backend.exactTrip = _trip(
      id: _trip1,
      driverId: _driver,
      createdAt: '2026-11-28T10:00:00.000Z',
    );
    final detail = await repository().readExactTrip(_trip1);

    expect(detail?.tripId, _trip1);
    expect(detail?.driverId, _driver);
    expect(detail?.pickup.label, 'Stored pickup');
    expect(detail?.destination.displayValue, '31.96, 35.94');
    expect(detail?.stops.single.location.label, 'Stored stop label');
    expect(detail?.stops.single.sequence, 1);
    final tripRequest = backend.requests.firstWhere((request) =>
        request.$2.path.endsWith('/trips') &&
        request.$2.queryParameters.containsKey('id'));
    expect(tripRequest.$2.queryParameters['id'], 'eq.$_trip1');
    expect(tripRequest.$2.queryParameters['driver_id'], 'eq.$_driver');
    final stopRequest = backend.requests
        .firstWhere((request) => request.$2.path.endsWith('/trip_stops'));
    expect(stopRequest.$2.queryParameters['select'], 'sequence,label,location');
    expect(stopRequest.$2.queryParameters['select'],
        isNot(contains('rider_note')));
  });

  test('hidden exact Trip remains unavailable', () async {
    backend.exactTrip = null;
    expect(await repository().readExactTrip(_trip1), isNull);
  });

  test('P0002 exact-read response is fail-closed, never a visible Trip',
      () async {
    backend.exactP0002 = true;
    await expectLater(
      repository().readExactTrip(_trip1),
      throwsA(isA<DriverTripHistoryException>().having(
        (error) => error.failure,
        'failure',
        DriverTripHistoryFailure.unavailable,
      )),
    );
  });

  test('exact read rejects another Driver Trip even if returned', () async {
    backend.exactTrip = _trip(
      id: _trip1,
      driverId: _otherDriver,
      createdAt: '2026-11-28T10:00:00.000Z',
    );
    await expectLater(
      repository().readExactTrip(_trip1),
      throwsA(isA<DriverTripHistoryException>()),
    );
  });

  test('SDK session replacement prevents a late page from publishing',
      () async {
    backend.pageRows = [
      _trip(
        id: _trip1,
        driverId: _driver,
        createdAt: '2026-11-28T10:00:00.000Z',
      ),
    ];
    backend.tripBarrier = Completer<void>();
    final pending = repository().readPage();
    await backend.tripsStarted.future;
    await backend.setDriver(_otherDriver);
    backend.tripBarrier!.complete();

    await expectLater(
      pending,
      throwsA(isA<DriverTripHistoryException>().having(
        (error) => error.failure,
        'failure',
        DriverTripHistoryFailure.staleSession,
      )),
    );
  });
}

class _NoProxyHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = (_) => 'DIRECT';
}
