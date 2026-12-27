import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/rider_assigned_trip.dart';
import 'package:ridex/core/models/rider_trip_tracking_event.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/trip_realtime_providers.dart';
import 'package:ridex/core/repositories/route_repository.dart';
import 'package:ridex/features/trips/presentation/screens/canonical_rider_trip_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/fake_rider_trip_tracking_repository.dart';

class _TestSessionController extends SessionController {
  @override
  SessionState build() => const SessionState(
        status: SessionStatus.authenticated,
        user: AppUser(
          id: riderIdFixture,
          name: 'Test Rider',
          email: 'rider@ridex.test',
          role: RideRole.rider,
        ),
      );
}

class _ControllableRouteRepository implements RouteRepository {
  final List<({RouteRequest request, Completer<RouteResult> completer})>
      pending = [];

  RouteResult resultWithDuration(RouteRequest request, int seconds) =>
      RouteResult(
        request: request,
        distanceMeters: 2500,
        durationSeconds: seconds,
        geometry: [
          LocationPoint(latitude: 31.9539, longitude: 35.9106),
          LocationPoint(latitude: 31.9700, longitude: 35.9300),
        ],
      );

  @override
  Future<RouteResult> calculateRoute(RouteRequest request) {
    final completer = Completer<RouteResult>();
    pending.add((request: request, completer: completer));
    return completer.future;
  }
}

RiderAssignedTrip _inProgressTripWithStops({
  required int version,
  required bool stop1Reached,
  required bool stop2Reached,
  int routeDurationSeconds = 420,
}) {
  return riderAssignedTripFixture(
    version: version,
    status: DriverTripLifecycleStatus.inProgress,
    routeDurationSeconds: routeDurationSeconds,
    stops: [
      RiderTripPlace(
        point: LocationPoint(latitude: 31.9590, longitude: 35.9160),
        label: 'Abdali Mall',
        sequence: 1,
        reached: stop1Reached,
      ),
      RiderTripPlace(
        point: LocationPoint(latitude: 31.9640, longitude: 35.9220),
        label: 'Shmeisani',
        sequence: 2,
        reached: stop2Reached,
      ),
    ],
  );
}

void main() {
  testWidgets(
    'remaining stops badge counts down and reaching a stop clears stale live ETA',
    (tester) async {
      final now = DateTime.utc(2026, 12, 27, 18);
      final repository = FakeRiderTripTrackingRepository(
        trip: _inProgressTripWithStops(
          version: 3,
          stop1Reached: false,
          stop2Reached: false,
          routeDurationSeconds: 420, // 7 min booked fallback
        ),
        clock: () => now,
      );
      addTearDown(repository.close);
      final routeRepo = _ControllableRouteRepository();

      final container = ProviderContainer(
        overrides: [
          sessionControllerProvider.overrideWith(_TestSessionController.new),
          riderTripTrackingRepositoryProvider.overrideWithValue(repository),
          riderTripLocationAdapterProvider.overrideWithValue(null),
          routeRepositoryProvider.overrideWithValue(routeRepo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(locale: const Locale('en')),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CanonicalRiderTripScreen(
              tripId: riderTripIdFixture,
              bookingRequestId: riderBookingIdFixture,
              clock: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initial state: 2 unreached stops -> +2, booked fallback 7 min until route resolves.
      expect(find.text('Test destination · +2'), findsOneWidget);
      expect(find.text('7 min'), findsOneWidget);
      expect(routeRepo.pending.length, 1);

      // Complete initial live route with 14 min ETA.
      routeRepo.pending.first.completer.complete(
        routeRepo.resultWithDuration(routeRepo.pending.first.request, 14 * 60),
      );
      await tester.pumpAndSettle();
      expect(find.text('14 min'), findsOneWidget);

      // Mark stop 1 reached; new route request is still in flight.
      repository.trip = _inProgressTripWithStops(
        version: 4,
        stop1Reached: true,
        stop2Reached: false,
        routeDurationSeconds: 420,
      );
      repository.emit(
        RiderTripStatusChanged(
          tripId: riderTripIdFixture,
          tripVersion: 4,
          eventSequence: 1,
          status: DriverTripLifecycleStatus.inProgress,
          occurredAt: now.add(const Duration(seconds: 5)),
        ),
      );
      await tester.pumpAndSettle();

      // Subtitle ticks down to +1 and stale 14 min ETA clears to 7 min fallback.
      expect(find.text('Test destination · +1'), findsOneWidget);
      expect(find.text('14 min'), findsNothing);
      expect(find.text('7 min'), findsOneWidget);
      expect(routeRepo.pending.length, 2);

      // Complete recalculated route with 9 min ETA.
      routeRepo.pending[1].completer.complete(
        routeRepo.resultWithDuration(routeRepo.pending[1].request, 9 * 60),
      );
      await tester.pumpAndSettle();
      expect(find.text('9 min'), findsOneWidget);

      // Mark stop 2 reached -> badge disappears cleanly and stale 9 min ETA clears.
      repository.trip = _inProgressTripWithStops(
        version: 5,
        stop1Reached: true,
        stop2Reached: true,
        routeDurationSeconds: 420,
      );
      repository.emit(
        RiderTripStatusChanged(
          tripId: riderTripIdFixture,
          tripVersion: 5,
          eventSequence: 2,
          status: DriverTripLifecycleStatus.inProgress,
          occurredAt: now.add(const Duration(seconds: 10)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Test destination'), findsNWidgets(2));
      expect(find.text('Test destination · +2'), findsNothing);
      expect(find.text('Test destination · +1'), findsNothing);
      expect(find.text('9 min'), findsNothing);
      expect(find.text('7 min'), findsOneWidget);
    },
  );
}
