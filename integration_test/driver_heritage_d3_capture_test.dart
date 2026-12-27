import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/features/driver_finance/driver_earnings_screen.dart';
import 'package:ridex/features/driver_finance/driver_heritage_cash_screen.dart';
import 'package:ridex/features/history/presentation/screens/driver_canonical_history_screens.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import '../test/helpers/driver_finance_fixture.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('capture twelve D3 production route states', (tester) async {
    expect(EnvConfig.hasBackendConfig, isFalse);
    final manifest = <Map<String, Object?>>[];
    var converted = false;
    final scenes = [
      ('06-trip-completion', '/driver/completed?trip=$driverFinanceCompletedId', DriverHeritageCashScreen, 'completed with owned Cash receipt'),
      ('07-earnings', '/driver/earnings', DriverEarningsScreen, 'week with verified Cash receipts'),
      ('08-activity-cards', '/history', DriverCanonicalHistoryScreen, 'completed and cancelled owned trips'),
    ];
    for (final (stage, path, widgetType, state) in scenes) {
      for (final locale in [const Locale('en'), const Locale('ar')]) {
        for (final brightness in Brightness.values) {
          final fixture = DriverFinanceFixture();
          final container = ProviderContainer(overrides: fixture.overrides());
          final router = container.read(appRouterProvider);
          try {
            router.go(path);
            await tester.pumpWidget(UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(
                routerConfig: router,
                locale: locale,
                theme: brightness == Brightness.dark ? AppTheme.dark(locale: locale) : AppTheme.light(locale: locale),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
              ),
            ));
            await tester.pumpAndSettle();
            final finder = find.byType(widgetType);
            expect(finder, findsOneWidget);
            expect(router.routeInformationProvider.value.uri.toString(), path);
            if (stage == '06-trip-completion') {
              expect(find.textContaining('RX-5200'), findsOneWidget);
            } else {
              expect(find.text('Abdali Mall'), findsOneWidget);
            }
            if (!converted) {
              await binding.convertFlutterSurfaceToImage();
              converted = true;
              await tester.pump();
            }
            final ctx = tester.element(finder);
            final name = '${stage}_${brightness.name}_${locale.languageCode}';
            await binding.takeScreenshot(name);
            final referenceMode = '${brightness.name}-${locale.languageCode}';
            manifest.add({
              'capture': '$name.png',
              'productionRoute': router.routeInformationProvider.value.uri.toString(),
              'resolvedWidget': tester.widget(finder).runtimeType.toString(),
              'fixtureState': state,
              'locale': Localizations.localeOf(ctx).languageCode,
              'theme': Theme.of(ctx).brightness.name,
              'direction': Directionality.of(ctx).name,
              'devicePixelRatio': MediaQuery.devicePixelRatioOf(ctx),
              'approvedReference': referenceMode == 'light-en' || referenceMode == 'dark-ar'
                  ? 'ui-lab/screenshots/driver-complete/$referenceMode/$stage.png'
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
    binding.reportData!['d3Captures'] = manifest;
  }, timeout: const Timeout(Duration(minutes: 5)));
}
