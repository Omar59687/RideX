import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/mocks/mock_repositories.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/core/repositories/mock_place_repository.dart';
import 'package:ridex/core/repositories/mock_route_repository.dart';
import 'package:ridex/features/booking/presentation/screens/pickup_selection_screen.dart';
import 'package:ridex/features/ratings/presentation/screens/rating_screen.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';
import 'package:ridex/features/trips/presentation/screens/rider_active_trip_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

class _FixedLocationRepository implements LocationRepository {
  _FixedLocationRepository(this._point);

  final LocationPoint _point;

  CurrentLocationState get _state => CurrentLocationState(
        status: CurrentLocationStatus.available,
        permission: LocationPermissionStatus.granted,
        point: _point,
      );

  @override
  @override
  Future<CurrentLocationState> inspectCurrentLocation() async => _state;

  @override
  Future<CurrentLocationState> requestPermissionAndLocate() async => _state;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;
}

class _SeededActiveTripController extends ActiveTripController {
  _SeededActiveTripController(this._trip);

  final MockTrip _trip;

  @override
  MockTrip build() => _trip;
}

MockTrip _buildTrip({
  required TripStatus status,
  required int etaMinutes,
  required bool isArabic,
}) {
  final booking = MockData.initialDraft().copyWith(
    pickup: RideLocation(
      point: LocationPoint(latitude: 31.9539, longitude: 35.9106),
      label: isArabic ? 'Ø´Ø§Ø±Ø¹ Ø²ÙŠØ¯ Ø¨Ù† Ø«Ø§Ø¨Øª' : 'Zaid Ben Thabet St',
      address: isArabic
          ? 'Ø´Ø§Ø±Ø¹ Ø²ÙŠØ¯ Ø¨Ù† Ø«Ø§Ø¨Øª Ù£Ù¢'
          : 'Zaid Ben Thabet Street 32',
      source: LocationSelectionSource.demo,
    ),
    destination: MockData.locations[1],
    stops: [MockData.locations[3]],
    vehicleType: MockData.vehicleTypes[1],
    estimatedFare: 3.65,
  );
  return MockTrip(
    id: 'hq-trip',
    booking: booking,
    status: status,
    driver: DriverSummary(
      name: isArabic ? 'Ø£Ø­Ù…Ø¯ Ø®.' : 'Ahmad K.',
      rating: 4.9,
      vehicleName: isArabic
          ? 'ØªÙˆÙŠÙˆØªØ§ Ø¨Ø±ÙŠÙˆØ³ Â· ÙØ¶ÙŠ'
          : 'Toyota Prius Â· Silver',
      plate: '12-34567',
      etaMinutes: etaMinutes,
    ),
    finalFare: 3.65,
  );
}

ProviderContainer _seedContainer({
  MockTrip? trip,
  LocationPoint? gpsPoint,
}) {
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
      bookingRepositoryProvider.overrideWith((ref) => MockBookingRepository()),
      placeRepositoryProvider.overrideWith((ref) => MockPlaceRepository()),
      routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
      tripsRepositoryProvider.overrideWith((ref) => MockTripsRepository()),
      if (trip != null)
        activeTripControllerProvider.overrideWith(
          () => _SeededActiveTripController(trip),
        ),
      locationRepositoryProvider.overrideWithValue(
        _FixedLocationRepository(
          gpsPoint ?? LocationPoint(latitude: 31.9539, longitude: 35.9106),
        ),
      ),
    ],
  );
  final booking = container.read(bookingControllerProvider.notifier);
  booking.setPickup(
    RideLocation(
      point: LocationPoint(latitude: 31.9539, longitude: 35.9106),
      label: 'Rainbow Street',
      address: 'Jabal Amman, Amman, Jordan',
      source: LocationSelectionSource.demo,
    ),
  );
  booking.setDestination(MockData.locations[1]);
  return container;
}

Widget _buildApp(
  ProviderContainer container,
  Widget home, {
  required ThemeMode themeMode,
  required Locale locale,
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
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
      home: home,
    ),
  );
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capture native-resolution Heritage screenshots', (tester) async {
    await binding.convertFlutterSurfaceToImage();

    Future<void> snap(
      Widget screen,
      String name, {
      MockTrip? trip,
      LocationPoint? gpsPoint,
      required ThemeMode themeMode,
      required Locale locale,
    }) async {
      final container = _seedContainer(trip: trip, gpsPoint: gpsPoint);
      await tester.pumpWidget(
        _buildApp(container, screen, themeMode: themeMode, locale: locale),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      await binding.takeScreenshot(name);
      container.dispose();
    }

    // 1. Driver Arrival (Light EN & Dark AR)
    await snap(
      RiderActiveTripScreen(
        key: const ValueKey('hq-da-light-en'),
        driverLocationOverride:
            LocationPoint(latitude: 31.9612, longitude: 35.9218),
        driverHeadingOverride: -142,
      ),
      'hq-da-light-en',
      trip: _buildTrip(
        status: TripStatus.driverArriving,
        etaMinutes: 4,
        isArabic: false,
      ),
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );
    await snap(
      RiderActiveTripScreen(
        key: const ValueKey('hq-da-dark-ar'),
        driverLocationOverride:
            LocationPoint(latitude: 31.9612, longitude: 35.9218),
        driverHeadingOverride: -142,
      ),
      'hq-da-dark-ar',
      trip: _buildTrip(
        status: TripStatus.driverArriving,
        etaMinutes: 4,
        isArabic: true,
      ),
      themeMode: ThemeMode.dark,
      locale: const Locale('ar'),
    );

    // 2. Active Trip (Light EN)
    await snap(
      RiderActiveTripScreen(
        key: const ValueKey('hq-at-light-en'),
        driverLocationOverride:
            LocationPoint(latitude: 31.9554, longitude: 35.9122),
        driverHeadingOverride: -35,
      ),
      'hq-at-light-en',
      trip: _buildTrip(
        status: TripStatus.inProgress,
        etaMinutes: 14,
        isArabic: false,
      ),
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );

    // 3. Pickup Confirmation (Light EN)
    await snap(
      const PickupSelectionScreen(key: ValueKey('hq-pickup-light-en')),
      'hq-pickup-light-en',
      gpsPoint: LocationPoint(latitude: 31.9562, longitude: 35.9135),
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );

    // 4. Rider Home (Light EN)
    await snap(
      const RiderHomeScreen(key: ValueKey('hq-home-light-en')),
      'hq-home-light-en',
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );

    // 5. Trip Completion & Rating (Light EN, Selected, Dark AR)
    await snap(
      const RatingScreen(key: ValueKey('hq-tc-light-en')),
      'hq-tc-light-en',
      trip: _buildTrip(
        status: TripStatus.completed,
        etaMinutes: 0,
        isArabic: false,
      ),
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );
    await snap(
      const RatingScreen(
        key: ValueKey('hq-tc-selected'),
        initialRating: 5,
        initialTags: {'professional', 'clean_car'},
      ),
      'hq-tc-selected',
      trip: _buildTrip(
        status: TripStatus.completed,
        etaMinutes: 0,
        isArabic: false,
      ),
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );
    await snap(
      const RatingScreen(key: ValueKey('hq-tc-dark-ar')),
      'hq-tc-dark-ar',
      trip: _buildTrip(
        status: TripStatus.completed,
        etaMinutes: 0,
        isArabic: true,
      ),
      themeMode: ThemeMode.dark,
      locale: const Locale('ar'),
    );
  });
}
