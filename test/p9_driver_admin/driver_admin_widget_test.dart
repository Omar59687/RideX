import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/cash_payment.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_contract.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_controller.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_screen.dart';
import 'package:ridex/features/p9_driver_admin/fake_driver_admin_repository.dart';

const admin = AppUser(
  id: 'admin', name: 'Administrator', email: 'admin@example.invalid',
  role: RideRole.admin);
const driver = AppUser(
  id: 'driver', name: 'Driver One', email: 'driver@example.invalid',
  role: RideRole.driver, driverApprovalStatus: DriverApprovalStatus.pending);

Future<void> pumpWorkspace(WidgetTester tester,
    FakeDriverAdminRepository repo, String? session) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      driverAdminRepositoryProvider.overrideWithValue(repo),
      driverAdminSessionProvider.overrideWithValue(session),
    ],
    child: const MaterialApp(home: DriverAdminWorkspaceScreen()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('M01 missing fields say Unavailable, no demo rating',
      (tester) async {
    await pumpWorkspace(tester,
        FakeDriverAdminRepository(actors: [driver]), driver.id);
    expect(find.byKey(const Key('p9-m-driver-name')), findsOneWidget);
    expect(find.text('Driver One'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Unavailable'), findsWidgets);
    expect(find.text('4.9'), findsNothing);
    expect(find.text('Toyota Camry'), findsNothing);
  });

  testWidgets('M02 approve/reject interface is offline and responsive',
      (tester) async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    await pumpWorkspace(tester, repo, admin.id);
    expect(find.text('Admin dashboard'), findsOneWidget);
    expect(find.text('Driver application review'), findsOneWidget);
    await tester.tap(find.text('Approve (local)'));
    await tester.pumpAndSettle();
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('Approve (local)'), findsNothing);
    expect(find.byKey(const Key('p9-m-action-message')), findsOneWidget);
  });

  testWidgets('M02 error on decision is visible and can retry',
      (tester) async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    repo.nextDecisionFailure = DriverAdminFailure.unavailable;
    await pumpWorkspace(tester, repo, admin.id);
    await tester.tap(find.text('Reject (local)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('p9-m-action-error')), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    await tester.tap(find.text('Reject (local)'));
    await tester.pumpAndSettle();
    expect(find.text('Rejected'), findsOneWidget);
  });

  testWidgets('M03 Cash display is sanitized, selected means unpaid',
      (tester) async {
    final repo = FakeDriverAdminRepository(actors: [driver],
      trips: [DriverAdminTripView(
        id: 'local-trip', driverId: driver.id,
        status: DriverTripLifecycleStatus.completed,
        cash: CashPayment(
          paymentId: 'secret-pay-999',
          idempotencyKey: 'private-key-123',
          amountFils: 4200,
          version: 1,
          status: CashPaymentStatus.cashSelected,
        ),
      )]);
    await pumpWorkspace(tester, repo, driver.id);
    await tester.scrollUntilVisible(
      find.byKey(const Key('p9-m-trip-local-trip')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('p9-m-trip-local-trip')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Selected (unpaid)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('p9-m-trip-detail')), findsOneWidget);
    expect(find.text('Selected (unpaid)'), findsOneWidget);
    expect(find.text('JOD 4.20'), findsOneWidget);
    expect(find.textContaining('secret-pay'), findsNothing);
    expect(find.textContaining('private-key'), findsNothing);
    expect(find.text('Pay now'), findsNothing);
  });

  testWidgets('M03 missing Cash never creates invented amounts',
      (tester) async {
    final repo = FakeDriverAdminRepository(actors: [driver],
      trips: [const DriverAdminTripView(
        id: 'local-unknown', driverId: 'driver',
        status: DriverTripLifecycleStatus.accepted)]);
    await pumpWorkspace(tester, repo, driver.id);
    await tester.scrollUntilVisible(
      find.byKey(const Key('p9-m-trip-local-unknown')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('p9-m-trip-local-unknown')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Cash information unavailable.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cash information unavailable.'), findsOneWidget);
    expect(find.textContaining('JOD'), findsNothing);
  });

  testWidgets('unauthorized does not render profile or Trips',
      (tester) async {
    await pumpWorkspace(tester,
        FakeDriverAdminRepository(actors: [admin, driver]), 'stranger');
    expect(find.text('Access denied or session expired. Sign in again.'),
        findsOneWidget);
    expect(find.text('Driver One'), findsNothing);
    expect(find.text('Admin dashboard'), findsNothing);
  });

  testWidgets('empty, retryable failure and successful recovery',
      (tester) async {
    final repo = FakeDriverAdminRepository(actors: [driver]);
    repo.actorFailures[driver.id] = DriverAdminFailure.unavailable;
    await pumpWorkspace(tester, repo, driver.id);
    expect(find.text('Workspace unavailable.'), findsOneWidget);
    repo.actorFailures.remove(driver.id);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('No authorized Trips in this local session.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No authorized Trips in this local session.'),
        findsOneWidget);
  });

  testWidgets('signed-out default fails closed', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: DriverAdminWorkspaceScreen())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign in to access this workspace.'), findsOneWidget);
    expect(find.text('Admin dashboard'), findsNothing);
  });
}
