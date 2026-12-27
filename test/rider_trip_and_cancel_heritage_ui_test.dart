import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/rider_assigned_trip.dart';
import 'package:ridex/core/models/rider_trip_cancellation.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/trip_realtime_providers.dart';
import 'package:ridex/core/repositories/mock_route_repository.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/widgets/heritage_cancellation_sheet.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/fake_trip_rating_repository.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';
import 'package:ridex/features/trips/presentation/screens/canonical_rider_trip_screen.dart';
import 'package:ridex/features/trips/presentation/screens/rider_active_trip_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/fake_rider_trip_tracking_repository.dart';

const _testRider = AppUser(
  id: riderIdFixture,
  name: 'Omar Test',
  email: 'omar@ridex.jo',
  role: RideRole.rider,
);

class _SessionForTest extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(_testRider);
}

class _SeededActiveTripController extends ActiveTripController {
  _SeededActiveTripController(this._trip);

  final MockTrip _trip;

  @override
  MockTrip build() => _trip;
}

class _RecordingTripCancellationRepository
    implements RiderTripCancellationRepository {
  _RecordingTripCancellationRepository({this.onCancel});

  final RiderTripCancellationResult Function(
      String tripId, int version, String reasonCode)? onCancel;
  int cancelCalls = 0;
  String? lastReasonCode;
  int? lastExpectedVersion;

  @override
  Future<RiderTripCancellationResult> cancelTrip({
    required String tripId,
    required int expectedVersion,
    required String reasonCode,
  }) async {
    cancelCalls++;
    lastExpectedVersion = expectedVersion;
    lastReasonCode = reasonCode;
    return onCancel?.call(tripId, expectedVersion, reasonCode) ??
        const RiderTripCancellationUnknown();
  }
}

RiderAssignedTrip _canonicalTrip({
  DriverTripLifecycleStatus status = DriverTripLifecycleStatus.driverArriving,
  String? displayName = 'Yousuf Ahmad',
  double? ratingAverage = 4.9,
  int? ratingCount = 128,
  String plate = '20-12345',
  String color = 'Black',
  String make = 'Toyota',
  String model = 'Camry',
  List<RiderTripPlace>? stops,
  int version = 3,
  bool awaitingCashCollection = false,
}) {
  return RiderAssignedTrip(
    tripId: riderTripIdFixture,
    bookingRequestId: riderBookingIdFixture,
    riderId: riderIdFixture,
    version: version,
    status: status,
    paymentMethod: PaymentMethod.cash,
    pickup: RiderTripPlace(
      point: LocationPoint(latitude: 31.9539, longitude: 35.9106),
      label: 'Rainbow Street',
    ),
    destination: RiderTripPlace(
      point: LocationPoint(latitude: 31.9860, longitude: 35.8620),
      label: 'Abdali Mall',
    ),
    stops: stops ??
        [
          RiderTripPlace(
            point: LocationPoint(latitude: 31.9650, longitude: 35.8950),
            label: '7th Circle',
            sequence: 1,
            reached: false,
          ),
        ],
    routeDistanceMeters: 8400,
    routeDurationSeconds: 900,
    routeGeometryReference: 'test-route',
    originalFareFils: 4250,
    currentFareFils: 4250,
    currency: 'JOD',
    driver: RiderDriverSummary(
      driverId: riderDriverIdFixture,
      displayName: displayName,
      ratingAverage: ratingAverage,
      ratingCount: ratingCount,
    ),
    vehicle: RiderVehicleSummary(
      vehicleId: riderVehicleIdFixture,
      color: color,
      make: make,
      model: model,
      registrationPlate: plate,
      seatCapacity: 4,
    ),
    acceptedAt: DateTime.utc(2026, 12, 26, 0, 10),
    updatedAt: DateTime.utc(2026, 12, 26, 0, 15),
    awaitingCashCollection: awaitingCashCollection,
  );
}

