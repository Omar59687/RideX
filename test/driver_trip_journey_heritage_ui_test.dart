import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/driver_location.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/driver_tracking_providers.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/heritage_cancellation_sheet.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/data/driver_trip_journey_port.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_home_runtime.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_trip_journey_provider.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_map.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/driver_journey_fixture.dart';
import 'helpers/fake_canonical_driver_port.dart' as fixture;
import 'helpers/fake_location.dart';

class _HeritageJourneyPort extends JourneyPort {
  _HeritageJourneyPort({
    this.fareFils = 3500,
    this.passengerName = 'Omar Al-Masri',
    this.passengerPhone = '+962790001122',
    this.passengerEmail = 'omarrider@gmail.com',
  });

  final int? fareFils;
  final String? passengerName;
  final String? passengerPhone;
  final String? passengerEmail;

  @override
  Future<DriverJourneyDetails?> readJourney(CanonicalDriverTrip trip) async =>
      DriverJourneyDetails(
        pickup: DriverJourneyPlace(
          'Rainbow Street',
          LocationPoint(latitude: 31.9504, longitude: 35.9282),
        ),
        destination: DriverJourneyPlace(
          'Abdali Mall',
          LocationPoint(latitude: 31.9632, longitude: 35.9082),
        ),
        stops: [
          DriverJourneyPlace(
            'First Circle',
            LocationPoint(latitude: 31.9535, longitude: 35.9219),
          ),
        ],
        passengerName: passengerName,
        passengerPhone: passengerPhone,
        passengerEmail: passengerEmail,
        currentFareFils: fareFils,
        arrivedAt: DateTime.now().toUtc().subtract(const Duration(seconds: 75)),
      );
}

Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 350));
  }
}

Future<void> _mountHeritageJourney(
  WidgetTester tester,
  JourneyPort port,
  Future<void> Function(ProviderContainer container) body, {
  DriverTrackingState tracking = const DriverTrackingState.initial(),
  CurrentLocationState? locationState,
  Future<RouteResult?> Function(RouteRequest)? routeReader,
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
  String path = '/driver/arrival',
}) async {
  final container = ProviderContainer(overrides: [
    sessionControllerProvider.overrideWith(JourneySession.new),
    driverHeritageHomeEnabledProvider.overrideWithValue(true),
    driverHomePortFactoryProvider.overrideWithValue(() => port),
    driverJourneyRouteReaderProvider
        .overrideWithValue(routeReader ?? (_) async => null),
    driverCashRuntimeEnabledProvider.overrideWithValue(true),
    locationRepositoryProvider.overrideWithValue(
      locationState == null
          ? journeyLocation()
          : FakeLocationRepository(inspectedState: locationState),
    ),
    driverTrackingControllerProvider
        .overrideWith(() => JourneyTracking(tracking)),
  ]);
  final router = container.read(appRouterProvider);
  try {
    router.go(path);
    await tester.pumpWidget(
      UncontrolledProviderScope(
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
      ),
    );
    await _pumpFrames(tester);
    await body(container);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
    await tester.pump();
  }
}

