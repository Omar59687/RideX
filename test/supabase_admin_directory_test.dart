import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ridex/core/repositories/supabase_admin_directory.dart';
import 'package:ridex/features/admin_directory/admin_directory_contract.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _id = 'd3000000-0000-4000-8000-000000000011';
const _admin = 'd3000000-0000-4000-8000-000000000020';
final _created = DateTime.utc(2026, 12, 20, 10);
Map<String, Object?> _item() => {
      'id': _id,
      'name': 'Driver One',
      'email': 'one@example.test',
      'role': 'driver',
      'blocked': false,
      'version': 3,
      'created_at': _created.toIso8601String(),
      'completed_rides': 4,
      'approval': 'approved',
      'availability': 'available',
      'vehicle': {
        'make': 'Toyota',
        'model': 'Corolla',
        'year': 2024,
        'color': 'White',
        'plate': 'ABC 123'
      },
    };

http.Response _response(Object body,
        {required http.BaseRequest request, int status = 200}) =>
    http.Response(jsonEncode(body), status,
        request: request, headers: {'content-type': 'application/json'});

void main() {
  test('reads the bounded authorized projection and sends the cursor',
      () async {
    late http.Request request;
    final client = SupabaseClient('https://fixture.invalid', 'test-key',
        httpClient: MockClient((r) async {
      request = r;
      return _response({
        'items': [_item()],
        'counts': {'total': 1, 'available': 1},
        'next_cursor': {'created_at': _created.toIso8601String(), 'id': _id},
      }, request: r);
    }));
    addTearDown(client.dispose);
    final directory = SupabaseAdminDirectory(client, () => true, _admin);
    final page = await directory.readDirectory(
        AdminDirectoryRole.driver, 'all', ' Toyota ',
        cursor:
            AdminDirectoryCursor(_created.add(const Duration(days: 1)), _id));
    expect(request.url.path, '/rest/v1/rpc/admin_heritage_account_directory');
    final params = jsonDecode(request.body) as Map<String, dynamic>;
    expect(params['requested_query'], 'Toyota');
    expect(params['requested_limit'], 20);
    expect(params['cursor_user_id'], _id);
    expect(page.people.single.vehicle?.plate, 'ABC 123');
    expect(page.next?.id, _id);
  });

  test('rejects a foreign role and a stale version response', () async {
    var update = false;
    final client = SupabaseClient('https://fixture.invalid', 'test-key',
        httpClient: MockClient((r) async {
      if (update) {
        return _response({'code': '40001', 'message': 'stale'},
            request: r, status: 409);
      }
      return _response({
        'items': [
          {..._item(), 'role': 'rider'}
        ],
        'counts': {'total': 1},
        'next_cursor': null
      }, request: r);
    }));
    addTearDown(client.dispose);
    final directory = SupabaseAdminDirectory(client, () => true, _admin);
    await expectLater(
        directory.readDirectory(AdminDirectoryRole.driver, 'all', ''),
        throwsA(isA<AdminDirectoryException>().having(
            (e) => e.failure, 'failure', AdminDirectoryFailure.unavailable)));
    update = true;
    final person = AdminDirectoryPerson(
        id: _id,
        name: 'Driver One',
        email: 'one@example.test',
        role: AdminDirectoryRole.driver,
        blocked: false,
        version: 3,
        createdAt: _created,
        completedRides: 4);
    await expectLater(
        directory.setBlocked(person, true, 'Review'),
        throwsA(isA<AdminDirectoryException>()
            .having((e) => e.failure, 'failure', AdminDirectoryFailure.stale)));
  });

  test('late response is discarded after session replacement', () async {
    var current = true;
    final started = Completer<http.Request>();
    final response = Completer<http.Response>();
    final client = SupabaseClient('https://fixture.invalid', 'test-key',
        httpClient: MockClient((r) async {
      started.complete(r);
      return response.future;
    }));
    addTearDown(client.dispose);
    final directory = SupabaseAdminDirectory(client, () => current, _admin);
    final pending =
        directory.readDirectory(AdminDirectoryRole.driver, 'all', '');
    final request = await started.future;
    current = false;
    response.complete(_response({
      'items': [_item()],
      'counts': {'total': 1},
      'next_cursor': null
    }, request: request));
    await expectLater(
        pending,
        throwsA(isA<AdminDirectoryException>().having(
            (e) => e.failure, 'failure', AdminDirectoryFailure.expired)));
  });
}
