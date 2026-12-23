import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/providers/admin_console_provider.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/admin_report_export.dart';
import 'package:ridex/features/admin_console/admin_console_contract.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/admin_console_fixture.dart';
import 'helpers/in_memory_appearance_preferences.dart';
import 'helpers/admin_operations_fixture.dart';

Future<void> routeConsole(
  WidgetTester tester,
  String path,
  AdminConsoleFixture gateway,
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
      adminConsoleGatewayProvider.overrideWithValue(gateway),
      appearancePreferencesProvider
          .overrideWithValue(InMemoryAppearancePreferences()),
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
  for (final path in [
    '/admin/support',
    '/admin/support/$a4RequestId',
    '/admin/reports',
    '/admin/account',
    '/admin/settings',
    '/admin/audit',
  ]) {
    test('Admin-only guard for $path', () {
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

  testWidgets(
    'Support filters, pages, assigns and resolves the selected version',
    (tester) async {
      final f = AdminConsoleFixture();
      await routeConsole(tester, '/admin/support', f, (_) async {
        expect(find.text('Trip pickup question'), findsOneWidget);
        await tester.tap(find.text('Load more'));
        await tester.pumpAndSettle();
        expect(f.reads.last.$3, a4RequestId);
        await tester.tap(find.widgetWithText(ChoiceChip, 'Open'));
        await tester.pumpAndSettle();
        expect(f.reads.last.$1, AdminSupportFilter.open);
        await tester.tap(find.text('Trip pickup question'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Assign to me'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Assign'));
        await tester.pumpAndSettle();
        expect(f.writes.single.$2, 1);
        await tester.tap(find.text('Resolve request'));
        await tester.pumpAndSettle();
        final resolveBtn = tester.widget<TextButton>(
          find.widgetWithText(TextButton, 'Resolve'),
        );
        expect(resolveBtn.onPressed, isNull);
        await tester.enterText(find.byType(TextField), 'Pickup confirmed');
        await tester.pump();
        await tester.tap(find.text('Resolve'));
        await tester.pumpAndSettle();
        expect(f.writes.last, (a4RequestId, 2, 'Pickup confirmed'));
        expect(find.textContaining('Pickup confirmed'), findsWidgets);
      });
    },
  );

  testWidgets('Conflicting support action is not retried', (tester) async {
    final f = AdminConsoleFixture()..conflict = true;
    await routeConsole(tester, '/admin/support/$a4RequestId', f, (_) async {
      await tester.tap(find.text('Assign to me'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Assign'));
      await tester.pumpAndSettle();
      expect(f.writes.length, 1);
      expect(find.textContaining('This record changed'), findsOneWidget);
    });
  });

  testWidgets('Reports switch periods and export only aggregates', (
    tester,
  ) async {
    final f = AdminConsoleFixture();
    await routeConsole(tester, '/admin/reports', f, (_) async {
      expect(find.text('New riders'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Year'));
      await tester.pumpAndSettle();
      expect(f.periods.last, AdminReportPeriod.year);
    });
    final report = (await f.report(AdminReportPeriod.week))!;
    final csv = const AdminReportExport().csv(report);
    expect(csv, contains('created_trips'));
    expect(csv, isNot(contains(a4RequestId)));
  });

  testWidgets('Missing report and audit remain unavailable', (tester) async {
    final f = AdminConsoleFixture()
      ..missingReport = true
      ..missingAudit = true;
    await routeConsole(tester, '/admin/reports', f, (_) async {
      expect(find.textContaining('Report data is unavailable'), findsOneWidget);
      expect(find.text('Copy CSV'), findsNothing);
    });
    await routeConsole(tester, '/admin/audit', f, (_) async {
      expect(find.text('Audit service is unavailable.'), findsOneWidget);
    });
  });

  testWidgets('Late support data is hidden when authority is lost', (
    tester,
  ) async {
    final f = AdminConsoleFixture()
      ..pendingPage = Completer<AdminSupportPage>();
    await routeConsole(tester, '/admin/support', f, (_) async {
      f.isCurrent = false;
      f.pendingPage!.complete(AdminSupportPage([a4Item()], null));
      await tester.pump();
      expect(find.text('Trip pickup question'), findsNothing);
    }, settle: false);
  });

  for (final path in [
    '/admin/support',
    '/admin/reports',
    '/admin/account',
    '/admin/settings',
  ]) {
    for (final locale in [const Locale('en'), const Locale('ar')]) {
      for (final brightness in Brightness.values) {
        testWidgets('$path ${locale.languageCode} ${brightness.name}', (
          tester,
        ) async {
          await routeConsole(
            tester,
            path,
            AdminConsoleFixture(),
            (_) async {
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
