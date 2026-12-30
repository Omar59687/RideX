import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/driver_tracking_providers.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/data/driver_trip_journey_port.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_home_runtime.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_trip_journey_provider.dart';
import 'package:ridex/features/driver_flow/presentation/screens/driver_trip_journey_screen.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_map.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/driver_journey_fixture.dart';
import 'helpers/fake_canonical_driver_port.dart' as fixture;

const _action = ValueKey('driver-journey-primary');
const _confirmStop = ValueKey('driver-journey-confirm-stop');

class _PhoneJourneyPort extends JourneyPort {
  _PhoneJourneyPort(this.passengerPhone);
  final String passengerPhone;

  @override
  Future<DriverJourneyDetails?> readJourney(CanonicalDriverTrip trip) async =>
      DriverJourneyDetails(
        pickup: DriverJourneyPlace('Rainbow Street',
            LocationPoint(latitude: 31.9504, longitude: 35.9282)),
        destination: DriverJourneyPlace('Abdali Mall',
            LocationPoint(latitude: 31.9632, longitude: 35.9082)),
        stops: [
          DriverJourneyPlace('First Circle',
              LocationPoint(latitude: 31.9535, longitude: 35.9219)),
        ],
        passengerName: 'Omar A.',
        passengerPhone: passengerPhone,
        arrivedAt: DateTime.now().toUtc().subtract(const Duration(seconds: 84)),
      );
}

class _StopJourneyPort extends JourneyPort
    implements CanonicalTripStopCommandPort {
  final reachedStops = <(String, int, int, String)>[];

  @override
  Future<Object?> reachTripStop(
    String tripId,
    int sequence,
    int version,
    String key,
  ) async {
    reachedStops.add((tripId, sequence, version, key));
    final currentStops = List<Map<String, Object?>>.from(
      (trip!['trip_stops'] as List).cast<Map<String, Object?>>(),
    );
    final updatedStops = [
      for (final stop in currentStops)
        if (stop['sequence'] == sequence)
          {
            ...stop,
            'reached_at': DateTime.now().toUtc().toIso8601String(),
            'reached_by': driver,
          }
        else
          stop,
    ];
    trip = {
      ...trip!,
      'version': version + 1,
      'trip_stops': updatedStops,
    };
    return {'status': 'ok'};
  }
}

Future<void> _frames(WidgetTester tester) async {
  for (var index = 0; index < 4; index++) {
    await tester.pump(const Duration(milliseconds: 350));
  }
}

