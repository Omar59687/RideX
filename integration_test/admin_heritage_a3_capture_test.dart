import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/providers/admin_trip_finance_provider.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';
import 'package:ridex/features/admin_trip_finance/admin_trip_finance_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import '../test/helpers/admin_operations_fixture.dart';
import '../test/helpers/admin_trip_finance_fixture.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Capture eight A3 production route states',
    (tester) async {
      expect(EnvConfig.hasBackendConfig, isFalse);
      final captures = <Map<String, Object?>>[];
      var converted = false;
      for (final (stage, path) in [
        ('06-admin-trips', '/admin/trips'),
        ('07-admin-finances', '/admin/finances'),
      ]) {
        for (final locale in [const Locale('en'), const Locale('ar')]) {
          for (final brightness in Brightness.values) {
            final container = ProviderContainer(
              overrides: [
                sessionControllerProvider.overrideWith(
                  () => AdminFixtureSession(),
                ),
                adminTripFinanceGatewayProvider.overrideWithValue(
                  AdminTripFinanceFixture(),
                ),
              ],
            );
            final router = container.read(appRouterProvider);
            try {
              router.go(path);
              await tester.pumpWidget(
                UncontrolledProviderScope(
                  container: container,
                  child: MaterialApp.router(
                    debugShowCheckedModeBanner: false,
                    routerConfig: router,
                    locale: locale,
                    theme: brightness == Brightness.dark
                        ? AppTheme.dark(locale: locale)
                        : AppTheme.light(locale: locale),
                    localizationsDelegates:
                        AppLocalizations.localizationsDelegates,
                    supportedLocales: AppLocalizations.supportedLocales,
                  ),
                ),
              );
              await tester.pumpAndSettle();
              expect(router.routeInformationProvider.value.uri.path, path);
              expect(find.byType(AdminTripFinanceScreen), findsOneWidget);
              expect(find.textContaining('Driver One'), findsOneWidget);
              if (!converted) {
                await binding.convertFlutterSurfaceToImage();
                converted = true;
                await tester.pump();
              }
              final context = tester.element(
                find.byType(AdminHeritageNav).first,
              );
              final name = '${stage}_${brightness.name}_${locale.languageCode}';
              await binding.takeScreenshot(name);
              captures.add({
                'capture': '$name.png',
                'productionRoute': path,
                'locale': Localizations.localeOf(context).languageCode,
                'theme': Theme.of(context).brightness.name,
                'direction': Directionality.of(context).name,
                'devicePixelRatio': MediaQuery.devicePixelRatioOf(context),
                'evidenceType': 'authorized fixture, no live backend',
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
      binding.reportData!['a3Captures'] = captures;
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
