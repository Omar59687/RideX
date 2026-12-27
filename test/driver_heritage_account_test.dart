import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/driver_account.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_home_runtime.dart';
import 'package:ridex/features/driver_finance/driver_earnings_screen.dart';
import 'package:ridex/features/driver_account/driver_settings_screen.dart';
import 'package:ridex/features/profile/presentation/screens/driver_profile_screen.dart';
import 'package:ridex/features/p9_backend/p9_engagement_routes.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/driver_account_fixture.dart';
import 'helpers/driver_finance_fixture.dart';
import 'helpers/driver_journey_fixture.dart';
import 'helpers/fake_canonical_driver_port.dart' as ids;

Future<void> _run(
  WidgetTester tester, String path, DriverAccountFixture fixture,
  Future<void> Function(ProviderContainer) verify, {
  JourneySession? session, bool support = true,
  Locale locale = const Locale('en'), Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(800, 1100);
  tester.view.devicePixelRatio = 1;
  final container = ProviderContainer(overrides: [
    ...fixture.overrides(session: session, support: support),
    driverHeritageHomeEnabledProvider.overrideWithValue(true),
  ]);
  final router = container.read(appRouterProvider);
  try {
    router.go(path);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router, locale: locale,
        theme: brightness == Brightness.dark ? AppTheme.dark(locale: locale) : AppTheme.light(locale: locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await tester.pumpAndSettle();
    await verify(container);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    await tester.pump();
  }
}

Future<void> _name(WidgetTester tester, String name, {bool settle = true}) async {
  await tester.tap(find.byTooltip('Edit personal information'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('driver-display-name')), name);
  await tester.tap(find.text('Save'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }
}

void main() {
  for (final route in ['/driver/profile', '/driver/settings', '/driver/support']) {
    test('Rider cannot enter $route', () {
      expect(redirectForLocation(route, SessionState.fromUser(MockData.demoRider)), '/rider/home');
      expect(redirectForLocation(route, const SessionState.unauthenticated()), '/sign-in');
    });
  }

  testWidgets('Driver Home opens production earnings and account settings', (tester) async {
    await _run(tester, '/driver/home', DriverAccountFixture(), (_) async {
      await tester.tap(find.text('Earnings'));
      await tester.pumpAndSettle();
      expect(find.byType(DriverEarningsScreen), findsOneWidget);
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      expect(find.byType(DriverProfileScreen), findsOneWidget);
      await tester.ensureVisible(find.text('Settings'));
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(DriverSettingsScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(DriverProfileScreen), findsOneWidget);
    });
  });

  testWidgets('owned canonical profile and vehicle, verified safe name edit', (tester) async {
    final fixture = DriverAccountFixture();
    await _run(tester, '/driver/profile', fixture, (_) async {
      expect(find.text('Ahmad Khalil'), findsOneWidget);
      expect(find.text('Approved driver'), findsOneWidget);
      expect(find.textContaining('Toyota Prius'), findsOneWidget);
      expect(find.text('12-34567'), findsOneWidget);
      await _name(tester, 'Ahmad K.');
      expect(fixture.name, 'Ahmad K.');
      expect(find.text('Changes verified and saved.'), findsOneWidget);
      expect(find.text('12-34567'), findsOneWidget);
    });
  });

  testWidgets('foreign vehicle projection is rejected', (tester) async {
    await _run(tester, '/driver/profile', DriverAccountFixture(vehicleOwner: ids.otherId), (_) async {
      expect(find.textContaining('Toyota Prius'), findsNothing);
      expect(find.text('Driver profile could not be verified.'), findsOneWidget);
    });
  });

  testWidgets('failed save retains verified profile', (tester) async {
    await _run(tester, '/driver/profile', DriverAccountFixture()..failSave = true, (_) async {
      await _name(tester, 'Unverified change');
      expect(find.text('Ahmad Khalil'), findsOneWidget);
      expect(find.text('Unverified change'), findsNothing);
      expect(find.textContaining('could not be verified'), findsOneWidget);
    });
  });

  testWidgets('replacement session drops a pending profile write result', (tester) async {
    final fixture = DriverAccountFixture();
    final pending = Completer<DriverAccount>();
    final session = JourneySession();
    fixture.pendingWrite = pending.future;
    await _run(tester, '/driver/profile', fixture, (_) async {
      await _name(tester, 'Old session edit', settle: false);
      session.replace();
      pending.complete(fixture.account('Old session edit'));
      await tester.pumpAndSettle();
      expect(find.text('Old session edit'), findsNothing);
      expect(find.textContaining('Toyota Prius'), findsNothing);
    }, session: session);
  });

  testWidgets('Driver settings persist language and theme and open Driver inbox', (tester) async {
    final fixture = DriverAccountFixture();
    await _run(tester, '/driver/settings', fixture, (container) async {
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      expect(container.read(appLocaleProvider), const Locale('ar'));
      expect(container.read(appearanceThemeModeProvider), ThemeMode.dark);
      final restored = ProviderContainer(overrides: [
        appearancePreferencesProvider.overrideWithValue(fixture.preferences),
      ]);
      try {
        restored.read(appLocaleProvider);
        restored.read(appearanceThemeModeProvider);
        await tester.pump();
        expect(restored.read(appLocaleProvider), const Locale('ar'));
        expect(restored.read(appearanceThemeModeProvider), ThemeMode.dark);
      } finally {
        restored.dispose();
      }
      await tester.ensureVisible(find.text('Notifications'));
      await tester.tap(find.text('Notifications'));
      await tester.pumpAndSettle();
      expect(tester.widget<P9EngagementNotificationsRoute>(find.byType(P9EngagementNotificationsRoute)).requiredRole.name, 'driver');
    });
  });

  testWidgets('owned Cash trip support submits without payment mutation or payment ID', (tester) async {
    final fixture = DriverAccountFixture();
    await _run(tester, '/driver/support?trip=$driverFinanceCompletedId&topic=payment', fixture, (_) async {
      final contact = find.text('Contact support');
      await tester.ensureVisible(contact);
      await tester.tap(contact);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Please check the Cash receipt.');
      final send = find.text('Send request');
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(fixture.drafts.single.tripId, driverFinanceCompletedId);
      expect(fixture.drafts.single.category, HelpRequestCategory.payment);
      expect(fixture.drafts.single.paymentId, isNull);
      expect(find.text('Support request submitted.'), findsOneWidget);
    });
  });

  testWidgets('unavailable support and foreign trip are fail closed', (tester) async {
    await _run(tester, '/driver/support?trip=${ids.offerId}', DriverAccountFixture(), (_) async {
      expect(find.text('This trip could not be verified for support.'), findsOneWidget);
      expect(find.text('Contact support'), findsNothing);
    });
    await _run(tester, '/driver/support', DriverAccountFixture(), (_) async {
      expect(find.text('Support submission is unavailable.'), findsOneWidget);
      expect(find.text('Contact support'), findsNothing);
    }, support: false);
  });

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    for (final mode in Brightness.values) {
      testWidgets('production Driver profile ${locale.languageCode} ${mode.name}', (tester) async {
        await _run(tester, '/driver/profile', DriverAccountFixture(), (_) async {
          final node = tester.element(find.text('Ahmad Khalil'));
          expect(Directionality.of(node), locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr);
          expect(Theme.of(node).brightness, mode);
        }, locale: locale, brightness: mode);
      });
    }
  }
}