Future<void> _withJourney(
  WidgetTester tester,
  JourneyPort port,
  Future<void> Function(ProviderContainer) verify, {
  DriverTrackingState tracking = const DriverTrackingState.initial(),
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
  bool cashEnabled = false,
  String path = '/driver/arrival',
  JourneySession? session,
}) async {
  final container = ProviderContainer(overrides: [
    sessionControllerProvider.overrideWith(() => session ?? JourneySession()),
    driverHeritageHomeEnabledProvider.overrideWithValue(true),
    driverHomePortFactoryProvider.overrideWithValue(() => port),
    driverJourneyRouteReaderProvider.overrideWithValue((_) async => null),
    driverCashRuntimeEnabledProvider.overrideWithValue(cashEnabled),
    locationRepositoryProvider.overrideWithValue(journeyLocation()),
    driverTrackingControllerProvider
        .overrideWith(() => JourneyTracking(tracking)),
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
    await _frames(tester);
    await verify(container);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
    await tester.pump();
  }
}

Future<void> _act(WidgetTester tester) async {
  final button = find.byKey(_action);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await _frames(tester);
}

void main() {
  test('buildDriverExternalNavigationUri routes pickup and ordered waypoints',
      () {
    final pickup = LocationPoint(latitude: 31.9500, longitude: 35.9200);
    final stop1 = LocationPoint(latitude: 31.9535, longitude: 35.9219);
    final stop2 = LocationPoint(latitude: 31.9551, longitude: 35.9158);
    final destination = LocationPoint(latitude: 31.9632, longitude: 35.9082);

    // Before trip start: pickup directly, no waypoints.
    final toPickup = buildDriverExternalNavigationUri(destination: pickup);
    expect(toPickup.scheme, 'https');
    expect(toPickup.host, 'www.google.com');
    expect(toPickup.path, '/maps/dir/');
    expect(toPickup.queryParameters['api'], '1');
    expect(toPickup.queryParameters['travelmode'], 'driving');
    expect(toPickup.queryParameters['destination'], '31.95,35.92');
    expect(toPickup.queryParameters.containsKey('waypoints'), isFalse);

    // During inProgress with 2 unreached stops.
    final twoStops = buildDriverExternalNavigationUri(
      destination: destination,
      waypoints: [stop1, stop2],
    );
    expect(twoStops.queryParameters['destination'], '31.9632,35.9082');
    expect(
      twoStops.queryParameters['waypoints'],
      '31.9535,35.9219|31.9551,35.9158',
    );

    // After Stop 1 is reached: only Stop 2 remains.
    final oneStop = buildDriverExternalNavigationUri(
      destination: destination,
      waypoints: [stop2],
    );
    expect(oneStop.queryParameters['waypoints'], '31.9551,35.9158');

    // Once all stops are reached: omit waypoints.
    final noStops = buildDriverExternalNavigationUri(destination: destination);
    expect(noStops.queryParameters['destination'], '31.9632,35.9082');
    expect(noStops.queryParameters.containsKey('waypoints'), isFalse);
  });

  for (final status in [
    DriverTripLifecycleStatus.accepted,
    DriverTripLifecycleStatus.driverArriving,
    DriverTripLifecycleStatus.driverArrived,
    DriverTripLifecycleStatus.inProgress,
  ]) {
    testWidgets('restores ${status.name} via Driver Home', (tester) async {
      final port = JourneyPort()..assign(status);
      await _withJourney(tester, port, (container) async {
        expect(find.byType(DriverTripJourneyScreen), findsOneWidget);
        expect(
            container
                .read(appRouterProvider)
                .routeInformationProvider
                .value
                .uri
                .path,
            driverJourneyPath(status));
        expect(
            container
                .read(driverTripJourneyProvider(true))
                ?.progression
                .trip
                ?.id,
            fixture.tripId);
        expect(port.transitions, isEmpty);
      }, path: '/driver/home');
    });
  }

  testWidgets('foreign assignment never renders or dispatches', (tester) async {
    final port = JourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArriving);
    port.trip!['driver_id'] = fixture.otherId;
    await _withJourney(tester, port, (_) async {
      expect(find.text('Rainbow Street'), findsNothing);
      expect(find.byKey(_action), findsNothing);
      expect(port.transitions, isEmpty);
    });
  });

  testWidgets('accepted and driverArriving show distinct pickup feedback',
      (tester) async {
    final port = JourneyPort()..assign(DriverTripLifecycleStatus.accepted);
    await _withJourney(tester, port, (_) async {
      expect(
          find.text('Trip accepted · Ready to head to pickup'), findsOneWidget);
      expect(find.text('Head to pickup'), findsOneWidget);
      await _act(tester);
      expect(find.text('Heading to pickup'), findsOneWidget);
      expect(find.text('I’ve arrived'), findsOneWidget);
      expect(
          port.transitions.single.$3, DriverTripLifecycleStatus.driverArriving);
    });
  });

  testWidgets('arrival and start follow backend status and version',
      (tester) async {
    final port = JourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArriving);
    await _withJourney(tester, port, (container) async {
      final journey = container.read(driverTripJourneyProvider(true))!;
      await journey.progression.advance();
      await _frames(tester);
      expect(find.text('Waiting for passenger'), findsOneWidget);
      expect(
          port.transitions.single.$3, DriverTripLifecycleStatus.driverArrived);
      await _act(tester);
      expect(port.transitions.map((entry) => entry.$2), [1, 2]);
      expect(port.transitions.last.$3, DriverTripLifecycleStatus.inProgress);
      expect(find.text('Abdali Mall'), findsOneWidget);
      expect(find.text('First Circle'), findsOneWidget);
      expect(find.text('Cash ride'), findsOneWidget);
      expect(
          tester.widget<FilledButton>(find.byKey(_action)).onPressed, isNull);
      expect(find.textContaining('Receipt verified'), findsNothing);
      await container
          .read(driverTripJourneyProvider(true))!
          .progression
          .advance();
      expect(port.transitions, hasLength(2));
    });
  });

  for (final status in [
    DriverTripLifecycleStatus.driverArriving,
    DriverTripLifecycleStatus.driverArrived,
  ]) {
    testWidgets('ambiguous command from ${status.name} is never replayed',
        (tester) async {
      final port = JourneyPort()
        ..assign(status)
        ..beforeTransition = () async {
          throw StateError('Lost RPC response');
        };
      await _withJourney(tester, port, (container) async {
        final progress =
            container.read(driverTripJourneyProvider(true))!.progression;
        await Future.wait([progress.advance(), progress.advance()]);
        await _frames(tester);
        expect(port.transitions, hasLength(1));
        expect(
            find.text('Trip status could not be confirmed.'), findsOneWidget);
        expect(
            tester.widget<FilledButton>(find.byKey(_action)).onPressed, isNull);
        await progress.advance();
        expect(port.transitions, hasLength(1));
      });
    });
  }

  testWidgets('Rider cancellation clears owned journey actions and details',
      (tester) async {
    final port = JourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArriving);
    await _withJourney(tester, port, (container) async {
      port.trip = {...port.trip!, 'status': 'cancelledByRider', 'version': 2};
      await container
          .read(driverTripJourneyProvider(true))!
          .progression
          .refresh();
      await _frames(tester);
      expect(find.text('The passenger cancelled the trip.'), findsOneWidget);
      expect(find.byKey(_action), findsNothing);
      expect(find.text('Rainbow Street'), findsNothing);
    });
  });

  testWidgets('assignment loss removes the pickup controls', (tester) async {
    final port = JourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArriving);
    await _withJourney(tester, port, (container) async {
      port.availability = {
        ...port.availability!,
        'state': 'offline',
        'vehicle_id': null,
        'active_trip_id': null,
        'version': 5,
      };
      await container
          .read(driverTripJourneyProvider(true))!
          .progression
          .refresh();
      await _frames(tester);
      expect(find.byKey(_action), findsNothing);
      expect(find.text('Rainbow Street'), findsNothing);
      expect(port.transitions, isEmpty);
    });
  });

  testWidgets('confirmed pre-pickup cancellation uses the owned version',
      (tester) async {
    final port = JourneyPort()..assign(DriverTripLifecycleStatus.driverArrived);
    await _withJourney(tester, port, (_) async {
      final cancel = find.text('Cancel ride');
      await tester.ensureVisible(cancel);
      await tester.tap(cancel);
      await _frames(tester);
      final dialogCancel = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Yes, cancel trip'),
      );
      expect(dialogCancel, findsOneWidget);
      expect(
        find.byKey(
            const ValueKey('cancellation-reason-passenger_not_at_pickup')),
        findsNothing,
      );
      await tester.tap(dialogCancel);
      await _frames(tester);
      expect(port.transitions.single.$1, fixture.tripId);
      expect(port.transitions.single.$2, 1);
      expect(port.transitions.single.$3,
          DriverTripLifecycleStatus.cancelledByDriver);
      expect(find.text('The trip was cancelled.'), findsOneWidget);
    });
  });

  testWidgets('a newer trip version blocks stale arrival before RPC',
      (tester) async {
    final port = JourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArriving);
    await _withJourney(tester, port, (container) async {
      port.trip = {...port.trip!, 'version': 2};
      await container
          .read(driverTripJourneyProvider(true))!
          .progression
          .advance();
      await _frames(tester);
      expect(port.transitions, isEmpty);
      expect(find.text('Trip status could not be confirmed.'), findsOneWidget);
    });
  });

  testWidgets('late transition response cannot publish to replacement session',
      (tester) async {
    final hold = Completer<void>();
    final session = JourneySession();
    final port = JourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArriving)
      ..beforeTransition = () => hold.future;
    await _withJourney(tester, port, (container) async {
      final progress =
          container.read(driverTripJourneyProvider(true))!.progression;
      final pending = progress.advance();
      try {
        await _frames(tester);
        expect(port.transitions, hasLength(1));
        session.replace();
        await _frames(tester);
        expect(find.text('Rainbow Street'), findsNothing);
      } finally {
        hold.complete();
        await pending;
      }
      await _frames(tester);
      expect(find.text('Waiting for passenger'), findsNothing);
      expect(port.transitions, hasLength(1));
    }, session: session);
  });

  testWidgets('active trip hands off to existing gated route without a write',
      (tester) async {
    final port = JourneyPort()..assign(DriverTripLifecycleStatus.inProgress);
    await _withJourney(tester, port, (_) async {
      await _act(tester);
      expect(find.text('Complete cash trip'), findsOneWidget);
      expect(port.transitions, isEmpty);
      expect(find.textContaining('Receipt verified'), findsNothing);
    }, cashEnabled: true, path: '/driver/trip');
  });

  for (final kind in ['missing', 'stale', 'foreign', 'fresh']) {
    testWidgets('GPS marker requires a fresh trip fix: $kind', (tester) async {
      final tracking = switch (kind) {
        'missing' => const DriverTrackingState.initial(),
        'stale' => journeyGps(age: const Duration(minutes: 2)),
        'foreign' => journeyGps(tripId: fixture.bookingId),
        _ => journeyGps(),
      };
      await _withJourney(
          tester, JourneyPort()..assign(DriverTripLifecycleStatus.inProgress),
          (_) async {
        final map =
            tester.widget<HeritageTripMap>(find.byType(HeritageTripMap));
        expect(map.driverPoint, kind == 'fresh' ? isNotNull : isNull);
        expect(map.routeGeometry, isNull);
      }, tracking: tracking, path: '/driver/trip');
    });
  }

  testWidgets('inProgress multi-stop progression confirms stops sequentially',
      (tester) async {
    final port = _StopJourneyPort()
      ..assign(DriverTripLifecycleStatus.inProgress);
    port.trip = {
      ...port.trip!,
      'trip_stops': [
        {
          'sequence': 1,
          'label': 'First Circle',
          'location': {'latitude': 31.9535, 'longitude': 35.9219},
          'reached_at': null,
          'reached_by': null,
        },
        {
          'sequence': 2,
          'label': 'Second Circle',
          'location': {'latitude': 31.9551, 'longitude': 35.9158},
          'reached_at': null,
          'reached_by': null,
        },
      ],
    };
    await _withJourney(tester, port, (_) async {
      expect(find.text('Confirm stop 1 reached'), findsOneWidget);
      expect(find.text('First Circle'), findsOneWidget);
      expect(find.text('Second Circle'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);

      await tester.ensureVisible(find.byKey(_confirmStop));
      await tester.tap(find.byKey(_confirmStop));
      await _frames(tester);

      expect(port.reachedStops, hasLength(1));
      expect(port.reachedStops.first.$2, 1);
      expect(find.text('Reached'), findsOneWidget);
      expect(find.text('Confirm stop 2 reached'), findsOneWidget);

      await tester.ensureVisible(find.byKey(_confirmStop));
      await tester.tap(find.byKey(_confirmStop));
      await _frames(tester);

      expect(port.reachedStops, hasLength(2));
      expect(port.reachedStops.last.$2, 2);
      expect(find.text('Reached'), findsNWidgets(2));
      expect(find.byKey(_confirmStop), findsNothing);
      final mapAfter =
          tester.widget<HeritageTripMap>(find.byType(HeritageTripMap));
      expect(mapAfter.stopPoints, isEmpty);
      expect(
        find.byKey(const ValueKey('driver-journey-safety-support')),
        findsOneWidget,
      );
    }, path: '/driver/trip');
  });

  testWidgets(
      'cancelledByDriver in Arabic uses distinct driver-cancelled title',
      (tester) async {
    final port = JourneyPort()
      ..assign(DriverTripLifecycleStatus.cancelledByDriver);
    await _withJourney(tester, port, (_) async {
      expect(find.text('ألغيتَ الرحلة'), findsOneWidget);
    }, locale: const Locale('ar'), path: '/driver/arrival');
  });

  testWidgets(
      'rider phone dial pill is tappable when expanded and hidden when collapsed',
      (tester) async {
    final port = _PhoneJourneyPort('+962 79 123 4567')
      ..assign(DriverTripLifecycleStatus.driverArriving);
    await _withJourney(tester, port, (_) async {
      final phoneDial = find.byKey(const ValueKey('driver-journey-phone-dial'));
      expect(phoneDial, findsOneWidget);
      expect(find.text('+962 79 123 4567'), findsOneWidget);

      await tester.tap(find.text('Hide details'));
      await _frames(tester);

      expect(phoneDial, findsNothing);
      expect(find.byKey(const ValueKey('driver-journey-call-rider')),
          findsNothing);
    });
  });

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'waiting journey in ${locale.languageCode} ${brightness.name}',
          (tester) async {
        await _withJourney(tester,
            JourneyPort()..assign(DriverTripLifecycleStatus.driverArrived),
            (_) async {
          final ar = locale.languageCode == 'ar';
          final heading =
              find.text(ar ? 'بانتظار الراكب' : 'Waiting for passenger');
          expect(heading, findsOneWidget);
          expect(Directionality.of(tester.element(heading)),
              ar ? TextDirection.rtl : TextDirection.ltr);
          expect(Theme.of(tester.element(heading)).brightness, brightness);
        }, brightness: brightness, locale: locale);
      });
    }
  }
}
