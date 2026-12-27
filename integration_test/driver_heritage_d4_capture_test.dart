import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/features/driver_account/driver_settings_screen.dart';
import 'package:ridex/features/driver_account/driver_support_screen.dart';
import 'package:ridex/features/profile/presentation/screens/driver_profile_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import '../test/helpers/driver_account_fixture.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('capture twelve D4 production route states', (tester) async {
    expect(EnvConfig.hasBackendConfig, isFalse);
    final manifest = <Map<String, Object?>>[];
    var converted = false;
    final scenes = [
      ('09-account-vehicle', '/driver/profile', DriverProfileScreen, 'approved Driver with owned active vehicle'),
      ('10a-settings', '/driver/settings', DriverSettingsScreen, 'local preferences and granted permission'),
      ('10b-help-support', '/driver/support', DriverSupportScreen, 'authorized support with owned latest trip'),
    ];
    for (final (stage, path, widgetType, state) in scenes) {
      for (final locale in [const Locale('en'), const Locale('ar')]) {
        for (final brightness in Brightness.values) {
          final fixture = DriverAccountFixture();
          final container = ProviderContainer(overrides: fixture.overrides());
          await container.read(appLocaleProvider.notifier).setLocale(locale);
          await container.read(appearanceThemeModeProvider.notifier).setThemeMode(
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
          );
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
            final finder = find.byType(widgetType);
            expect(finder, findsOneWidget);
            expect(router.routeInformationProvider.value.uri.path, path);
            if (path == '/driver/profile') expect(find.text('12-34567'), findsOneWidget);
            if (path == '/driver/support') expect(find.text('Abdali Mall'), findsOneWidget);
            if (!converted) {
              await binding.convertFlutterSurfaceToImage();
              converted = true;
              await tester.pump();
            }
            final ctx = tester.element(finder);
            final name = '${stage}_${brightness.name}_${locale.languageCode}';
            await binding.takeScreenshot(name);
            final reference = '${brightness.name}-${locale.languageCode}';
            manifest.add({
              'capture': '$name.png',
              'productionRoute': router.routeInformationProvider.value.uri.path,
              'resolvedWidget': tester.widget(finder).runtimeType.toString(),
              'fixtureState': state,
              'locale': Localizations.localeOf(ctx).languageCode,
              'theme': Theme.of(ctx).brightness.name,
              'direction': Directionality.of(ctx).name,
              'devicePixelRatio': MediaQuery.devicePixelRatioOf(ctx),
              'approvedReference': reference == 'light-en' || reference == 'dark-ar'
                  ? 'ui-lab/screenshots/driver-complete/$reference/$stage.png'
                  : null,
            });
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            router.dispose();
            container.dispose();
            await tester.pump();
          }
        }
      }
    }
    binding.reportData!['d4Captures'] = manifest;
  }, timeout: const Timeout(Duration(minutes: 5)));
}
