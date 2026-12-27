import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/providers/admin_trip_finance_provider.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/admin_trip_finance/admin_trip_finance_contract.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/admin_operations_fixture.dart';
import 'helpers/admin_trip_finance_fixture.dart';

Future<void> _route(
  WidgetTester tester,
  String path,
  AdminTripFinanceFixture fixture,
  Future<void> Function(AdminFixtureSession session) verify, {
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(800, 1500);
  tester.view.devicePixelRatio = 1;
  final session = AdminFixtureSession();
  final container = ProviderContainer(
    overrides: [
      sessionControllerProvider.overrideWith(() => session),
      adminTripFinanceGatewayProvider.overrideWithValue(fixture),
    ],
  );
  final router = container.read(appRouterProvider);
  try {
    router.go(path);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: locale,
          theme: brightness == Brightness.light
              ? AppTheme.light(locale: locale)
              : AppTheme.dark(locale: locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    await verify(session);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }
}

void main() {
  for (final path in ['/admin/trips', '/admin/finances', '/admin/payments']) {
    test('Admin guard protects $path', () {
      expect(
        redirectForLocation(path, const SessionState.unauthenticated()),
        '/sign-in',
      );
      expect(
        redirectForLocation(path, SessionState.fromUser(MockData.demoRider)),
        '/rider/home',
      );
      expect(
        redirectForLocation(path, SessionState.fromUser(MockData.demoDriver)),
        '/driver/home',
      );
    });
  }

  testWidgets('Trips filters, searches, pages and reads exact details', (
    tester,
  ) async {
    final f = AdminTripFinanceFixture();
    await _route(tester, '/admin/trips', f, (_) async {
      expect(find.text('Rainbow Street'), findsOneWidget);
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(f.tripReads.last.$3, a3TripId);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Active'));
      await tester.pumpAndSettle();
      expect(f.tripReads.last.$1, AdminTripFilter.active);
      await tester.enterText(find.byType(TextField), 'Rider One');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(f.tripReads.last.$2, 'Rider One');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Completed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rainbow Street'));
      await tester.pumpAndSettle();
      expect(f.detailReads, [a3TripId]);
      expect(find.text('Trip details'), findsOneWidget);
    });
  });

  testWidgets('Finance switches periods and opens the exact trip', (
    tester,
  ) async {
    final f = AdminTripFinanceFixture();
    await _route(tester, '/admin/finances', f, (_) async {
      expect(find.text('JOD 6.500'), findsOneWidget);
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();
      expect(f.financeReads.last, AdminFinancePeriod.week);
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(f.financeReads.last, AdminFinancePeriod.month);
      await tester.tap(find.textContaining('Driver One'));
      await tester.pumpAndSettle();
      expect(f.detailReads, [a3TripId]);
    });
  });

  testWidgets('Missing summary remains unavailable', (tester) async {
    final f = AdminTripFinanceFixture()..unavailable = true;
    await _route(tester, '/admin/finances', f, (_) async {
      expect(find.textContaining('Cash summary unavailable'), findsOneWidget);
      expect(find.text('JOD 0.000'), findsNothing);
    });
  });

  testWidgets('Late trip response after revocation cannot render', (
    tester,
  ) async {
    final f = AdminTripFinanceFixture()
      ..pendingTrips = Completer<AdminTripPage>();
    await _route(tester, '/admin/trips', f, (session) async {
      f.isCurrent = false;
      session.revoke();
      f.pendingTrips!.complete(
        AdminTripPage(
          [a3Trip()],
          const {'total': 1, 'active': 0, 'completed': 1, 'cancelled': 0},
          null,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rainbow Street'), findsNothing);
    }, settle: false);
  });

  for (final path in ['/admin/trips', '/admin/finances']) {
    for (final locale in [const Locale('en'), const Locale('ar')]) {
      for (final brightness in Brightness.values) {
        testWidgets('$path ${locale.languageCode} ${brightness.name}', (
          tester,
        ) async {
          await _route(
            tester,
            path,
            AdminTripFinanceFixture(),
            (_) async {
              expect(find.byType(Scaffold), findsWidgets);
              expect(find.textContaining('Driver One'), findsOneWidget);
              expect(tester.takeException(), isNull);
            },
            locale: locale,
            brightness: brightness,
          );
        });
      }
    }
  }
}
