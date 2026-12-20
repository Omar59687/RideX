import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/features/driver_home/presentation/providers/canonical_home_availability.dart';

class FakeTransport implements HomeAvailabilityTransport {
  @override
  String? currentUserId = 'driver-a';
  Map<String, dynamic> profileRow = {'approval_status': 'approved'};
  Map<String, dynamic> availabilityRow = {
    'state': 'offline',
    'version': 8,
    'vehicle_id': null
  };
  List<Map<String, dynamic>> vehicles = [
    {'id': 'vehicle-a'}
  ];
  Map<String, dynamic>? command;
  Object? commandError;
  @override
  Future<Map<String, dynamic>> profile(String id) async => profileRow;
  @override
  Future<Map<String, dynamic>> availability(String id) async => availabilityRow;
  @override
  Future<List<Map<String, dynamic>>> activeVehicles(String id) async =>
      vehicles;
  @override
  Future<void> setAvailability(Map<String, dynamic> params) async {
    command = Map.of(params);
    if (commandError != null) throw commandError!;
  }
}

void main() {
  late FakeTransport transport;
  late SupabaseHomeAvailabilityRepository repository;
  setUp(() {
    transport = FakeTransport();
    repository = SupabaseHomeAvailabilityRepository.transport(transport);
  });

  test('maps canonical state and version, selecting sole active owned vehicle',
      () async {
    final result = await repository.read('driver-a');
    expect(result.state, DriverAvailabilityState.offline);
    expect(result.version, 8);
    expect(result.eligibleVehicleId, 'vehicle-a');
  });

  test(
      'keeps current eligible vehicle and rejects ambiguous vehicle eligibility',
      () async {
    transport.availabilityRow = {
      'state': 'available',
      'version': 9,
      'vehicle_id': 'vehicle-b'
    };
    transport.vehicles = [
      {'id': 'vehicle-a'},
      {'id': 'vehicle-b'}
    ];
    expect((await repository.read('driver-a')).eligibleVehicleId, 'vehicle-b');
    transport.availabilityRow = {
      'state': 'offline',
      'version': 10,
      'vehicle_id': null
    };
    expect((await repository.read('driver-a')).eligibleVehicleId, isNull);
  });

  test('never substitutes another vehicle for an invalid association',
      () async {
    for (final vehicle in [null, 'foreign']) {
      transport.availabilityRow = {
        'state': 'available',
        'version': 9,
        'vehicle_id': vehicle
      };
      await expectLater(repository.read('driver-a'), throwsFormatException);
    }
  });

  test('sends exact versioned RPC parameters', () async {
    await repository.set('driver-a', 'vehicle-a', true, 8);
    expect(transport.command, {
      'requested_state': 'available',
      'requested_vehicle_id': 'vehicle-a',
      'expected_version': 8
    });
    await repository.set('driver-a', 'vehicle-a', false, 9);
    expect(transport.command, {
      'requested_state': 'offline',
      'requested_vehicle_id': null,
      'expected_version': 9
    });
  });

  test('propagates stale version conflict without retry', () async {
    transport.commandError = StateError('40001 stale');
    await expectLater(
        repository.set('driver-a', 'vehicle-a', true, 8), throwsStateError);
    expect(transport.command, isNotNull);
  });

  test('rejects unauthorized and malformed canonical responses', () async {
    transport.currentUserId = 'other';
    await expectLater(repository.read('driver-a'),
        throwsA(isA<HomeAvailabilityUnauthorized>()));
    transport.currentUserId = 'driver-a';
    transport.profileRow = {'approval_status': 'pending'};
    await expectLater(repository.read('driver-a'),
        throwsA(isA<HomeAvailabilityUnauthorized>()));
    transport.profileRow = {'approval_status': 'approved'};
    transport.availabilityRow = {'state': 'nonsense', 'version': 'bad'};
    await expectLater(repository.read('driver-a'), throwsArgumentError);
  });

  test('response loss is surfaced and repository never replays mutation',
      () async {
    transport.commandError = StateError('response lost');
    await expectLater(
        repository.set('driver-a', 'vehicle-a', true, 8), throwsStateError);
    expect(transport.command, isNotNull);
  });
}
