import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_contract.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_controller.dart';
import 'package:ridex/features/p9_driver_admin/fake_driver_admin_repository.dart';

const admin = AppUser(
  id: 'admin-1', name: 'Administrator', email: 'admin@example.invalid',
  role: RideRole.admin);
const driver = AppUser(
  id: 'driver-1', name: 'Driver One', email: 'driver@example.invalid',
  role: RideRole.driver,
  driverApprovalStatus: DriverApprovalStatus.pending);
const otherDriver = AppUser(
  id: 'driver-2', name: 'Driver Two', email: 'other@example.invalid',
  role: RideRole.driver,
  driverApprovalStatus: DriverApprovalStatus.approved);

DriverAdminTripView trip(String id, String driverId) => DriverAdminTripView(
  id: id, driverId: driverId, status: DriverTripLifecycleStatus.completed);

void main() {
  test('M01 missing vehicle fields stay unavailable, approval is canonical',
      () async {
    final repository = FakeDriverAdminRepository(actors: [admin, driver]);
    final controller = DriverAdminController(repository);
    controller.switchSession(driver.id);
    await controller.load();
    expect(controller.phase, DriverAdminPhase.ready);
    expect(controller.profile?.vehicle, isNull);
    expect(controller.profile?.driver.driverApprovalStatus,
        DriverApprovalStatus.pending);
    expect(availableText(controller.profile?.vehicle?.plate), 'Unavailable');
    controller.dispose();
  });

  test('M01 invalid or blocked identity is never allowed', () async {
    final blocked = AppUser(
        id: 'blocked', name: 'Blocked', email: '', role: RideRole.admin,
        isBlocked: true);
    final repo = FakeDriverAdminRepository(actors: [driver, blocked]);
    expect(await repo.readActor('unknown'),
        isA<DriverAdminDenied<AppUser>>());
    expect(await repo.readActor(blocked.id),
        isA<DriverAdminDenied<AppUser>>());
    final controller = DriverAdminController(repo);
    controller.switchSession('unknown');
    await controller.load();
    expect(controller.phase, DriverAdminPhase.expired);
    expect(controller.profile, isNull);
    controller.dispose();
  });

  test('M02 admin can locally approve exactly one pending application',
      () async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver, otherDriver]);
    final controller = DriverAdminController(repo);
    controller.switchSession(admin.id);
    await controller.load();
    expect(controller.phase, DriverAdminPhase.ready);
    expect(controller.applications.length, 2);
    expect(await controller.reviewDriver(
        driver.id, DriverApprovalStatus.approved), isTrue);
    expect(controller.applications
            .singleWhere((a) => a.driver.id == driver.id).status,
        DriverApprovalStatus.approved);
    expect(await controller.reviewDriver(
        driver.id, DriverApprovalStatus.rejected), isFalse);
    final result = await repo.readApplications(
        admin.id, offset: 0, limit: 10);
    final items = (result as DriverAdminSuccess<
        DriverAdminPage<DriverApplicationView>>).value.items;
    expect(items.first.status, DriverApprovalStatus.approved);
    controller.dispose();
  });

  test('M02 non-admin rejected, conflict and server-style failure handled',
      () async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    expect(await repo.reviewApplication(
        driver.id, driver.id, DriverApprovalStatus.approved),
        isA<DriverAdminDenied<DriverApplicationView>>());
    expect(await repo.reviewApplication(
        admin.id, driver.id, DriverApprovalStatus.pending),
        isA<DriverAdminDenied<DriverApplicationView>>());

    final controller = DriverAdminController(repo);
    controller.switchSession(admin.id);
    await controller.load();
    repo.nextDecisionFailure = DriverAdminFailure.unavailable;
    expect(await controller.reviewDriver(
        driver.id, DriverApprovalStatus.rejected), isFalse);
    expect(controller.phase, DriverAdminPhase.ready);
    expect(controller.actionError, isNotNull);
    expect(controller.applications.first.status, DriverApprovalStatus.pending);
    expect(await controller.reviewDriver(
        driver.id, DriverApprovalStatus.rejected), isTrue);
    controller.dispose();
  });

  test('M03 trip read/list are driver-scoped; Admin sees only read data',
      () async {
    final repo = FakeDriverAdminRepository(
      actors: [admin, driver, otherDriver],
      trips: [trip('t1', driver.id), trip('t2', otherDriver.id)]);
    final driverPage = await repo.readTrips(driver.id, offset: 0, limit: 10);
    expect((driverPage as DriverAdminSuccess<
        DriverAdminPage<DriverAdminTripView>>).value.items
            .map((t) => t.id).toList(), ['t1']);
    expect(await repo.readTrip(driver.id, 't2'),
        isA<DriverAdminDenied<DriverAdminTripView>>());
    expect(await repo.readTrip(admin.id, 't2'),
        isA<DriverAdminSuccess<DriverAdminTripView>>());
    expect(await repo.readTrip(admin.id, 'missing'),
        isA<DriverAdminDenied<DriverAdminTripView>>());
  });

  test('M03 explicit pagination stops at correct boundary', () async {
    final repo = FakeDriverAdminRepository(
      actors: [admin, driver],
      trips: [for (var i = 0; i < 24; i++) trip('t${i.toString().padLeft(2, '0')}', driver.id)]);
    final controller = DriverAdminController(repo);
    controller.switchSession(driver.id);
    await controller.load();
    expect(controller.trips.length, 10);
    expect(controller.nextTripOffset, 10);
    await controller.loadMoreTrips();
    expect(controller.trips.length, 20);
    await controller.loadMoreTrips();
    expect(controller.trips.length, 24);
    expect(controller.nextTripOffset, isNull);
    controller.dispose();
  });

  test('expired session clears all previously visible information', () async {
    final repo = FakeDriverAdminRepository(
      actors: [admin, driver], trips: [trip('t1', driver.id)]);
    final controller = DriverAdminController(repo);
    controller.switchSession(driver.id);
    await controller.load();
    expect(controller.trips, isNotEmpty);
    repo.actorFailures[driver.id] = DriverAdminFailure.expired;
    await controller.load();
    expect(controller.phase, DriverAdminPhase.expired);
    expect(controller.trips, isEmpty);
    expect(controller.profile, isNull);
    controller.dispose();
  });

  test('session switch fences a delayed response after logout', () async {
    final completer = Completer<DriverAdminResult<AppUser>>();
    final repo = _SlowRepository(completer.future);
    final controller = DriverAdminController(repo);
    controller.switchSession(driver.id);
    controller.switchSession(null);
    completer.complete(const DriverAdminSuccess(driver));
    await Future<void>.delayed(Duration.zero);
    expect(controller.phase, DriverAdminPhase.signedOut);
    expect(controller.actor, isNull);
    controller.dispose();
  });

  test('empty admin page and read error followed by successful retry',
      () async {
    final repo = FakeDriverAdminRepository(actors: [admin]);
    final controller = DriverAdminController(repo);
    controller.switchSession(admin.id);
    await controller.load();
    expect(controller.applications, isEmpty);
    expect(controller.trips, isEmpty);
    repo.actorFailures[admin.id] = DriverAdminFailure.unavailable;
    await controller.load();
    expect(controller.phase, DriverAdminPhase.error);
    repo.actorFailures.remove(admin.id);
    await controller.load();
    expect(controller.phase, DriverAdminPhase.ready);
    controller.dispose();
  });
}

class _SlowRepository implements DriverAdminRepository {
  _SlowRepository(this.result);
  final Future<DriverAdminResult<AppUser>> result;
  @override
  Future<DriverAdminResult<AppUser>> readActor(String actorId) => result;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
