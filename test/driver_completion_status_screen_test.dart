import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_finance/driver_finance_providers.dart';
import 'package:ridex/features/driver_finance/driver_heritage_cash_screen.dart';
import 'package:ridex/features/driver_flow/domain/driver_completion_handoff.dart';
import 'package:ridex/features/driver_flow/application/driver_completion_handoff_controller.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_completion_handoff_provider.dart';
import 'package:ridex/features/driver_flow/presentation/screens/driver_completion_status_screen.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/fake_driver_completion_handoff_reader.dart';
import 'helpers/fake_canonical_driver_port.dart' as f;

final class _ApprovedDriverSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(
        const AppUser(
          id: f.driverId,
          name: 'Synthetic Driver',
          email: 'driver@example.invalid',
          role: RideRole.driver,
          driverApprovalStatus: DriverApprovalStatus.approved,
        ),
      );
}

void main() {
  testWidgets('missing read owner never shows hard-coded success or fare', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_ApprovedDriverSession.new)
        ],
        child: const MaterialApp(
          home: DriverCompletionStatusScreen(tripId: f.tripId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Trip completion details are unavailable or unverified.'),
      findsOneWidget,
    );
    expect(find.text('Ride finished successfully'), findsNothing);
    expect(find.textContaining('JOD'), findsNothing);
    expect(find.textContaining('1.99'), findsNothing);
    expect(find.textContaining('Verified receipt:'), findsNothing);
  });

  testWidgets('Trip completion does not promote unknown Payment or Receipt', (
    tester,
  ) async {
    final reader = FakeDriverCompletionHandoffReader()
      ..paymentState = DriverHandoffReadState.unknown
      ..receiptState = DriverHandoffReadState.unknown;
    final connected = ValueNotifier(true);
    final invalidations = ValueNotifier(0);
    final controller = DriverCompletionHandoffController(
      tripId: f.tripId,
      reader: reader,
      connected: connected,
      authorityInvalidations: invalidations,
    );
    // The auto-dispose provider owns the injected controller.
    addTearDown(connected.dispose);
    addTearDown(invalidations.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_ApprovedDriverSession.new),
          driverCompletionStatusProvider(f.tripId)
              .overrideWith((ref) => controller),
        ],
        child: const MaterialApp(
          home: DriverCompletionStatusScreen(tripId: f.tripId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Trip completion verified.'), findsOneWidget);
    expect(find.text('Payment status is unavailable or unverified.'),
        findsOneWidget);
    expect(find.text('Receipt status is unavailable or unverified.'),
        findsOneWidget);
    expect(find.textContaining('Verified receipt:'), findsNothing);
    expect(find.textContaining('JOD'), findsNothing);
  });

  testWidgets('only an independent verified receipt number is shown', (
    tester,
  ) async {
    final reader = FakeDriverCompletionHandoffReader()
      ..receiptState = DriverHandoffReadState.verified;
    final connected = ValueNotifier(true);
    final invalidations = ValueNotifier(0);
    final controller = DriverCompletionHandoffController(
      tripId: f.tripId,
      reader: reader,
      connected: connected,
      authorityInvalidations: invalidations,
    );
    // The auto-dispose provider owns the injected controller.
    addTearDown(connected.dispose);
    addTearDown(invalidations.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_ApprovedDriverSession.new),
          driverCompletionStatusProvider(f.tripId)
              .overrideWith((ref) => controller),
        ],
        child: const MaterialApp(
          home: DriverCompletionStatusScreen(tripId: f.tripId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Verified receipt: R-005'), findsOneWidget);
    expect(find.text('Cash payment pending collection.'), findsOneWidget);
    expect(find.text('Ride finished successfully'), findsNothing);
  });

  testWidgets('Arabic locale renders localized completion and payment copy', (
    tester,
  ) async {
    final reader = FakeDriverCompletionHandoffReader()
      ..receiptState = DriverHandoffReadState.verified;
    final connected = ValueNotifier(true);
    final invalidations = ValueNotifier(0);
    final controller = DriverCompletionHandoffController(
      tripId: f.tripId,
      reader: reader,
      connected: connected,
      authorityInvalidations: invalidations,
    );
    addTearDown(connected.dispose);
    addTearDown(invalidations.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_ApprovedDriverSession.new),
          driverCompletionStatusProvider(f.tripId)
              .overrideWith((ref) => controller),
        ],
        child: const MaterialApp(
          locale: Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DriverCompletionStatusScreen(tripId: f.tripId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('تم تأكيد إتمام الرحلة.'), findsOneWidget);
    expect(find.text('الدفع النقدي بانتظار التحصيل.'), findsOneWidget);
    expect(find.text('الإيصال المؤكد: R-005'), findsOneWidget);
    expect(find.textContaining('cashSelected'), findsNothing);
  });

  testWidgets('route Trip locator must match the injected authority owner', (
    tester,
  ) async {
    final reader = FakeDriverCompletionHandoffReader();
    final connected = ValueNotifier(true);
    final invalidations = ValueNotifier(0);
    final controller = DriverCompletionHandoffController(
      tripId: f.tripId,
      reader: reader,
      connected: connected,
      authorityInvalidations: invalidations,
    );
    // The auto-dispose provider owns the injected controller.
    addTearDown(connected.dispose);
    addTearDown(invalidations.dispose);
    const foreignTrip = 'a9000000-0000-4000-8000-000000000099';

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_ApprovedDriverSession.new),
          driverCompletionStatusProvider(foreignTrip)
              .overrideWith((ref) => controller),
        ],
        child: const MaterialApp(
          home: DriverCompletionStatusScreen(tripId: foreignTrip),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Trip completion details are unavailable or unverified.'),
      findsOneWidget,
    );
    expect(find.text('Trip completion verified.'), findsNothing);
    expect(reader.calls, isEmpty);
  });

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    testWidgets(
        'DriverHeritageCashScreen completed copy directs driver home (${locale.languageCode})',
        (tester) async {
      final now = DateTime.utc(2026, 12, 27, 18);
      final completedTrip = DriverTripHistoryTrip(
        tripId: f.tripId,
        driverId: f.driverId,
        version: 4,
        status: DriverTripLifecycleStatus.completed,
        createdAt: now.subtract(const Duration(minutes: 15)),
        updatedAt: now,
        pickup: const DriverHistoryLocation(
          latitude: 31.95,
          longitude: 35.92,
          label: 'Rainbow Street',
        ),
        destination: const DriverHistoryLocation(
          latitude: 31.9632,
          longitude: 35.9082,
          label: 'Abdali Mall',
        ),
        cashFareFils: 5200,
      );
      final receipt = DriverCashReceipt(
        tripId: f.tripId,
        number: 'R-005',
        amountFils: 5200,
        issuedAt: now,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionControllerProvider.overrideWith(_ApprovedDriverSession.new),
            driverFinanceTripProvider(f.tripId)
                .overrideWith((_) async => completedTrip),
            driverCashReceiptProvider(f.tripId)
                .overrideWith((_) async => receipt),
          ],
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: DriverHeritageCashScreen(tripId: f.tripId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final expected = locale.languageCode == 'ar'
          ? 'تم تحصيل النقد · عد للرئيسية للاتصال مجدداً'
          : 'Cash collected · Return home to go online';
      expect(find.text(expected), findsOneWidget);
      expect(find.text("Cash collected · You're back online"), findsNothing);
      expect(find.text('تم تحصيل النقد · أنت متصل الآن'), findsNothing);
    });
  }

  testWidgets(
      'DriverHeritageCashScreen reveals rider dial button strictly inside expandable details',
      (tester) async {
    final now = DateTime.utc(2026, 12, 27, 18);
    final activeTrip = DriverTripHistoryTrip(
      tripId: f.tripId,
      driverId: f.driverId,
      version: 3,
      status: DriverTripLifecycleStatus.inProgress,
      createdAt: now.subtract(const Duration(minutes: 15)),
      updatedAt: now,
      pickup: const DriverHistoryLocation(
        latitude: 31.95,
        longitude: 35.92,
        label: 'Rainbow Street',
      ),
      destination: const DriverHistoryLocation(
        latitude: 31.9632,
        longitude: 35.9082,
        label: 'Abdali Mall',
      ),
      cashFareFils: 5200,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_ApprovedDriverSession.new),
          driverFinanceTripProvider(f.tripId)
              .overrideWith((_) async => activeTrip),
          driverActiveTripRiderContactProvider(f.tripId).overrideWith(
            (_) async => const DriverActiveRiderContact(
              displayName: 'Lina Haddad',
              phone: '+962 79 555 0199',
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DriverHeritageCashScreen(tripId: f.tripId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Collapsed by default: call button and phone number must NOT be rendered.
    expect(find.byKey(const ValueKey('driver-cash-details-toggle')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('driver-cash-details-content')),
        findsNothing);
    expect(find.byKey(const ValueKey('driver-cash-call-rider')), findsNothing);
    expect(find.text('+962 79 555 0199'), findsNothing);

    // Swipe up / tap toggle expands details panel and reveals dial button.
    final toggle = find.byKey(const ValueKey('driver-cash-details-toggle'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('driver-cash-details-content')),
        findsOneWidget);
    expect(find.text('Lina Haddad'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('driver-cash-call-rider')), findsOneWidget);
    expect(find.text('+962 79 555 0199'), findsOneWidget);
    expect(find.byKey(const ValueKey('driver-cash-copy-rider-phone')),
        findsOneWidget);

    // Tap again collapses and hides the dial button.
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('driver-cash-call-rider')), findsNothing);
  });
}
