import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/driver_tracking_providers.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_home_runtime.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_trip_journey_provider.dart';
import 'package:ridex/features/driver_flow/presentation/screens/driver_trip_journey_screen.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_map.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import '../test/helpers/driver_journey_fixture.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('capture production Driver journey in twelve modes', (tester) async {
    expect(EnvConfig.hasBackendConfig, isFalse);
    final manifest = <Map<String, Object?>>[];
    var converted = false;
    for (final status in [
      DriverTripLifecycleStatus.driverArriving,
      DriverTripLifecycleStatus.driverArrived,
      DriverTripLifecycleStatus.inProgress,
    ]) {
      final stage = switch (status) {
        DriverTripLifecycleStatus.driverArriving => '03-navigate-to-pickup',
        DriverTripLifecycleStatus.driverArrived => '04-passenger-pickup',
        _ => '05-active-trip',
      };
      final path = driverJourneyPath(status)!;
      final active = status == DriverTripLifecycleStatus.inProgress;
      final waiting = status == DriverTripLifecycleStatus.driverArrived;
      for (final locale in [const Locale('en'), const Locale('ar')]) {
        for (final brightness in Brightness.values) {
          final name = '${stage}_${brightness.name}_${locale.languageCode}';
          final port = JourneyPort()..assign(status);
          final container = ProviderContainer(overrides: [
            sessionControllerProvider.overrideWith(JourneySession.new),
            driverHeritageHomeEnabledProvider.overrideWithValue(true),
            driverHomePortFactoryProvider.overrideWithValue(() => port),
            locationRepositoryProvider.overrideWithValue(journeyLocation()),
            driverTrackingControllerProvider.overrideWith(
              () => JourneyTracking(journeyGps()),
            ),
            driverCashRuntimeEnabledProvider.overrideWithValue(false),
            driverJourneyRouteReaderProvider.overrideWithValue((request) async =>
                RouteResult(
                  request: request,
                  geometry: [request.origin, ...request.intermediatePoints, request.destination],
                  distanceMeters: active ? 6400 : 1200,
                  durationSeconds: active ? 1080 : 240,
                )),
          ]);
          final router = container.read(appRouterProvider);
          try {
            router.go(path);
            await tester.pumpWidget(UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(
                routerConfig: router,
                theme: brightness == Brightness.dark
                    ? AppTheme.dark(locale: locale)
                    : AppTheme.light(locale: locale),
                locale: locale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
              ),
            ));
            for (var frame = 0; frame < 5; frame++) {
              await tester.pump(const Duration(milliseconds: 250));
            }
            final trip = container.read(driverTripJourneyProvider(true))?.progression.trip;
            final resolved = find.byType(DriverTripJourneyScreen);
            final map = tester.widget<HeritageTripMap>(find.byType(HeritageTripMap));
            expect(resolved, findsOneWidget);
            expect(router.routeInformationProvider.value.uri.path, path);
            expect(trip?.status, status);
            expect(map.driverPoint, isNotNull);
            expect(map.routeGeometry, waiting ? isNull : isNotNull);
            expect(port.transitions, isEmpty);
            if (!converted) {
              await binding.convertFlutterSurfaceToImage();
              converted = true;
              await tester.pump();
            }
            final context = tester.element(resolved);
            final size = MediaQuery.sizeOf(context);
            final dpr = MediaQuery.devicePixelRatioOf(context);
            await binding.takeScreenshot(name);
            manifest.add({
              'capture': '$name.png',
              'productionRoute': router.routeInformationProvider.value.uri.path,
              'resolvedWidget': tester.widget(resolved).runtimeType.toString(),
              'status': trip!.status.backendValue,
              'fixture': 'owned canonical Cash trip, confirmed trip GPS, synthetic route service',
              'approvedReference': (brightness == Brightness.light && locale.languageCode == 'en') ||
                      (brightness == Brightness.dark && locale.languageCode == 'ar')
                  ? 'ui-lab/screenshots/driver-complete/${brightness.name}-${locale.languageCode}/$stage.png'
                  : null,
              'routeGeometry': !waiting,
              'completionEnabled': false,
              'locale': Localizations.localeOf(context).languageCode,
              'direction': Directionality.of(context).name,
              'theme': Theme.of(context).brightness.name,
              'logicalWidth': size.width,
              'logicalHeight': size.height,
              'devicePixelRatio': dpr,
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
    binding.reportData!['d2Captures'] = manifest;
  });
}
