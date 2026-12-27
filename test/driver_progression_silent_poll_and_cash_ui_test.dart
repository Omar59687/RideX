import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/features/driver_finance/driver_heritage_cash_screen.dart';
import 'package:ridex/features/driver_flow/application/canonical_driver_progression.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_trip_journey_provider.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/driver_finance_fixture.dart';
import 'helpers/driver_journey_fixture.dart';
import 'helpers/fake_canonical_driver_port.dart' as fixture;

class _CollectingCashFixture extends DriverFinanceFixture {
  @override
  DriverTripHistoryTrip trip(String id, {bool cancelled = false}) {
    final created = driverFinanceNow.subtract(const Duration(minutes: 25));
    return DriverTripHistoryTrip(
      tripId: id,
      driverId: fixture.driverId,
      version: 3,
      status: DriverTripLifecycleStatus.inProgress,
      createdAt: created,
      updatedAt: created.add(const Duration(minutes: 20)),
      pickup: DriverFinanceFixture.pickup,
      destination: DriverFinanceFixture.destination,
      stops: const [
        DriverTripHistoryStop(
          sequence: 1,
          location: DriverHistoryLocation(
            latitude: 31.955,
            longitude: 35.915,
            label: 'First Circle',
          ),
        ),
      ],
      cashFareFils: 5200,
    );
  }

  @override
  Future<DriverCashReceipt?> readCashReceipt(String tripId) async => null;
}

