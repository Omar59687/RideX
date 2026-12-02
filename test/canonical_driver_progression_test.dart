import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/features/driver_flow/application/canonical_driver_progression.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'helpers/fake_canonical_driver_port.dart' as fixture;

void main() {
  late fixture.FakeCanonicalDriverPort port;
  late CanonicalDriverProgression progression;
  late List<(String, int, DriverTripLifecycleStatus, String)> requests;
  late bool current;
  late bool activeVehicle;
  Future<void> Function()? response;

  setUp(() {
    current = true;
    activeVehicle = true;
    response = null;
    requests = [];
    port = fixture.FakeCanonicalDriverPort()..accept();
    final repository = CanonicalDriverRepository(port);
    addTearDown(repository.dispose);
    progression = CanonicalDriverProgression(
      repository: repository,
      driverId: fixture.driverId,
      vehicleId: fixture.vehicleId,
      isCurrent: () => current,
      readVehicle: () async => {
        'id': fixture.vehicleId,
        'driver_id': fixture.driverId,
        'is_active': activeVehicle,
      },
      dispatch: (trip, status, key) async {
        requests.add((trip.id, trip.version, status, key));
        if (response != null) await response!();
        port.trip = {
          ...port.trip!,
          'status': status.backendValue,
          'version': trip.version + 1
        };
      },
    );
    addTearDown(progression.dispose);
  });

  test('progresses the exact active Cash trip and stops at in progress',
      () async {
    await progression.refresh();
    for (final status in [
      DriverTripLifecycleStatus.driverArriving,
      DriverTripLifecycleStatus.driverArrived,
      DriverTripLifecycleStatus.inProgress,
    ]) {
      expect(progression.nextStatus, status);
      await progression.advance();
      expect(progression.trip?.status, status);
    }
    await progression.advance();
    expect(requests.map((request) => request.$1), everyElement(fixture.tripId));
    expect(requests.map((request) => request.$2), [1, 2, 3]);
    expect(requests.map((request) => request.$4).toSet(), hasLength(3));
  });

  test('double action and unverified RPC outcome never replay', () async {
    await progression.refresh();
    final pending = Completer<void>();
    final dispatched = Completer<void>();
    response = () {
      dispatched.complete();
      return pending.future;
    };
    final first = progression.advance();
    await dispatched.future;
    await progression.advance();
    pending.completeError(StateError('lost response'));
    await first;
    expect(requests, hasLength(1));
    expect(progression.unverified, isTrue);
    await progression.refresh();
    await progression.advance();
    expect(requests, hasLength(1));
  });

  test('stale version and inactive vehicle prevent dispatch', () async {
    await progression.refresh();
    port.trip!['version'] = 2;
    await progression.advance();
    expect(requests, isEmpty);
    await progression.refresh();
    activeVehicle = false;
    await progression.advance();
    expect(requests, isEmpty);
  });

  test('connection or session loss during preflight prevents dispatch',
      () async {
    await progression.refresh();
    port.beforeRead = (_) async => current = false;
    await progression.advance();
    expect(progression.trip, isNull);
    expect(requests, isEmpty);
  });
}