void main() {
  testWidgets(
      'Heritage bottom sheet shows initials, cash fare pill, phone copy, and hides raw email under name',
      (tester) async {
    final port = _HeritageJourneyPort(
      fareFils: 3500,
      passengerName: 'Omar Al-Masri',
      passengerPhone: '+962790001122',
      passengerEmail: 'omarrider@gmail.com',
    )..assign(DriverTripLifecycleStatus.driverArriving);

    await _mountHeritageJourney(tester, port, (_) async {
      expect(find.text('OA'), findsOneWidget);
      expect(find.text('Omar Al-Masri'), findsOneWidget);
      expect(find.text('+962790001122'), findsOneWidget);
      expect(find.text('omarrider@gmail.com'), findsNothing);
      expect(find.text('3.50 JOD'), findsOneWidget);

      final routeCard = tester.widget<HeritageRouteSummaryCard>(
        find.byType(HeritageRouteSummaryCard),
      );
      expect(routeCard.pickupLabel, 'Rainbow Street');
      expect(routeCard.destinationLabel, 'Abdali Mall');
      expect(routeCard.stopLabels, ['First Circle']);
      expect(routeCard.highlightDestination, isFalse);

      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('inProgress highlights destination and displays fare pill',
      (tester) async {
    final port = _HeritageJourneyPort(fareFils: 4250)
      ..assign(DriverTripLifecycleStatus.inProgress);

    await _mountHeritageJourney(tester, port, (_) async {
      expect(find.text('4.25 JOD'), findsOneWidget);
      final routeCard = tester.widget<HeritageRouteSummaryCard>(
        find.byType(HeritageRouteSummaryCard),
      );
      expect(routeCard.highlightDestination, isTrue);
      expect(routeCard.pickupLabel, 'Rainbow Street');
      expect(routeCard.destinationLabel, 'Abdali Mall');
    }, path: '/driver/trip');
  });

  testWidgets(
      'falls back to granted device GPS immediately after accept and draws route polyline & ETA',
      (tester) async {
    final gpsPoint = LocationPoint(
      latitude: 31.9477,
      longitude: 35.9251,
      accuracyMeters: 10,
    );
    final port = _HeritageJourneyPort()
      ..assign(DriverTripLifecycleStatus.accepted);
    final requestedOrigins = <LocationPoint>[];

    await _mountHeritageJourney(
      tester,
      port,
      (_) async {
        expect(requestedOrigins, isNotEmpty);
        expect(requestedOrigins.first, gpsPoint);

        final map =
            tester.widget<HeritageTripMap>(find.byType(HeritageTripMap));
        expect(map.driverPoint, gpsPoint);
        expect(map.pickupPoint, isNotNull);
        expect(map.destinationPoint, isNotNull);
        expect(map.routeGeometry, isNotNull);
        expect(map.routeGeometry!.length, greaterThanOrEqualTo(2));
        expect(find.text('6 min · 1.8 km'), findsOneWidget);
      },
      locationState: CurrentLocationState(
        status: CurrentLocationStatus.available,
        permission: LocationPermissionStatus.granted,
        point: gpsPoint,
      ),
      routeReader: (request) async {
        requestedOrigins.add(request.origin);
        return RouteResult(
          request: request,
          geometry: [request.origin, request.destination],
          distanceMeters: 1800,
          durationSeconds: 340,
        );
      },
    );
  });

  testWidgets(
      'falls back to fresh unassigned confirmed driver location before trip-bound fix emits',
      (tester) async {
    final now = DateTime.now().toUtc();
    final idleFix = LocationPoint(
      latitude: 31.9485,
      longitude: 35.9260,
      accuracyMeters: 9,
    );
    final tracking = DriverTrackingState(
      status: DriverTrackingStatus.starting,
      latestConfirmedAt: now,
      latestConfirmedLocation: SavedDriverLocation(
        point: idleFix,
        sequence: 1,
        recordedAt: now,
        receivedAt: now,
        tripId: null,
      ),
    );
    final port = _HeritageJourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArriving);

    await _mountHeritageJourney(
      tester,
      port,
      (_) async {
        final map =
            tester.widget<HeritageTripMap>(find.byType(HeritageTripMap));
        expect(map.driverPoint, idleFix);
      },
      tracking: tracking,
    );
  });

  testWidgets('waiting state shows aqua arrival notice and tabular wait timer',
      (tester) async {
    final port = _HeritageJourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArrived);

    await _mountHeritageJourney(tester, port, (_) async {
      expect(find.text('Waiting for passenger'), findsOneWidget);
      expect(find.text('Passenger notified of your arrival'), findsOneWidget);
      expect(find.text('01:15'), findsOneWidget);
    });
  });

  testWidgets(
      'Heritage cancellation sheet opens with reasons, confirms cancel, and shows HeritageTripEndedView',
      (tester) async {
    final port = _HeritageJourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArrived);

    await _mountHeritageJourney(tester, port, (container) async {
      final cancelTrigger = find.text('Cancel ride');
      await tester.ensureVisible(cancelTrigger);
      await tester.tap(cancelTrigger);
      await _pumpFrames(tester);

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Cancel this trip?'), findsOneWidget);
      expect(find.text('Passenger not at pickup'), findsOneWidget);
      expect(find.text('Unable to reach pickup'), findsOneWidget);

      await tester.tap(find.byKey(
        const ValueKey('cancellation-reason-unable_to_reach_pickup'),
      ));
      await tester.pump();

      final confirmInSheet = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Cancel ride'),
      );
      await tester.tap(confirmInSheet);
      await _pumpFrames(tester);

      expect(port.transitions.single.$1, fixture.tripId);
      expect(port.transitions.single.$3,
          DriverTripLifecycleStatus.cancelledByDriver);
      expect(find.byType(HeritageTripEndedView), findsOneWidget);
      expect(find.text('You cancelled the trip'), findsOneWidget);
      expect(find.text('The trip was cancelled.'), findsOneWidget);
      expect(find.text('Driver Home'), findsOneWidget);
    });
  });

  testWidgets(
      'rider cancellation shows HeritageTripEndedView with coral emblem',
      (tester) async {
    final port = _HeritageJourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArriving);

    await _mountHeritageJourney(tester, port, (container) async {
      port.trip = {...port.trip!, 'status': 'cancelledByRider', 'version': 2};
      await container
          .read(driverTripJourneyProvider(true))!
          .progression
          .refresh();
      await _pumpFrames(tester);

      final ended = tester.widget<HeritageTripEndedView>(
        find.byType(HeritageTripEndedView),
      );
      expect(ended.isCancelled, isTrue);
      expect(find.text('Passenger cancelled the trip'), findsOneWidget);
      expect(find.text('The passenger cancelled the trip.'), findsOneWidget);
      expect(find.text('Rainbow Street'), findsNothing);
    });
  });

  testWidgets('completed terminal state shows Aqua emblem and Driver Home CTA',
      (tester) async {
    final port = _HeritageJourneyPort()
      ..assign(DriverTripLifecycleStatus.completed);

    await _mountHeritageJourney(tester, port, (_) async {
      final ended = tester.widget<HeritageTripEndedView>(
        find.byType(HeritageTripEndedView),
      );
      expect(ended.isCancelled, isFalse);
      expect(find.text('Trip completed'), findsOneWidget);
      expect(find.text('This trip is no longer active.'), findsOneWidget);
      expect(find.text('Driver Home'), findsOneWidget);
    });
  });

  testWidgets(
      'Arabic RTL dark mode renders Heritage journey cleanly without overflow',
      (tester) async {
    final port = _HeritageJourneyPort(fareFils: 3500)
      ..assign(DriverTripLifecycleStatus.driverArrived);

    await _mountHeritageJourney(
      tester,
      port,
      (_) async {
        expect(find.text('بانتظار الراكب'), findsOneWidget);
        expect(find.text('تم إشعار الراكب بوصولك'), findsOneWidget);
        expect(find.text('3.50 د.أ'), findsOneWidget);
        final heading = find.text('بانتظار الراكب');
        expect(Directionality.of(tester.element(heading)), TextDirection.rtl);
        expect(Theme.of(tester.element(heading)).brightness, Brightness.dark);
        expect(tester.takeException(), isNull);
      },
      locale: const Locale('ar'),
      brightness: Brightness.dark,
    );
  });
}
