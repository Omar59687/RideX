import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_home/presentation/providers/canonical_home_availability.dart';

AppUser driver(String id, {bool approved = true}) => AppUser(
      id: id,
      name: id,
      email: '$id@example.test',
      role: RideRole.driver,
      driverApprovalStatus: approved
          ? DriverApprovalStatus.approved
          : DriverApprovalStatus.pending,
    );

class FakeRepository implements HomeAvailabilityRepository {
  HomeAvailabilitySnapshot snapshot = const HomeAvailabilitySnapshot(
      state: DriverAvailabilityState.offline,
      version: 1,
      eligibleVehicleId: 'vehicle-a');
  final commands = <(String, String, bool, int)>[];
  Completer<void>? gate;
  bool loseResponse = false;
  @override
  Future<HomeAvailabilitySnapshot> read(String driverId) async => snapshot;
  @override
  Future<void> set(
      String driverId, String vehicleId, bool online, int version) async {
    commands.add((driverId, vehicleId, online, version));
    await gate?.future;
    snapshot = HomeAvailabilitySnapshot(
        state: online
            ? DriverAvailabilityState.available
            : DriverAvailabilityState.offline,
        version: version + 1,
        vehicleId: online ? vehicleId : null,
        eligibleVehicleId: vehicleId);
    if (loseResponse) throw StateError('response lost after commit');
  }
}

class FakeSessionController extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(driver('driver-a'));
  void replace(AppUser? user) => state = user == null
      ? const SessionState.unauthenticated()
      : SessionState.fromUser(user);
}

void main() {
  late FakeRepository repository;
  late ProviderContainer container;
  late FakeSessionController session;
  late ProviderSubscription<HomeAvailability> subscription;
  setUp(() {
    repository = FakeRepository();
    container = ProviderContainer(overrides: [
      sessionControllerProvider.overrideWith(FakeSessionController.new),
      homeAvailabilityRepositoryProvider.overrideWith((ref) => repository),
    ]);
    subscription = container.listen(homeAvailabilityProvider, (_, __) {});
    session = container.read(sessionControllerProvider.notifier)
        as FakeSessionController;
  });
  tearDown(() {
    subscription.close();
    container.dispose();
  });

  test('reads canonical state and dispatches one versioned online transition',
      () async {
    await Future<void>.delayed(Duration.zero);
    expect(container.read(homeAvailabilityProvider).state,
        DriverAvailabilityState.offline);
    await container.read(homeAvailabilityProvider.notifier).setOnline(true);
    expect(repository.commands, [('driver-a', 'vehicle-a', true, 1)]);
    expect(container.read(homeAvailabilityProvider).state,
        DriverAvailabilityState.available);
    expect(container.read(homeAvailabilityProvider).version, 2);
  });

  test('unapproved driver is denied before repository read or write', () async {
    session.replace(driver('driver-a', approved: false));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(homeAvailabilityProvider).phase,
        HomeAvailabilityPhase.unauthorized);
    expect(repository.commands, isEmpty);
  });

  test('missing vehicle prevents online transition', () async {
    repository.snapshot = const HomeAvailabilitySnapshot(
        state: DriverAvailabilityState.offline, version: 1);
    await container.read(homeAvailabilityProvider.notifier).refresh();
    await container.read(homeAvailabilityProvider.notifier).setOnline(true);
    expect(repository.commands, isEmpty);
  });

  test('response loss reconciles from authoritative read without replay',
      () async {
    repository.loseResponse = true;
    await Future<void>.delayed(Duration.zero);
    await container.read(homeAvailabilityProvider.notifier).setOnline(true);
    expect(repository.commands, hasLength(1));
    expect(container.read(homeAvailabilityProvider).phase,
        HomeAvailabilityPhase.unknown);
    expect(container.read(homeAvailabilityProvider).state,
        DriverAvailabilityState.available);
  });

  test('concurrent mutation is ignored and post-trip read controls state',
      () async {
    repository.gate = Completer<void>();
    await Future<void>.delayed(Duration.zero);
    final controller = container.read(homeAvailabilityProvider.notifier);
    final first = controller.setOnline(true);
    await Future<void>.delayed(Duration.zero);
    await controller.setOnline(false);
    expect(repository.commands, hasLength(1));
    repository.gate!.complete();
    await first;
    repository.snapshot = const HomeAvailabilitySnapshot(
        state: DriverAvailabilityState.offline,
        version: 3,
        eligibleVehicleId: 'vehicle-a');
    await controller.refresh();
    expect(container.read(homeAvailabilityProvider).state,
        DriverAvailabilityState.offline);
  });

  test('session replacement rejects the old command response', () async {
    repository.gate = Completer<void>();
    await Future<void>.delayed(Duration.zero);
    final pending =
        container.read(homeAvailabilityProvider.notifier).setOnline(true);
    await Future<void>.delayed(Duration.zero);
    session.replace(driver('driver-b'));
    repository.gate!.complete();
    await pending;
    expect(repository.commands.single.$1, 'driver-a');
    expect(container.read(homeAvailabilityProvider).phase,
        HomeAvailabilityPhase.loading);
  });
}
