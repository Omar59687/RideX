import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/features/admin_operations/admin_operations_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import '../test/helpers/admin_operations_fixture.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('capture eight A1 production route states', (tester) async {
    expect(EnvConfig.hasBackendConfig, isFalse);
    final manifest = <Map<String, Object?>>[];
    var converted = false;
    for (final (stage, path) in [
      ('01-admin-dashboard', '/admin'),
      ('02-admin-live-operations', '/admin/operations'),
    ]) {
      for (final locale in [const Locale('en'), const Locale('ar')]) {
        for (final brightness in Brightness.values) {
          final fixture = AdminOperationsFixture();
          final container = ProviderContainer(overrides: fixture.overrides());
          final router = container.read(appRouterProvider);
          try {
            router.go(path);
            await tester.pumpWidget(UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(routerConfig: router, locale: locale,
                theme: brightness == Brightness.dark ? AppTheme.dark(locale: locale) : AppTheme.light(locale: locale),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
              ),
            ));
            await tester.pumpAndSettle();
            final finder = find.byType(AdminOperationsScreen);
            expect(finder, findsOneWidget);
            expect(router.routeInformationProvider.value.uri.path, path);
            expect(fixture.calls, greaterThan(0));
            final operations = tester.widget<AdminOperationsScreen>(finder).operations;
            expect(operations, path == '/admin/operations');
            if (operations) {
              expect(find.byKey(const ValueKey('admin-row-$adminTripOne')), findsOneWidget);
            } else {
              expect(find.byKey(const ValueKey('admin-count-active')), findsOneWidget);
            }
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
              'fixtureState': operations ? 'listed active trips and GPS states; Maps disabled'
                  : 'fixture aggregate counts and partial support metric',
              'locale': Localizations.localeOf(ctx).languageCode,
              'theme': Theme.of(ctx).brightness.name,
              'direction': Directionality.of(ctx).name,
              'devicePixelRatio': MediaQuery.devicePixelRatioOf(ctx),
              'approvedReference': reference == 'light-en' || reference == 'dark-ar'
                  ? 'ui-lab/screenshots/admin-complete/$reference/$stage.png' : null,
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
    binding.reportData!['a1Captures'] = manifest;
  }, timeout: const Timeout(Duration(minutes: 5)));
}