void main() {
  group('CanonicalDriverProgression silent polling', () {
    late fixture.FakeCanonicalDriverPort port;
    late CanonicalDriverRepository repository;
    late CanonicalDriverProgression progression;
    late List<(String, int, DriverTripLifecycleStatus, String)> requests;

    setUp(() {
      requests = [];
      port = fixture.FakeCanonicalDriverPort()..accept();
      repository = CanonicalDriverRepository(port);
      progression = CanonicalDriverProgression(
        repository: repository,
        driverId: fixture.driverId,
        vehicleId: fixture.vehicleId,
        isCurrent: () => true,
        readVehicle: () async => {
          'id': fixture.vehicleId,
          'driver_id': fixture.driverId,
          'is_active': true,
        },
        dispatch: (trip, status, key) async {
          requests.add((trip.id, trip.version, status, key));
          port.trip = {
            ...port.trip!,
            'status': status.backendValue,
            'version': trip.version + 1,
          };
        },
      );
    });

    tearDown(() {
      progression.dispose();
      repository.dispose();
    });

    test(
        'silent refresh never sets busy, never hides cancel/advance, and skips unchanged notifications',
        () async {
      await progression.refresh();
      expect(progression.busy, isFalse);
      expect(progression.canAdvance, isTrue);
      expect(progression.canCancel, isTrue);

      var notifications = 0;
      progression.addListener(() => notifications++);

      final started = Completer<void>();
      final release = Completer<void>();
      port.beforeRead = (name) async {
        if (name == 'trip' && !started.isCompleted) {
          started.complete();
          await release.future;
        }
      };

      final poll = progression.refresh(silent: true);
      await started.future;

      expect(progression.busy, isFalse);
      expect(progression.canAdvance, isTrue);
      expect(progression.canCancel, isTrue);
      expect(notifications, 0);

      release.complete();
      await poll;

      expect(progression.busy, isFalse);
      expect(progression.canAdvance, isTrue);
      expect(progression.canCancel, isTrue);
      expect(notifications, 0);
    });

    test('silent refresh notifies when trip version or stop state changes',
        () async {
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
        ],
      };
      await progression.refresh();

      var notifications = 0;
      progression.addListener(() => notifications++);

      port.trip = {
        ...port.trip!,
        'version': 2,
        'trip_stops': [
          {
            'sequence': 1,
            'label': 'First Circle',
            'location': {'latitude': 31.9535, 'longitude': 35.9219},
            'reached_at': '2026-12-18T12:00:00Z',
            'reached_by': fixture.driverId,
          },
        ],
      };

      await progression.refresh(silent: true);
      expect(notifications, 1);
      expect(progression.trip?.version, 2);
      expect(progression.trip?.stops.single.reached, isTrue);
    });

    test('advance() during an in-flight silent poll supersedes it cleanly',
        () async {
      await progression.refresh();
      expect(progression.trip?.status, DriverTripLifecycleStatus.accepted);
      expect(progression.trip?.version, 1);

      final pollPaused = Completer<void>();
      final releasePoll = Completer<void>();
      var pausedOnce = false;
      port.beforeRead = (name) async {
        if (name == 'trip' && !pausedOnce) {
          pausedOnce = true;
          pollPaused.complete();
          await releasePoll.future;
        }
      };

      final stalePoll = progression.refresh(silent: true);
      await pollPaused.future;

      // User taps primary button while the silent poll is still paused in flight.
      expect(progression.canAdvance, isTrue);
      expect(progression.busy, isFalse);
      await progression.advance();

      expect(requests, hasLength(1));
      expect(requests.single.$3, DriverTripLifecycleStatus.driverArriving);
      expect(
          progression.trip?.status, DriverTripLifecycleStatus.driverArriving);
      expect(progression.trip?.version, 2);

      // Releasing the stale silent poll must NOT overwrite the newer state.
      releasePoll.complete();
      await stalePoll;

      expect(
          progression.trip?.status, DriverTripLifecycleStatus.driverArriving);
      expect(progression.trip?.version, 2);
      expect(progression.busy, isFalse);
      expect(progression.unverified, isFalse);
    });
  });

  testWidgets(
      'DriverTripJourney periodic 5s poll runs silently without flashing busy or clearing details',
      (tester) async {
    final port = JourneyPort()
      ..assign(DriverTripLifecycleStatus.driverArriving);
    final repository = CanonicalDriverRepository(port);
    final progression = CanonicalDriverProgression(
      repository: repository,
      driverId: fixture.driverId,
      isCurrent: () => true,
      dispatch: port.advanceCashTrip,
      readAssignedVehicle: port.readJourneyVehicle,
    );
    final journey = DriverTripJourney(
      progression: progression,
      port: port,
      release: repository.dispose,
    );
    try {
      // Let initial microtask refresh + details load complete.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(journey.checked, isTrue);
      final initialDetails = journey.details;
      expect(initialDetails, isNotNull);

      final busyObservations = <bool>[];
      progression.addListener(() => busyObservations.add(progression.busy));

      final readPaused = Completer<void>();
      final releaseRead = Completer<void>();
      port.beforeRead = (name) async {
        if (name == 'trip' && !readPaused.isCompleted) {
          readPaused.complete();
          await releaseRead.future;
        }
      };

      // Trigger the 5-second periodic poll.
      await tester.pump(const Duration(seconds: 5));
      await readPaused.future;
      expect(progression.busy, isFalse);
      expect(progression.canAdvance, isTrue);
      expect(progression.canCancel, isTrue);
      expect(journey.details, same(initialDetails));

      releaseRead.complete();
      await tester.pump(const Duration(milliseconds: 50));
      expect(busyObservations, isEmpty);
      expect(journey.details, same(initialDetails));
    } finally {
      journey.dispose();
    }
  });

  group('DriverHeritageCashScreen Heritage UI', () {
    for (final locale in [const Locale('en'), const Locale('ar')]) {
      for (final brightness in Brightness.values) {
        testWidgets(
          'renders collecting cash state cleanly (${locale.languageCode} ${brightness.name})',
          (tester) async {
            final cashFixture = _CollectingCashFixture();
            final container =
                ProviderContainer(overrides: cashFixture.overrides());
            addTearDown(container.dispose);

            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  locale: locale,
                  theme: brightness == Brightness.dark
                      ? AppTheme.dark(locale: locale)
                      : AppTheme.light(locale: locale),
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  home: const DriverHeritageCashScreen(
                    tripId: driverFinanceCompletedId,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final ar = locale.languageCode == 'ar';
            expect(
              find.text(ar ? 'إتمام رحلة الدفع النقدي' : 'Complete cash trip'),
              findsOneWidget,
            );
            expect(find.text(ar ? 'دفع نقدي' : 'Cash payment'), findsOneWidget);
            expect(find.text('Rainbow Street'), findsOneWidget);
            expect(find.text('First Circle'), findsOneWidget);
            expect(find.text('Abdali Mall'), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );

        testWidgets(
          'renders completed state cleanly (${locale.languageCode} ${brightness.name})',
          (tester) async {
            final doneFixture = DriverFinanceFixture();
            final container =
                ProviderContainer(overrides: doneFixture.overrides());
            addTearDown(container.dispose);

            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  locale: locale,
                  theme: brightness == Brightness.dark
                      ? AppTheme.dark(locale: locale)
                      : AppTheme.light(locale: locale),
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  home: const DriverHeritageCashScreen(
                    tripId: driverFinanceCompletedId,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final ar = locale.languageCode == 'ar';
            expect(
              find.text(ar ? 'اكتملت الرحلة' : 'Trip completed'),
              findsOneWidget,
            );
            expect(find.textContaining('RX-5200'), findsOneWidget);
            expect(
                find.text(ar ? 'صفحة السائق' : 'Driver Home'), findsOneWidget);
            expect(find.text(ar ? 'الأرباح' : 'Earnings'), findsOneWidget);
            expect(find.text(ar ? 'النشاط' : 'Activity'), findsOneWidget);
            expect(find.text(ar ? 'التقييمات' : 'Ratings'), findsOneWidget);
            expect(
              find.text(
                  ar ? 'الإبلاغ عن مشكلة في الدفع' : 'Report a payment issue'),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}
