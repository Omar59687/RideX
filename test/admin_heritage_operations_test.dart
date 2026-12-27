import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/admin_operations/admin_operations_contract.dart';
import 'package:ridex/features/admin_operations/admin_operations_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/admin_operations_fixture.dart';

Future<void> _route(
  WidgetTester tester,
  String path,
  AdminOperationsFixture fixture,
  Future<void> Function() verify, {
  AdminFixtureSession? session,
  Locale locale = const Locale('en'),
  Brightness mode = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(800, 1500);
  tester.view.devicePixelRatio = 1;
  final container =
      ProviderContainer(overrides: fixture.overrides(session: session));
  final router = container.read(appRouterProvider);
  try {
    router.go(path);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        locale: locale,
        theme: mode == Brightness.light
            ? AppTheme.light(locale: locale)
            : AppTheme.dark(locale: locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await verify();
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    await tester.pump();
  }
}

void main() {
  for (final path in ['/admin', '/admin/operations', '/admin/payments']) {
    test('Admin guard protects $path', () {
      expect(redirectForLocation(path, const SessionState.unauthenticated()),
          '/sign-in');
      expect(
          redirectForLocation(path, SessionState.fromUser(MockData.demoRider)),
          '/rider/home');
      expect(
          redirectForLocation(path, SessionState.fromUser(MockData.demoDriver)),
          '/driver/home');
    });
  }

  testWidgets(
      'Dashboard distinguishes aggregate count, verified zero and absent metric',
      (tester) async {
    await _route(tester, '/admin', AdminOperationsFixture(), () async {
      Text metric(AdminCount count) =>
          tester.widget(find.byKey(ValueKey('admin-count-${count.name}')));
      expect(metric(AdminCount.completed).data, '0');
      expect(metric(AdminCount.support).data, '—');
      expect(metric(AdminCount.drivers).data, '86');
      await tester.tap(find.byKey(const ValueKey('admin-count-active')));
      await tester.pumpAndSettle();
      expect(find.text('Live operations'), findsOneWidget);
    });
  });

  testWidgets(
      'Operations renders honest map fallback and opens the exact selected trip',
      (tester) async {
    await _route(tester, '/admin/operations', AdminOperationsFixture(),
        () async {
      expect(find.textContaining('Google Maps is unavailable'), findsOneWidget);
      final second = find.byKey(const ValueKey('admin-row-$adminTripTwo'));
      await tester.ensureVisible(second);
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('admin-detail-$adminTripTwo')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('admin-detail-$adminTripOne')),
          findsNothing);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Drivers'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Drivers'));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const ValueKey('admin-row-$adminTripTwo')), findsNothing);
      expect(find.textContaining('Stale GPS'), findsOneWidget);
      expect(find.textContaining('No GPS record'), findsOneWidget);
    });
  });

  testWidgets(
      'polls once per interval, retains a normal failed refresh, then hides on denial',
      (tester) async {
    final fixture = AdminOperationsFixture();
    await _route(tester, '/admin', fixture, () async {
      expect(fixture.calls, 1);
      fixture.failed = true;
      await tester.pump(const Duration(seconds: 15));
      await tester.pump();
      expect(fixture.calls, 2);
      expect(
          find.textContaining('Showing the previous snapshot'), findsOneWidget);
      expect(find.byKey(const ValueKey('admin-count-drivers')), findsOneWidget);
      fixture.denied = true;
      await tester.pump(const Duration(seconds: 15));
      await tester.pump();
      expect(fixture.calls, 3);
      expect(find.byKey(const ValueKey('admin-count-drivers')), findsNothing);
      expect(find.text('Admin access could not be verified.'), findsOneWidget);
    });
    await tester.pump(const Duration(seconds: 30));
    expect(fixture.calls, 3);
  });

  testWidgets('pending response from revoked Admin session never renders',
      (tester) async {
    final session = AdminFixtureSession();
    final future = Completer<AdminOperationsSnapshot>();
    final fixture = AdminOperationsFixture()..pending = future.future;
    await _route(tester, '/admin', fixture, () async {
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      session.revoke();
      await tester.pump();
      future.complete(fixture.snapshot(false));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('admin-count-drivers')), findsNothing);
    }, session: session);
  });

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    for (final mode in Brightness.values) {
      testWidgets('Admin operations ${locale.languageCode} ${mode.name}',
          (tester) async {
        await _route(tester, '/admin/operations', AdminOperationsFixture(),
            () async {
          final node = tester.element(find.byType(AdminOperationsScreen));
          expect(
              Directionality.of(node),
              locale.languageCode == 'ar'
                  ? TextDirection.rtl
                  : TextDirection.ltr);
          expect(Theme.of(node).brightness, mode);
        }, locale: locale, mode: mode);
      });
    }
  }

  testWidgets('Admin home always renders all 7 Jordan days for partial week',
      (tester) async {
    final fixture = _HumanLabelsFixture();
    await _route(tester, '/admin', fixture, () async {
      for (final day in ['Sat', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri']) {
        expect(find.text(day), findsOneWidget);
      }
    });
  });

  testWidgets('Operations renders human labels, vehicle info and map legend',
      (tester) async {
    final fixture = _HumanLabelsFixture();
    await _route(tester, '/admin/operations', fixture, () async {
      expect(find.text('Car = Driver'), findsOneWidget);
      expect(find.text('Coral pin = Pickup'), findsOneWidget);
      expect(find.text('Teal pin = Destination'), findsOneWidget);
      expect(find.text('Abdali Blvd → Sweifieh'), findsOneWidget);
      expect(find.textContaining('Lina Haddad · Omar Khalil'), findsOneWidget);
      expect(find.textContaining('Omar Khalil'), findsWidgets);
      expect(find.text('Black Toyota Camry · JO 20-1'), findsOneWidget);
      expect(find.text(adminTripOne), findsNothing);
    });
  });

  testWidgets('Operations initials handle Arabic and emoji names safely',
      (tester) async {
    final fixture = _UnicodeLabelFixture();
    await _route(tester, '/admin/operations', fixture, () async {
      expect(find.text('عخ'), findsOneWidget);
      expect(find.text('🚗خ'), findsOneWidget);
    }, locale: const Locale('ar'));
  });
}

