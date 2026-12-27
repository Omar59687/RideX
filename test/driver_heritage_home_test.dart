import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/data/driver_trip_journey_port.dart';
import 'package:ridex/features/driver_flow/data/supabase_canonical_driver_port.dart';
import 'package:ridex/features/driver_flow/domain/driver_flow_contract.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_home_runtime.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'helpers/canonical_driver_presentation_harness.dart' show driverSession;
import 'helpers/fake_canonical_driver_port.dart' as fixture;
import 'helpers/fake_location.dart';
import 'helpers/driver_journey_fixture.dart';

class _Port extends JourneyPort {
  _Port({
    bool expired = false,
    bool foreign = false,
    bool withoutOfferTime = false,
    this.offerStops = const [],
  }) {
    final now = DateTime.now().toUtc();
    final offeredAt = now.subtract(Duration(seconds: expired ? 16 : 1));
    offer = {
      ...fixture.offerRow(),
      'driver_id': foreign ? fixture.otherId : fixture.driverId,
      if (!withoutOfferTime) 'offered_at': offeredAt.toIso8601String(),
      'expires_at':
          offeredAt.add(const Duration(seconds: 15)).toIso8601String(),
    };
    onCommand = (command) async {
      if (command == 'accept') {
        accept();
      } else {
        decline();
      }
      return null;
    };
  }

  @override
  Future<List<Map<String, Object?>>> readOfferedRows(DateTime after) async {
    final current = offer;
    return current != null && current['status'] == 'offered' ? [current] : [];
  }

  final List<DriverJourneyPlace> offerStops;

  @override
  Future<DriverOfferDetails?> readOfferDetails(
      CanonicalDriverOffer offer) async {
    return DriverOfferDetails(
      pickup: 'Rainbow Street',
      destination: 'Abdali Mall',
      pickupPoint: LocationPoint(latitude: 31.95, longitude: 35.92),
      destinationPoint: LocationPoint(latitude: 31.9632, longitude: 35.9082),
      fareFils: 5200,
      stops: offerStops,
    );
  }

  @override
  Future<void> setAvailability(
    DriverFlowAvailability expected,
    bool online,
  ) async {
    expect(expected.version, availability!['version']);
    availability = {
      ...availability!,
      'state': online ? 'available' : 'offline',
      'vehicle_id': online ? fixture.vehicleId : null,
      'version': expected.version + 1,
    };
  }

  @override
  Future<void> dispose() async {}
}

class _Session extends SessionController {
  @override
  SessionState build() => driverSession();

  void replace() => state = driverSession(id: fixture.otherId);
}

