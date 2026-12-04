import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/cash_payment.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_contract.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_controller.dart';
import 'package:ridex/features/p9_driver_admin/fake_driver_admin_repository.dart';

const admin = AppUser(
  id: 'admin-1',
  name: 'Administrator',
  email: 'admin@example.invalid',
  role: RideRole.admin,
);
const driver = AppUser(
  id: 'driver-1',
  name: 'Driver One',
  email: 'driver@example.invalid',
  role: RideRole.driver,
  driverApprovalStatus: DriverApprovalStatus.pending,
);
const otherDriver = AppUser(
  id: 'driver-2',
  name: 'Driver Two',
  email: 'other@example.invalid',
  role: RideRole.driver,
  driverApprovalStatus: DriverApprovalStatus.approved,
);

DriverAdminTripView trip(String id, String driverId, {DateTime? created}) {
  final when = created ?? DateTime.utc(2026, 12, 3);
  return DriverAdminTripView(
    id: id,
    riderId: 'rider-1',
    driverId: driverId,
    status: DriverTripLifecycleStatus.completed,
    createdAt: when,
    updatedAt: when,
    version: 1,
  );
}

void main() {
  test('M01 absent Driver vehicle data stays explicitly unavailable', () async {
    final repo = FakeDriverAdminRepository(actors: [driver]);
    final controller = DriverAdminController(repo);
    controller.switchSession(driver.id);
    await controller.load();
    expect(controller.phase, DriverAdminPhase.ready);
    expect(
      controller.profile?.driver.driverApprovalStatus,
      DriverApprovalStatus.pending,
    );
    expect(availableText(controller.profile?.vehicle?.plate), 'Unavailable');
    controller.dispose();
  });

  test('M01 blocked and unauthorized identities are rejected', () async {
    const blocked = AppUser(
      id: 'blocked',
      name: 'Blocked',
      email: 'blocked@example.invalid',
      role: RideRole.admin,
      isBlocked: true,
    );
    final repo = FakeDriverAdminRepository(actors: [driver, blocked]);
    expect(await repo.readActor('other'), isA<DriverAdminDenied<AppUser>>());
    expect(await repo.readActor('blocked'), isA<DriverAdminDenied<AppUser>>());
    final controller = DriverAdminController(repo);
    controller.switchSession('other');
    await controller.load();
    expect(controller.phase, DriverAdminPhase.unauthorized);
    controller.dispose();
  });

  test('M02 rejection reason validates 1..500 characters', () {
    expect(validateRejectionReason('   '), isNotNull);
    expect(validateRejectionReason(List.filled(501, 'x').join()), isNotNull);
    expect(validateRejectionReason('  needs documents  '), isNull);
    expect(validateRejectionReason('line\nbreak'), isNotNull);
  });

  test('M02 version-aware approval increments the version', () async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    final before = await repo.readApplications(
      admin.id,
      status: DriverApprovalStatus.pending,
      limit: 10,
    );
    final item =
        (before as DriverAdminSuccess<DriverAdminPage<DriverApplicationView>>)
            .value
            .items
            .single;
    expect(item.version, 1);
    final result = await repo.reviewApplication(
      admin.id,
      driver.id,
      item.version,
      DriverApprovalStatus.approved,
    );
    final approved =
        (result as DriverAdminSuccess<DriverApplicationView>).value;
    expect(approved.version, 2);
    expect(approved.status, DriverApprovalStatus.approved);
    expect(approved.rejectionReason, isNull);
    final pending = await repo.readApplications(
      admin.id,
      status: DriverApprovalStatus.pending,
      limit: 10,
    );
    expect(
      (pending as DriverAdminSuccess<DriverAdminPage<DriverApplicationView>>)
          .value
          .items,
      isEmpty,
    );
  });

  test('M02 stale version is denied instead of overwriting', () async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    await repo.reviewApplication(
      admin.id,
      driver.id,
      1,
      DriverApprovalStatus.approved,
    );
    final stale = await repo.reviewApplication(
      admin.id,
      driver.id,
      1,
      DriverApprovalStatus.rejected,
      rejectionReason: 'Old request',
    );
    expect(
      (stale as DriverAdminDenied<DriverApplicationView>).reason,
      DriverAdminFailure.stale,
    );
  });

  test('M02 rejection requires a reason and approval clears it', () async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    final invalid = await repo.reviewApplication(
      admin.id,
      driver.id,
      1,
      DriverApprovalStatus.rejected,
    );
    expect(
      (invalid as DriverAdminDenied<DriverApplicationView>).reason,
      DriverAdminFailure.validation,
    );
    final rejected = await repo.reviewApplication(
      admin.id,
      driver.id,
      1,
      DriverApprovalStatus.rejected,
      rejectionReason: '  Missing licence documents  ',
    );
    final r = (rejected as DriverAdminSuccess<DriverApplicationView>).value;
    expect(r.rejectionReason, 'Missing licence documents');
    final approved = await repo.reviewApplication(
      admin.id,
      driver.id,
      2,
      DriverApprovalStatus.approved,
    );
    final a = (approved as DriverAdminSuccess<DriverApplicationView>).value;
    expect(a.rejectionReason, isNull);
    expect(a.version, 3);
  });

  test('M02 non-admin cannot decide another Driver application', () async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    expect(
      await repo.reviewApplication(
        driver.id,
        driver.id,
        1,
        DriverApprovalStatus.approved,
      ),
      isA<DriverAdminDenied<DriverApplicationView>>(),
    );
  });

  test(
    'M02 controller handles stale decisions with refresh guidance',
    () async {
      final repo = FakeDriverAdminRepository(actors: [admin, driver]);
      final controller = DriverAdminController(repo);
      controller.switchSession(admin.id);
      await controller.load();
      repo.nextDecisionFailure = DriverAdminFailure.stale;
      expect(
        await controller.reviewDriver(driver.id, DriverApprovalStatus.approved),
        isFalse,
      );
      expect(controller.phase, DriverAdminPhase.ready);
      expect(controller.actionError, contains('Refresh'));
      expect(controller.applications.single.version, 1);
      controller.dispose();
    },
  );

  test('M02 filtering approved applications after an approval', () async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    final controller = DriverAdminController(repo);
    controller.switchSession(admin.id);
    await controller.load();
    expect(
      await controller.reviewDriver(driver.id, DriverApprovalStatus.approved),
      isTrue,
    );
    expect(controller.applications, isEmpty);
    await controller.setApplicationStatus(DriverApprovalStatus.approved);
    expect(controller.applications.single.version, 2);
    controller.dispose();
  });

  test('M02 keyset application cursor preserves timestamp ties', () async {
    final timestamp = DateTime.utc(2026, 12, 3);
    const secondPending = AppUser(
      id: 'driver-3',
      name: 'Third Driver',
      email: 'third@example.invalid',
      role: RideRole.driver,
      driverApprovalStatus: DriverApprovalStatus.pending,
    );
    final repo = FakeDriverAdminRepository(
      actors: [admin, driver, secondPending, otherDriver],
      applicationCreatedAt: {
        driver.id: timestamp,
        secondPending.id: timestamp,
        otherDriver.id: timestamp,
      },
    );
    final page1 = await repo.readApplications(
      admin.id,
      status: DriverApprovalStatus.pending,
      limit: 1,
    );
    final first =
        (page1 as DriverAdminSuccess<DriverAdminPage<DriverApplicationView>>)
            .value;
    expect(first.items.single.driver.id, secondPending.id);
    expect(first.nextCursor, isNotNull);
    final page2 = await repo.readApplications(
      admin.id,
      status: DriverApprovalStatus.pending,
      limit: 1,
      cursor: first.nextCursor,
    );
    final second =
        (page2 as DriverAdminSuccess<DriverAdminPage<DriverApplicationView>>)
            .value;
    expect(second.items.single.driver.id, driver.id);
    expect(second.nextCursor, isNull);
    final invalid = await repo.readApplications(
      admin.id,
      status: DriverApprovalStatus.pending,
      limit: 51,
    );
    expect(
      invalid,
      isA<DriverAdminDenied<DriverAdminPage<DriverApplicationView>>>(),
    );
  });

  test('M03 Trips use canonical fields; Cash cannot be inferred', () async {
    final record = trip('t1', driver.id);
    expect(record.riderId, 'rider-1');
    expect(record.version, 1);
    expect(record.createdAt.isUtc, isTrue);
    expect(record.completedAt, isNull);
  });

  test('M03 Driver sees only owned Trips; Admin can read exact Trip', () async {
    final repo = FakeDriverAdminRepository(
      actors: [admin, driver, otherDriver],
      trips: [trip('t1', driver.id), trip('t2', otherDriver.id)],
    );
    final page = await repo.readTrips(driver.id, limit: 10);
    final visible =
        (page as DriverAdminSuccess<DriverAdminPage<DriverAdminTripView>>)
            .value
            .items;
    expect(visible.map((t) => t.id).toList(), ['t1']);
    expect(
      await repo.readTrip(driver.id, 't2'),
      isA<DriverAdminDenied<DriverAdminTripView>>(),
    );
    expect(
      await repo.readTrip(admin.id, 't2'),
      isA<DriverAdminSuccess<DriverAdminTripView>>(),
    );
    expect(
      await repo.readTrip(admin.id, 'unknown'),
      isA<DriverAdminDenied<DriverAdminTripView>>(),
    );
  });

  test('M03 Trip keyset pagination advances without repeats', () async {
    final repo = FakeDriverAdminRepository(
      actors: [admin, driver],
      trips: [
        for (var i = 0; i < 24; i++)
          trip(
            't${i.toString().padLeft(2, '0')}',
            driver.id,
            created: DateTime.utc(2026, 12, 3),
          ),
      ],
    );
    final controller = DriverAdminController(repo);
    controller.switchSession(driver.id);
    await controller.load();
    expect(controller.trips.length, 10);
    expect(controller.nextTripCursor, isNotNull);
    await controller.loadMoreTrips();
    expect(controller.trips.length, 20);
    await controller.loadMoreTrips();
    expect(controller.trips.length, 24);
    expect(controller.trips.map((t) => t.id).toSet().length, 24);
    expect(controller.nextTripCursor, isNull);
    controller.dispose();
  });

  test('M03 canonical Cash only comes from separate Admin read', () async {
    final cash = DriverAdminCashView(
      paymentId: 'pay-1',
      bookingRequestId: 'booking-1',
      tripId: 't1',
      finalAmountFils: 4200,
      currency: 'JOD',
      status: CashPaymentStatus.cashSelected,
      version: 1,
    );
    final repo = FakeDriverAdminRepository(
      actors: [admin, driver],
      trips: [trip('t1', driver.id)],
      cashPayments: [cash],
    );
    final driverRead = await repo.readCashPayments(driver.id);
    expect(driverRead, isA<DriverAdminDenied<List<DriverAdminCashView>>>());
    final adminRead = await repo.readCashPayments(admin.id);
    final paid = (adminRead as DriverAdminSuccess<List<DriverAdminCashView>>)
        .value
        .single
        .payment;
    expect(paid.amountFils, 4200);
    expect(paid.isPaid, isFalse);
  });

  test('session expiry wipes all prior visible information', () async {
    final repo = FakeDriverAdminRepository(
      actors: [driver],
      trips: [trip('t1', driver.id)],
    );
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

  test('logout fences a delayed async read', () async {
    final completer = Completer<DriverAdminResult<AppUser>>();
    final controller = DriverAdminController(_SlowRepo(completer.future));
    controller.switchSession(driver.id);
    controller.switchSession(null);
    completer.complete(const DriverAdminSuccess(driver));
    await Future<void>.delayed(Duration.zero);
    expect(controller.phase, DriverAdminPhase.signedOut);
    expect(controller.actor, isNull);
    controller.dispose();
  });

  test('empty state and failure can recover with local retry', () async {
    final repo = FakeDriverAdminRepository(actors: [admin]);
    final controller = DriverAdminController(repo);
    controller.switchSession(admin.id);
    await controller.load();
    expect(controller.applications, isEmpty);
    expect(controller.cashPayments, isEmpty);
    repo.actorFailures[admin.id] = DriverAdminFailure.unavailable;
    await controller.load();
    expect(controller.phase, DriverAdminPhase.error);
    repo.actorFailures.remove(admin.id);
    await controller.load();
    expect(controller.phase, DriverAdminPhase.ready);
    controller.dispose();
  });
}

class _SlowRepo implements DriverAdminRepository {
  _SlowRepo(this.result);
  final Future<DriverAdminResult<AppUser>> result;
  @override
  Future<DriverAdminResult<AppUser>> readActor(String actorId) => result;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
