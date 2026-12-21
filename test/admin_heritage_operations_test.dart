import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/admin_operations/admin_operations_contract.dart';
import 'package:ridex/features/admin_operations/admin_operations_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/admin_operations_fixture.dart';

Future<void> _route(WidgetTester tester, String path, AdminOperationsFixture fixture,
    Future<void> Function() verify, {
    AdminFixtureSession? session, Locale locale = const Locale('en'),
    Brightness mode = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(800, 1500);
  tester.view.devicePixelRatio = 1;
  final container = ProviderContainer(overrides: fixture.overrides(session: session));
  final router = container.read(appRouterProvider);
  try {
    router.go(path);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router, locale: locale,
        theme: mode == Brightness.light ? AppTheme.light(locale: locale) : AppTheme.dark(locale: locale),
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
      expect(redirectForLocation(path, const SessionState.unauthenticated()), '/sign-in');
      expect(redirectForLocation(path, SessionState.fromUser(MockData.demoRider)), '/rider/home');
      expect(redirectForLocation(path, SessionState.fromUser(MockData.demoDriver)), '/driver/home');
    });
  }

  testWidgets('Dashboard distinguishes aggregate count, verified zero and absent metric', (tester) async {
    await _route(tester, '/admin', AdminOperationsFixture(), () async {
      Text metric(AdminCount count) => tester.widget(find.byKey(ValueKey('admin-count-${count.name}')));
      expect(metric(AdminCount.completed).data, '0');
      expect(metric(AdminCount.support).data, '—');
      expect(metric(AdminCount.drivers).data, '86');
      await tester.tap(find.byKey(const ValueKey('admin-count-active')));
      await tester.pumpAndSettle();
      expect(find.text('Live operations'), findsOneWidget);
    });
  });

  testWidgets('Operations renders honest map fallback and opens the exact selected trip', (tester) async {
    await _route(tester, '/admin/operations', AdminOperationsFixture(), () async {
      expect(find.textContaining('Google Maps is unavailable'), findsOneWidget);
      final second = find.byKey(const ValueKey('admin-row-$adminTripTwo'));
      await tester.ensureVisible(second);
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('admin-detail-$adminTripTwo')), findsOneWidget);
      expect(find.byKey(const ValueKey('admin-detail-$adminTripOne')), findsNothing);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Drivers'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Drivers'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('admin-row-$adminTripTwo')), findsNothing);
      expect(find.textContaining('Stale GPS'), findsOneWidget);
      expect(find.textContaining('No GPS record'), findsOneWidget);
    });
  });

  testWidgets('polls once per interval, retains a normal failed refresh, then hides on denial', (tester) async {
    final fixture = AdminOperationsFixture();
    await _route(tester, '/admin', fixture, () async {
      expect(fixture.calls, 1);
      fixture.failed = true;
      await tester.pump(const Duration(seconds: 15));
      await tester.pump();
      expect(fixture.calls, 2);
      expect(find.textContaining('Showing the previous snapshot'), findsOneWidget);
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

  testWidgets('pending response from revoked Admin session never renders', (tester) async {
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
      testWidgets('Admin operations ${locale.languageCode} ${mode.name}', (tester) async {
        await _route(tester, '/admin/operations', AdminOperationsFixture(), () async {
          final node = tester.element(find.byType(AdminOperationsScreen));
          expect(Directionality.of(node), locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr);
          expect(Theme.of(node).brightness, mode);
        }, locale: locale, mode: mode);
      });
    }
  }
}