class _UnicodeLabelFixture extends AdminOperationsFixture {
  @override
  AdminOperationsSnapshot snapshot(bool operations) {
    final now = DateTime.utc(2026, 12, 18, 12);
    final pickup = LocationPoint(latitude: 31.95, longitude: 35.93);
    return AdminOperationsSnapshot(
      observedAt: now,
      weekStart: DateTime.utc(2026, 12, 12),
      week: const [1],
      counts: const {
        AdminCount.riders: 1,
        AdminCount.drivers: 2,
      },
      drivers: operations
          ? [
              AdminDriverPosition(
                'd3000000-0000-4000-8000-000000000021',
                DriverAvailabilityState.available,
                AdminGps.fresh,
                pickup,
                positionUntil: now.add(const Duration(seconds: 60)),
                displayName: 'عمر خليل',
              ),
              AdminDriverPosition(
                'd3000000-0000-4000-8000-000000000022',
                DriverAvailabilityState.available,
                AdminGps.fresh,
                pickup,
                positionUntil: now.add(const Duration(seconds: 60)),
                displayName: '🚗 خليل',
              ),
            ]
          : const [],
      trips: const [],
    );
  }
}

class _HumanLabelsFixture extends AdminOperationsFixture {
  @override
  AdminOperationsSnapshot snapshot(bool operations) {
    final now = DateTime.utc(2026, 12, 18, 12);
    final pickup = LocationPoint(latitude: 31.95, longitude: 35.93);
    final destination = LocationPoint(latitude: 31.96, longitude: 35.94);
    return AdminOperationsSnapshot(
      observedAt: now,
      weekStart: DateTime.utc(2026, 12, 12),
      week: const [12, 18, 9],
      counts: const {
        AdminCount.riders: 1248,
        AdminCount.drivers: 86,
        AdminCount.approved: 72,
        AdminCount.available: 24,
        AdminCount.reserved: 2,
        AdminCount.assigned: 2,
        AdminCount.offline: 44,
        AdminCount.online: 20,
        AdminCount.active: 1,
        AdminCount.completed: 39,
        AdminCount.pending: 4,
      },
      drivers: operations
          ? [
              AdminDriverPosition(
                'd3000000-0000-4000-8000-000000000011',
                DriverAvailabilityState.available,
                AdminGps.fresh,
                pickup,
                positionUntil: now.add(const Duration(seconds: 60)),
                displayName: 'Omar Khalil',
                vehicleMake: 'Toyota',
                vehicleModel: 'Camry',
                vehicleColor: 'Black',
                vehiclePlate: 'JO 20-1',
              ),
            ]
          : const [],
      trips: operations
          ? [
              AdminActiveTrip(
                adminTripOne,
                DriverTripLifecycleStatus.inProgress,
                pickup,
                destination,
                riderName: 'Lina Haddad',
                driverName: 'Omar Khalil',
                pickupLabel: 'Abdali Blvd',
                destinationLabel: 'Sweifieh',
                fareFils: 3500,
                currency: 'JOD',
              ),
            ]
          : const [],
    );
  }
}
