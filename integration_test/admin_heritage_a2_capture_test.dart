import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/providers/admin_directory_provider.dart';
import 'package:ridex/core/providers/admin_operations_provider.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/admin_directory/admin_directory_screen.dart';
import 'package:ridex/features/admin_directory/admin_heritage_shell.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import '../test/helpers/admin_directory_fixture.dart';
import '../test/helpers/admin_operations_fixture.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('capture twenty A2 production route states', (tester) async {
    expect(EnvConfig.hasBackendConfig, isFalse);
    final captures = <Map<String, Object?>>[];
    var converted = false;
    for (final (stage, path, review) in [
      ('00-admin-manage-hub', '/admin/manage', false),
      ('03-admin-riders', '/admin/riders', false),
      ('04-admin-drivers', '/admin/drivers', false),
      ('05-admin-driver-verification', '/admin/applications', false),
      ('05b-admin-application-review', '/admin/applications', true),
    ]) {
      for (final locale in [const Locale('en'), const Locale('ar')]) {
        for (final brightness in Brightness.values) {
          final fixture = AdminDirectoryFixture();
          final container = ProviderContainer(overrides: [
            sessionControllerProvider.overrideWith(() => AdminFixtureSession()),
            adminDirectoryProvider.overrideWithValue(fixture),
            adminOperationsReaderProvider
                .overrideWithValue(AdminOperationsFixture()),
          ]);
          final router = container.read(appRouterProvider);
          try {
            router.go(path);
            await tester.pumpWidget(UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(
                debugShowCheckedModeBanner: false,
                routerConfig: router,
                locale: locale,
                theme: brightness == Brightness.dark
                    ? AppTheme.dark(locale: locale)
                    : AppTheme.light(locale: locale),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
              ),
            ));
            await tester.pumpAndSettle();
            expect(router.routeInformationProvider.value.uri.path, path);
            if (path == '/admin/manage') {
              expect(find.byType(AdminManageScreen), findsOneWidget);
            } else {
              expect(find.byType(AdminDirectoryScreen), findsOneWidget);
              final name = path == '/admin/riders'
                  ? 'Rider One'
                  : path == '/admin/drivers'
                      ? 'Driver One'
                      : 'Applicant One';
              expect(find.text(name), findsOneWidget);
              if (review) {
                await tester.tap(find.text(name));
                await tester.pumpAndSettle();
              }
            }
            if (!converted) {
              await binding.convertFlutterSurfaceToImage();
              converted = true;
              await tester.pump();
            }
            final context = tester.element(find.byType(AdminHeritageNav).first);
            final name = '${stage}_${brightness.name}_${locale.languageCode}';
            await binding.takeScreenshot(name);
            captures.add({
              'capture': '$name.png',
              'productionRoute': path,
              'applicationReviewOpen': review,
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
    binding.reportData!['a2Captures'] = captures;
  }, timeout: const Timeout(Duration(minutes: 8)));
}