Future<void> _withHome(
  WidgetTester tester,
  _Port port,
  Future<void> Function(ProviderContainer) verify, {
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
  _Session? session,
  FakeLocationRepository? locationRepository,
}) async {
  final container = ProviderContainer(overrides: [
    driverHeritageHomeEnabledProvider.overrideWithValue(true),
    driverHomePortFactoryProvider.overrideWithValue(() => port),
    sessionControllerProvider.overrideWith(() => session ?? _Session()),
    locationServiceProvider.overrideWithValue(FakeLocationService()),
    if (locationRepository != null)
      locationRepositoryProvider.overrideWithValue(locationRepository),
    mapPlatformSupportedProvider.overrideWithValue(false),
    mapConfigurationProvider.overrideWith((_) async => false),
  ]);
  try {
    final router = container.read(appRouterProvider);
    try {
      router.go('/driver/home');
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: locale,
          theme: brightness == Brightness.dark
              ? AppTheme.dark(locale: locale)
              : AppTheme.light(locale: locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await verify(container);
    } finally {
      // Unmount and release timer owners inside the widget test's fake clock.
      try {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      } finally {
        router.dispose();
      }
    }
  } finally {
    container.dispose();
    await tester.pump();
  }
}

void main() {
  SharedPreferencesAsyncPlatform? previousPlatform;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    previousPlatform = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = previousPlatform;
  });

  testWidgets('configured Home reads canonical offline over mock online',
      (tester) async {
    final port = _Port()
      ..offer = null
      ..availability = {
        ...fixture.availabilityRow(),
        'state': 'offline',
        'vehicle_id': null,
        'reserved_booking_request_id': null,
      };
    await _withHome(tester, port, (container) async {
      expect(container.read(driverOnlineProvider), isTrue);
      expect(find.text('You’re offline'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Go online to receive Cash ride requests.'),
          findsOneWidget);
      expect(find.byTooltip('Driver options'), findsOneWidget);
      expect(find.byTooltip('Recenter map'), findsNothing);
      expect(find.text('Go online'), findsOneWidget);
      expect(find.text('Demo incoming trip'), findsNothing);
      final runtime = container.read(driverHomeRuntimeProvider(true))!;
      expect(await runtime.setOnline(true), isTrue);
      await tester.pump();
      expect(find.text('You’re online'), findsOneWidget);
      container.read(appRouterProvider).go('/driver/request');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container
            .read(appRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        '/driver/home',
      );
      expect(find.text('Incoming request'), findsNothing);
    });
  });

  testWidgets('recenter refreshes and uses only granted available location',
      (tester) async {
    final locationRepository = FakeLocationRepository(
      inspectedState: CurrentLocationState(
        status: CurrentLocationStatus.available,
        permission: LocationPermissionStatus.granted,
        point: LocationPoint(latitude: 31.9532, longitude: 35.9231),
      ),
    );
    final port = _Port()
      ..offer = null
      ..availability = {
        ...fixture.availabilityRow(),
        'state': 'offline',
        'vehicle_id': null,
        'reserved_booking_request_id': null,
      };
    await _withHome(
      tester,
      port,
      (_) async {
        final button = find.byTooltip('Recenter map');
        expect(button, findsOneWidget);
        final before = locationRepository.inspectCount;
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(locationRepository.inspectCount, greaterThan(before));
        expect(find.byTooltip('Recenter map'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      locationRepository: locationRepository,
    );
  });

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'request renders in ${locale.languageCode} ${brightness.name}',
          (tester) async {
        await _withHome(tester, _Port(), (_) async {
          final ar = locale.languageCode == 'ar';
          expect(find.text(ar ? 'طلب رحلة جديد' : 'New ride request'),
              findsOneWidget);
          expect(find.text(ar ? 'قبول الرحلة' : 'Accept ride'), findsOneWidget);
          expect(find.byType(LinearProgressIndicator), findsOneWidget);
          final decline = tester.widget<TextButton>(
              find.widgetWithText(TextButton, ar ? 'رفض' : 'Decline'));
          final expectedPalette = brightness == Brightness.dark
              ? HeritageHomePalette.dark
              : HeritageHomePalette.light;
          expect(decline.style?.foregroundColor?.resolve({}),
              expectedPalette.secondary);
          final requestContext = tester.element(find.text('Rainbow Street'));
          expect(Directionality.of(requestContext),
              ar ? TextDirection.rtl : TextDirection.ltr);
          expect(Theme.of(requestContext).brightness, brightness);
          expect(tester.takeException(), isNull);
        }, locale: locale, brightness: brightness);
      });
    }
  }

  testWidgets(
      'incoming offer shows stops, single countdown, and compact collapse',
      (tester) async {
    final port = _Port(
      offerStops: [
        DriverJourneyPlace(
          'First Circle',
          LocationPoint(latitude: 31.9535, longitude: 35.9219),
        ),
        DriverJourneyPlace(
          'Second Circle',
          LocationPoint(latitude: 31.9551, longitude: 35.9158),
        ),
      ],
    );
    await _withHome(tester, port, (_) async {
      expect(find.text('New ride request'), findsOneWidget);
      expect(find.text('2 stops'), findsOneWidget);
      expect(find.text('Cash ride'), findsOneWidget);
      expect(find.text('First Circle'), findsOneWidget);
      expect(find.text('Second Circle'), findsOneWidget);
      expect(find.text('Stop 1'), findsOneWidget);
      expect(find.text('Stop 2'), findsOneWidget);
      // Single countdown badge on the top floating banner (no duplicate in sheet).
      expect(find.textContaining(RegExp(r'^\d+s$')), findsOneWidget);

      final map = tester.widget<HeritageTripMap>(find.byType(HeritageTripMap));
      expect(map.stopPoints, hasLength(2));
      expect(map.stopNumbers, [1, 2]);

      await tester.tap(find.byTooltip('Collapse request'));
      await tester.pump();
      expect(find.text('5.20 JOD · 2 stops'), findsOneWidget);
      expect(find.text('First Circle'), findsNothing);
      expect(find.byTooltip('Expand request'), findsOneWidget);

      await tester.tap(find.byTooltip('Expand request'));
      await tester.pump();
      expect(find.text('First Circle'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('collapsed offer without stops shows fare and destination',
      (tester) async {
    await _withHome(tester, _Port(), (_) async {
      await tester.tap(find.byTooltip('Collapse request'));
      await tester.pump();
      expect(find.text('5.20 JOD · Abdali Mall'), findsOneWidget);
      expect(find.byTooltip('Expand request'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('offer countdown is absent without authoritative offer timing',
      (tester) async {
    await _withHome(tester, _Port(withoutOfferTime: true), (_) async {
      // Canonical discovery rejects offers without both authoritative times,
      // so an actionable request and its progress UI are withheld.
      expect(find.text('New ride request'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Accept ride'), findsNothing);
    });
  });

  test('geographic map projection preserves marker ordering and shared mapping',
      () {
    final pickup = LocationPoint(latitude: 31.9508, longitude: 35.9263);
    final destination = LocationPoint(latitude: 31.9632, longitude: 35.9082);
    final projector = HeritageTripMap.buildProjector(
      canvasSize: const Size(390, 820),
      bottomSheetFraction: 0,
      pickupPoint: pickup,
      destinationPoint: destination,
    );
    final pickupPixel = projector.project(pickup);
    final destinationPixel = projector.project(destination);
    expect(pickupPixel, isNot(destinationPixel));
    expect(destinationPixel.dy, lessThan(pickupPixel.dy));
    expect(destinationPixel.dx, lessThan(pickupPixel.dx));
  });

  for (final accept in [true, false]) {
    testWidgets('owned request uses canonical ${accept ? 'accept' : 'decline'}',
        (tester) async {
      final port = _Port();
      await _withHome(tester, port, (container) async {
        expect(find.text('Rainbow Street'), findsOneWidget);
        expect(find.text('Abdali Mall'), findsOneWidget);
        expect(find.text('5.20 JOD'), findsOneWidget);
        final label = accept ? 'Accept ride' : 'Decline';
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(port.calls.single.$1, accept ? 'accept' : 'decline');
        expect(port.calls.single.$2, fixture.offerId);
        expect(port.calls.single.$3, 1);
        expect(
          container
              .read(appRouterProvider)
              .routeInformationProvider
              .value
              .uri
              .path,
          accept ? '/driver/arrival' : '/driver/home',
        );
        if (accept) {
          expect(find.text('Trip accepted · Ready to head to pickup'),
              findsOneWidget);
          expect(find.text('Head to pickup'), findsOneWidget);
        } else {
          expect(find.text('You’re online'), findsOneWidget);
        }
        expect(find.text('Accept ride'), findsNothing);
      });
    });
  }

  for (final foreign in [false, true]) {
    testWidgets('${foreign ? 'foreign' : 'expired'} offer cannot be acted on',
        (tester) async {
      final port = _Port(expired: !foreign, foreign: foreign);
      await _withHome(tester, port, (_) async {
        expect(find.text('قبول الرحلة'), findsNothing);
        expect(find.text('Rainbow Street'), findsNothing);
        expect(port.calls, isEmpty);
      }, locale: const Locale('ar'), brightness: Brightness.dark);
    });
  }

  testWidgets('late accept response cannot publish into a replacement session',
      (tester) async {
    final response = Completer<Object?>();
    final port = _Port()..onCommand = (_) => response.future;
    final session = _Session();
    await _withHome(tester, port, (container) async {
      try {
        final button = find.text('Accept ride');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pump();
        expect(port.calls, hasLength(1));
        port
          ..driver = fixture.otherId
          ..epoch = port.epoch + 1
          ..sessionIdentity = Object()
          ..offer = null
          ..availability = null;
        session.replace();
        await tester.pump();
        expect(container.read(sessionControllerProvider).user?.id,
            fixture.otherId);
        response.complete(null);
        await tester.pump();
        expect(find.textContaining('Assignment verified'), findsNothing);
        expect(find.text('Rainbow Street'), findsNothing);
        expect(port.calls, hasLength(1));
      } finally {
        // Release the fake transport even when an earlier assertion fails.
        if (!response.isCompleted) response.complete(null);
        await tester.pump();
      }
    }, session: session);
  });
}