MockTrip _mockTrip({TripStatus status = TripStatus.driverArriving}) {
  return MockTrip(
    id: 'mock-heritage-trip',
    booking: MockData.initialDraft().copyWith(
      pickup: RideLocation(
        point: LocationPoint(latitude: 31.9539, longitude: 35.9106),
        label: 'Hashemite University',
        address: 'Hashemite University Main Gate',
        source: LocationSelectionSource.demo,
      ),
      destination: MockData.locations[1],
      stops: [MockData.locations[3]],
      vehicleType: MockData.vehicleTypes[1],
      estimatedFare: 5.50,
    ),
    status: status,
    driver: const DriverSummary(
      name: 'Yousuf Ahmad',
      rating: 4.9,
      vehicleName: 'Black Toyota Camry',
      plate: '20-12345',
      etaMinutes: 5,
    ),
    finalFare: 5.50,
  );
}

Widget _wrapRouter({
  required ProviderContainer container,
  required GoRouter router,
  ThemeMode themeMode = ThemeMode.light,
  Locale locale = const Locale('en'),
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
    ),
  );
}

Future<void> _setPhoneSurface(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  group('CanonicalRiderTripScreen — Heritage UI & Wave 1 polish', () {
    for (final (themeMode, locale) in [
      (ThemeMode.light, const Locale('en')),
      (ThemeMode.dark, const Locale('ar')),
    ]) {
      testWidgets(
          'renders full driver name, rating pill, Jordanian JO plate, status pill, and 2-color route card (${themeMode.name}, ${locale.languageCode})',
          (tester) async {
        await _setPhoneSurface(tester);
        final isAr = locale.languageCode == 'ar';
        final repo = FakeRiderTripTrackingRepository(trip: _canonicalTrip());
        final container = ProviderContainer(
          overrides: [
            supabaseClientProvider.overrideWithValue(null),
            sessionControllerProvider.overrideWith(_SessionForTest.new),
            riderTripTrackingRepositoryProvider.overrideWithValue(repo),
            riderTripLocationAdapterProvider.overrideWithValue(null),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await repo.close();
        });

        final router = GoRouter(
          initialLocation: '/rider/trip',
          routes: [
            GoRoute(
              path: '/rider/trip',
              builder: (_, __) => const CanonicalRiderTripScreen(
                tripId: riderTripIdFixture,
                bookingRequestId: riderBookingIdFixture,
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          _wrapRouter(
            container: container,
            router: router,
            themeMode: themeMode,
            locale: locale,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        // Full driver name with maxLines >= 2 (no harsh 1-line clipping)
        final driverText = tester.widget<Text>(find.text('Yousuf Ahmad'));
        expect(driverText.maxLines, greaterThanOrEqualTo(2));

        // Gold star rating pill with average and count
        expect(find.text('4.9'), findsOneWidget);
        expect(find.text('(128)'), findsOneWidget);

        // Jordanian-inspired JO plate badge & full vehicle label
        expect(find.text('JO'), findsOneWidget);
        expect(find.text('20-12345'), findsOneWidget);
        expect(find.text('Black Toyota Camry'), findsOneWidget);

        // Live status pill badge
        expect(
          find.text(isAr ? 'السائق في الطريق' : 'Driver on the way'),
          findsOneWidget,
        );

        // Unified 2-color Heritage Route + Stops Card inside the sheet
        expect(find.text('Rainbow Street'), findsWidgets);
        expect(find.text('Abdali Mall'), findsOneWidget);
        expect(find.text(isAr ? '4.25 د.أ' : '4.25 JOD'), findsWidgets);

        // Floating ETA pill present
        expect(
          find.byKey(const ValueKey('canonical-trip-eta-pill')),
          findsOneWidget,
        );
      });
    }

    testWidgets('hides rating pill cleanly when driver ratingAverage is null',
        (tester) async {
      await _setPhoneSurface(tester);
      final repo = FakeRiderTripTrackingRepository(
        trip: _canonicalTrip(
          displayName: null,
          ratingAverage: null,
          ratingCount: null,
        ),
      );
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(null),
          sessionControllerProvider.overrideWith(_SessionForTest.new),
          riderTripTrackingRepositoryProvider.overrideWithValue(repo),
          riderTripLocationAdapterProvider.overrideWithValue(null),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repo.close();
      });

      final router = GoRouter(
        initialLocation: '/rider/trip',
        routes: [
          GoRoute(
            path: '/rider/trip',
            builder: (_, __) => const CanonicalRiderTripScreen(
              tripId: riderTripIdFixture,
              bookingRequestId: riderBookingIdFixture,
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester
          .pumpWidget(_wrapRouter(container: container, router: router));
      await tester.pumpAndSettle();

      expect(find.text('Assigned driver'), findsOneWidget);
      expect(find.byIcon(Icons.star_rounded), findsNothing);
    });

    testWidgets(
        'uses Heritage cancellation sheet with reasons and forwards chosen reason to repository',
        (tester) async {
      await _setPhoneSurface(tester);
      final repo = FakeRiderTripTrackingRepository(
        trip: _canonicalTrip(version: 5),
      );
      final cancels = _RecordingTripCancellationRepository(
        onCancel: (tripId, version, reasonCode) {
          final cancelled = _canonicalTrip(
            status: DriverTripLifecycleStatus.cancelledByRider,
            version: version + 1,
          );
          repo.trip = cancelled;
          return RiderTripCancellationAccepted(cancelled);
        },
      );
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(null),
          sessionControllerProvider.overrideWith(_SessionForTest.new),
          riderTripTrackingRepositoryProvider.overrideWithValue(repo),
          riderTripLocationAdapterProvider.overrideWithValue(null),
          riderTripCancellationRepositoryProvider.overrideWithValue(cancels),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repo.close();
      });

      final router = GoRouter(
        initialLocation: '/rider/trip',
        routes: [
          GoRoute(
            path: '/rider/trip',
            builder: (_, __) => const CanonicalRiderTripScreen(
              tripId: riderTripIdFixture,
              bookingRequestId: riderBookingIdFixture,
            ),
          ),
          GoRoute(
            path: '/rider/home',
            builder: (_, __) => const Scaffold(body: Text('Rider Home')),
          ),
          GoRoute(
            path: '/history/:tripId',
            builder: (_, state) => Scaffold(
              body: Text('Receipt ${state.pathParameters['tripId']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester
          .pumpWidget(_wrapRouter(container: container, router: router));
      await tester.pumpAndSettle();

      // Open Heritage cancellation bottom sheet (scroll below fare summary card)
      final cancelButton = find.byKey(const ValueKey('canonical-trip-cancel'));
      await tester.ensureVisible(cancelButton);
      await tester.pumpAndSettle();
      await tester.tap(cancelButton);
      await tester.pumpAndSettle();

      expect(find.text('Cancel this ride?'), findsOneWidget);
      expect(
        find.text('Your driver will be notified immediately.'),
        findsOneWidget,
      );
      expect(find.text('Keep ride'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('cancellation-reason-Driver took too long')),
        findsOneWidget,
      );

      // Keeping the ride cancels nothing
      await tester.tap(find.text('Keep ride'));
      await tester.pumpAndSettle();
      expect(cancels.cancelCalls, 0);

      // Re-open, select reason, and confirm
      await tester.ensureVisible(cancelButton);
      await tester.pumpAndSettle();
      await tester.tap(cancelButton);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('cancellation-reason-Driver took too long')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel ride').last);
      await tester.pumpAndSettle();

      expect(cancels.cancelCalls, 1);
      expect(cancels.lastExpectedVersion, 5);
      expect(cancels.lastReasonCode, 'Driver took too long');

      // Terminal cancelled view uses HeritageTripEndedView
      expect(find.byType(HeritageTripEndedView), findsOneWidget);
      expect(find.byType(RideXHeritageWordmark), findsOneWidget);
      expect(find.byType(HeritageRouteSummaryCard), findsOneWidget);
      expect(find.text('Ride cancelled'), findsOneWidget);
      expect(find.text('Book a new ride'), findsOneWidget);
      expect(find.text('Trip details and receipt'), findsOneWidget);

      await tester.tap(find.text('Trip details and receipt'));
      await tester.pumpAndSettle();
      expect(find.text('Receipt $riderTripIdFixture'), findsOneWidget);
    });

    testWidgets(
        'driver cancelled terminal state shows empathetic Heritage view',
        (tester) async {
      await _setPhoneSurface(tester);
      final repo = FakeRiderTripTrackingRepository(
        trip: _canonicalTrip(
          status: DriverTripLifecycleStatus.cancelledByDriver,
        ),
      );
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(null),
          sessionControllerProvider.overrideWith(_SessionForTest.new),
          riderTripTrackingRepositoryProvider.overrideWithValue(repo),
          riderTripLocationAdapterProvider.overrideWithValue(null),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repo.close();
      });

      final router = GoRouter(
        initialLocation: '/rider/trip',
        routes: [
          GoRoute(
            path: '/rider/trip',
            builder: (_, __) => const CanonicalRiderTripScreen(
              tripId: riderTripIdFixture,
              bookingRequestId: riderBookingIdFixture,
            ),
          ),
          GoRoute(
            path: '/rider/home',
            builder: (_, __) => const Scaffold(body: Text('Rider Home')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester
          .pumpWidget(_wrapRouter(container: container, router: router));
      await tester.pumpAndSettle();

      expect(find.byType(HeritageTripEndedView), findsOneWidget);
      expect(find.text('Driver cancelled the ride'), findsOneWidget);
      await tester.tap(find.text('Book a new ride'));
      await tester.pumpAndSettle();
      expect(find.text('Rider Home'), findsOneWidget);
    });

    testWidgets(
        'renders Cash Payment Handoff card and Arrived at destination pill when awaitingCashCollection is true',
        (tester) async {
      await _setPhoneSurface(tester);
      final repo = FakeRiderTripTrackingRepository(
        trip: _canonicalTrip(
          status: DriverTripLifecycleStatus.inProgress,
          awaitingCashCollection: true,
        ),
      );
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(null),
          sessionControllerProvider.overrideWith(_SessionForTest.new),
          riderTripTrackingRepositoryProvider.overrideWithValue(repo),
          riderTripLocationAdapterProvider.overrideWithValue(null),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repo.close();
      });

      final router = GoRouter(
        initialLocation: '/rider/trip',
        routes: [
          GoRoute(
            path: '/rider/trip',
            builder: (_, __) => const CanonicalRiderTripScreen(
              tripId: riderTripIdFixture,
              bookingRequestId: riderBookingIdFixture,
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester
          .pumpWidget(_wrapRouter(container: container, router: router));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('canonical-trip-cash-handoff-card')),
        findsOneWidget,
      );
      expect(find.text('Pay your driver'), findsWidgets);
      expect(find.text('Arrived at destination'), findsWidgets);
      expect(
        find.text('Please pay 4.25 JOD in cash to Yousuf Ahmad'),
        findsOneWidget,
      );
      expect(
        find.text('Waiting for driver to confirm cash received…'),
        findsOneWidget,
      );
      expect(find.text('Cash (to driver)'), findsNothing);
    });

    testWidgets(
        'completed rating view disables submit at 0 stars, updates labels, and navigates home on success',
        (tester) async {
      await _setPhoneSurface(tester);
      final repo = FakeRiderTripTrackingRepository(
        trip: _canonicalTrip(status: DriverTripLifecycleStatus.completed),
      );
      final ratingRepo = FakeTripRatingRepository(
        currentRiderId: riderIdFixture,
        completedTrips: const {
          riderTripIdFixture: FakeCompletedTrip(
            riderId: riderIdFixture,
            driverId: riderDriverIdFixture,
          ),
        },
      );
      final ratingController = TripRatingController(repository: ratingRepo);
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(null),
          sessionControllerProvider.overrideWith(_SessionForTest.new),
          riderTripTrackingRepositoryProvider.overrideWithValue(repo),
          riderTripLocationAdapterProvider.overrideWithValue(null),
          p9TripRatingControllerProvider.overrideWithValue(ratingController),
        ],
      );
      addTearDown(() async {
        ratingController.dispose();
        container.dispose();
        await repo.close();
      });

      final router = GoRouter(
        initialLocation: '/rider/trip',
        routes: [
          GoRoute(
            path: '/rider/trip',
            builder: (_, __) => const CanonicalRiderTripScreen(
              tripId: riderTripIdFixture,
              bookingRequestId: riderBookingIdFixture,
            ),
          ),
          GoRoute(
            path: '/rider/home',
            builder: (_, __) => const Scaffold(body: Text('Rider Home')),
          ),
          GoRoute(
            path: '/rider/rating/:tripId',
            builder: (_, __) =>
                const Scaffold(body: Text('Duplicate Rating Screen')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester
          .pumpWidget(_wrapRouter(container: container, router: router));
      await tester.pumpAndSettle();

      // At 0 stars: helpful hint visible and Submit button cleanly disabled
      expect(find.text('Tap a star to rate'), findsOneWidget);
      final disabledBtn = tester.widget<ElevatedButton>(
        find.byKey(const ValueKey('canonical-trip-rate')),
      );
      expect(disabledBtn.onPressed, isNull);
      expect(find.text('Duplicate Rating Screen'), findsNothing);

      // Interactive star rating labels
      await tester.tap(find.byKey(const ValueKey('canonical-rating-star-2')));
      await tester.pumpAndSettle();
      expect(find.text('Fair'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('canonical-rating-star-5')));
      await tester.pumpAndSettle();
      expect(find.text('Excellent!'), findsOneWidget);

      // Submit succeeds, shows Thank you! confirmation, and Back to Home routes to /rider/home
      await tester.tap(find.byKey(const ValueKey('canonical-trip-rate')));
      await tester.pumpAndSettle();
      expect(ratingController.hasSubmitted(riderTripIdFixture), isTrue);
      expect(find.text('Thank you! Your rating has been submitted.'),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('canonical-trip-back-home')));
      await tester.pumpAndSettle();
      expect(find.text('Rider Home'), findsOneWidget);
    });
  });

  group('RiderActiveTripScreen — Heritage UI & Cancellation Flow', () {
    testWidgets(
        'renders live status pill, JO plate, route summary card, and Heritage cancel sheet',
        (tester) async {
      await _setPhoneSurface(tester);
      final container = ProviderContainer(
        overrides: [
          routeRepositoryProvider
              .overrideWithValue(const MockRouteRepository()),
          activeTripControllerProvider.overrideWith(
            () => _SeededActiveTripController(_mockTrip()),
          ),
        ],
      );
      addTearDown(container.dispose);

      final router = GoRouter(
        initialLocation: '/rider/trip',
        routes: [
          GoRoute(
            path: '/rider/trip',
            builder: (_, __) => const RiderActiveTripScreen(),
          ),
          GoRoute(
            path: '/rider/home',
            builder: (_, __) => const Scaffold(body: Text('Rider Home')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester
          .pumpWidget(_wrapRouter(container: container, router: router));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Driver arriving'), findsOneWidget);
      expect(find.text('Yousuf Ahmad'), findsOneWidget);
      expect(find.text('4.9'), findsOneWidget);
      expect(find.text('JO'), findsOneWidget);
      expect(find.text('20-12345'), findsOneWidget);
      expect(find.text('Black Toyota Camry'), findsOneWidget);
      expect(find.byType(HeritageRouteSummaryCard), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cancel-active-trip-button')));
      await tester.pumpAndSettle();

      expect(find.text('Cancel this ride?'), findsOneWidget);
      expect(
        find.text('Your driver will be notified immediately.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('cancellation-reason-Changed my mind')),
        findsOneWidget,
      );

      await tester.tap(find.text('Keep ride'));
      await tester.pumpAndSettle();
      expect(
        container.read(activeTripControllerProvider)?.status,
        TripStatus.driverArriving,
      );

      await tester.tap(find.byKey(const ValueKey('cancel-active-trip-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel ride').last);
      await tester.pumpAndSettle();
      expect(
        container.read(activeTripControllerProvider)?.status,
        TripStatus.cancelledByRider,
      );
      expect(find.text('Rider Home'), findsOneWidget);
    });

    testWidgets('terminal cancelled state renders HeritageTripEndedView',
        (tester) async {
      await _setPhoneSurface(tester);
      final container = ProviderContainer(
        overrides: [
          routeRepositoryProvider
              .overrideWithValue(const MockRouteRepository()),
          activeTripControllerProvider.overrideWith(
            () => _SeededActiveTripController(
              _mockTrip(status: TripStatus.cancelledByDriver),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final router = GoRouter(
        initialLocation: '/rider/trip',
        routes: [
          GoRoute(
            path: '/rider/trip',
            builder: (_, __) => const RiderActiveTripScreen(),
          ),
          GoRoute(
            path: '/rider/home',
            builder: (_, __) => const Scaffold(body: Text('Rider Home')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester
          .pumpWidget(_wrapRouter(container: container, router: router));
      await tester.pumpAndSettle();

      expect(find.byType(HeritageTripEndedView), findsOneWidget);
      expect(find.byType(HeritageRouteSummaryCard), findsOneWidget);
      expect(find.text('Driver cancelled the ride'), findsOneWidget);
      expect(find.text('Book a new ride'), findsOneWidget);
    });
  });
}
