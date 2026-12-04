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
  id: 'admin',
  name: 'Administrator',
  email: 'admin@example.invalid',
  role: RideRole.admin,
);
const driver = AppUser(
  id: 'driver',
  name: 'Driver One',
  email: 'driver@example.invalid',
  role: RideRole.driver,
  driverApprovalStatus: DriverApprovalStatus.pending,
);

DriverAdminTripView trip(String id) => DriverAdminTripView(
      id: id,
      riderId: 'rider',
      driverId: driver.id,
      status: DriverTripLifecycleStatus.completed,
      createdAt: DateTime.utc(2026, 12, 3),
      updatedAt: DateTime.utc(2026, 12, 3),
      version: 4,
    );

Future<void> pumpWorkspace(
  WidgetTester tester,
  FakeDriverAdminRepository repo,
  String? session, {
  DriverAdminMode mode = DriverAdminMode.preview,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        driverAdminRepositoryProvider.overrideWithValue(repo),
        driverAdminSessionProvider.overrideWithValue(session),
        driverAdminModeProvider.overrideWithValue(mode),
      ],
      child: const MaterialApp(home: DriverAdminWorkspaceScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('preview mode labels fake data and preview actions', (
    tester,
  ) async {
    await pumpWorkspace(
      tester,
      FakeDriverAdminRepository(actors: [admin, driver]),
      admin.id,
    );
    expect(find.textContaining('Preview Mode'), findsOneWidget);
    expect(find.text('Approve Preview'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
  });

  testWidgets('a fake repository cannot claim persisted mode or success', (
    tester,
  ) async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    await pumpWorkspace(
      tester,
      repo,
      admin.id,
      mode: DriverAdminMode.persisted,
    );
    expect(find.textContaining('Preview Mode'), findsOneWidget);
    await tester.tap(find.text('Approve Preview'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not saved to the server'), findsOneWidget);
    expect(find.text('Decision saved successfully.'), findsNothing);
  });

  testWidgets('M01 missing vehicle data never displays an invented rating', (
    tester,
  ) async {
    await pumpWorkspace(
      tester,
      FakeDriverAdminRepository(actors: [driver]),
      driver.id,
    );
    expect(find.byKey(const Key('p9-m-driver-name')), findsOneWidget);
    expect(find.text('Driver One'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Unavailable'), findsWidgets);
    expect(find.text('4.9'), findsNothing);
    expect(find.text('Toyota Camry'), findsNothing);
  });

  testWidgets('M02 default Admin view includes pending, versioned approval', (
    tester,
  ) async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    await pumpWorkspace(tester, repo, admin.id);
    expect(find.text('Admin dashboard'), findsOneWidget);
    expect(find.text('Driver application review'), findsOneWidget);
    expect(find.textContaining('Version 1'), findsOneWidget);
    await tester.tap(find.text('Approve Preview'));
    await tester.pumpAndSettle();
    expect(find.text('No applications in this preview.'), findsOneWidget);
    expect(find.byKey(const Key('p9-m-action-message')), findsOneWidget);
    expect(find.text('Approve Preview'), findsNothing);
  });

  testWidgets('M02 reject requires a reason and supports backend filter', (
    tester,
  ) async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    await pumpWorkspace(tester, repo, admin.id);
    await tester.tap(find.text('Reject Preview'));
    await tester.pumpAndSettle();
    expect(find.text('Reject driver application'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('p9-m-rejection-reason')),
      'Missing driver documentation',
    );
    await tester.tap(find.text('Confirm rejection'));
    await tester.pumpAndSettle();
    expect(find.text('No applications in this preview.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('p9-m-application-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rejected').last);
    await tester.pumpAndSettle();
    expect(
      find.text('Rejection reason: Missing driver documentation'),
      findsOneWidget,
    );
    expect(find.textContaining('Version 2'), findsOneWidget);
  });

  testWidgets('M02 empty rejection reason cannot change local decision', (
    tester,
  ) async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    await pumpWorkspace(tester, repo, admin.id);
    await tester.tap(find.text('Reject Preview'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm rejection'));
    await tester.pump();
    expect(find.text('Reject driver application'), findsOneWidget);
    expect(find.byKey(const Key('p9-m-rejection-reason')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Version 1'), findsOneWidget);
  });

  testWidgets('M02 stale decision is reported with a refresh hint', (
    tester,
  ) async {
    final repo = FakeDriverAdminRepository(actors: [admin, driver]);
    repo.nextDecisionFailure = DriverAdminFailure.stale;
    await pumpWorkspace(tester, repo, admin.id);
    await tester.tap(find.text('Approve Preview'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('p9-m-action-error')), findsOneWidget);
    expect(find.textContaining('Refresh before reviewing'), findsOneWidget);
    expect(find.textContaining('Version 1'), findsOneWidget);
  });

  testWidgets('M03 Trip detail exposes backend-only fields, no fake Cash', (
    tester,
  ) async {
    final repo = FakeDriverAdminRepository(
      actors: [driver],
      trips: [trip('trip-1')],
    );
    await pumpWorkspace(tester, repo, driver.id);
    await tester.scrollUntilVisible(
      find.byKey(const Key('p9-m-trip-trip-1')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('p9-m-trip-trip-1')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Cash information unavailable in Trip response.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('p9-m-trip-detail')), findsOneWidget);
    expect(find.text('Version: 4'), findsOneWidget);
    expect(
      find.text('Cash information unavailable in Trip response.'),
      findsOneWidget,
    );
    expect(find.textContaining('JOD'), findsNothing);
    expect(find.text('Pay now'), findsNothing);
  });

  testWidgets('M03 canonical Cash is a separate authorized Admin read', (
    tester,
  ) async {
    final repo = FakeDriverAdminRepository(
      actors: [admin],
      cashPayments: [
        DriverAdminCashView(
          paymentId: 'secret-payment-id',
          bookingRequestId: 'secret-booking-id',
          tripId: null,
          finalAmountFils: 4200,
          currency: 'JOD',
          status: CashPaymentStatus.cashSelected,
          version: 1,
        ),
      ],
    );
    await pumpWorkspace(tester, repo, admin.id);
    await tester.scrollUntilVisible(
      find.text('JOD 4.20'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Selected (unpaid)'), findsOneWidget);
    expect(find.text('JOD 4.20'), findsOneWidget);
    expect(find.textContaining('secret-payment-id'), findsNothing);
    expect(find.textContaining('secret-booking-id'), findsNothing);
    expect(find.text('Paid'), findsNothing);
  });

  testWidgets('M03 no verified Cash never fabricates an amount', (
    tester,
  ) async {
    await pumpWorkspace(
      tester,
      FakeDriverAdminRepository(actors: [admin]),
      admin.id,
    );
    await tester.scrollUntilVisible(
      find.text('Cash information unavailable.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cash information unavailable.'), findsOneWidget);
    expect(find.text('JOD 0.00'), findsNothing);
  });

  testWidgets('unauthorized does not leak driver/Admin information', (
    tester,
  ) async {
    await pumpWorkspace(
      tester,
      FakeDriverAdminRepository(actors: [admin, driver]),
      'stranger',
    );
    expect(
      find.text('You are not authorized to access this workspace.'),
      findsOneWidget,
    );
    expect(find.text('Driver One'), findsNothing);
    expect(find.text('Admin dashboard'), findsNothing);
  });

  testWidgets('empty retry recovery resolves after a rejected read', (
    tester,
  ) async {
    final repo = FakeDriverAdminRepository(actors: [driver]);
    repo.actorFailures[driver.id] = DriverAdminFailure.unavailable;
    await pumpWorkspace(tester, repo, driver.id);
    expect(find.text('Workspace unavailable.'), findsOneWidget);
    repo.actorFailures.remove(driver.id);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('No Trips in this preview.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No Trips in this preview.'), findsOneWidget);
  });

  testWidgets('signed-out default fails closed', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: DriverAdminWorkspaceScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign in to access this workspace.'), findsOneWidget);
    expect(find.text('Admin dashboard'), findsNothing);
  });
}
