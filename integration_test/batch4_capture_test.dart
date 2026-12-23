import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/core/repositories/mock_route_repository.dart';
import 'package:ridex/features/ratings/presentation/screens/rating_screen.dart';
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
    destination: MockData.locations[1], // Abdali Mall
    stops: [MockData.locations[3]], // 7th Circle
    vehicleType: MockData.vehicleTypes[1], // Standard
    estimatedFare: 3.65,
  );
  return MockTrip(
    id: 'batch4-trip',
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

ProviderContainer _seedContainer(
  MockTrip trip, {
  LocationPoint? riderGpsPoint,
}) {
  return ProviderContainer(
    overrides: [
      routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
      activeTripControllerProvider.overrideWith(
        () => _SeededActiveTripController(trip),
      ),
      locationRepositoryProvider.overrideWithValue(
        _FixedLocationRepository(
          riderGpsPoint ?? LocationPoint(latitude: 31.9539, longitude: 35.9106),
        ),
      ),
    ],
  );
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

  testWidgets('capture Batch 4 corrected Heritage Trip Lifecycle screens',
      (tester) async {
    await binding.convertFlutterSurfaceToImage();

    Future<void> snap(
      Widget screen,
      String name, {
      required TripStatus status,
      required int etaMinutes,
      required ThemeMode themeMode,
      required Locale locale,
      LocationPoint? riderGpsPoint,
    }) async {
      final trip = _buildTrip(
        status: status,
        etaMinutes: etaMinutes,
        isArabic: locale.languageCode == 'ar',
      );
      final container = _seedContainer(trip, riderGpsPoint: riderGpsPoint);
      await tester.pumpWidget(
        _buildApp(
          container,
          screen,
          themeMode: themeMode,
          locale: locale,
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      await binding.takeScreenshot(name);
      container.dispose();
    }

    // 1. Driver Arrival (Light EN, Dark EN, Dark AR)
    await snap(
      RiderActiveTripScreen(
        driverLocationOverride:
            LocationPoint(latitude: 31.9612, longitude: 35.9218),
        driverHeadingOverride: -142,
      ),
      'batch4-da-light-en',
      status: TripStatus.driverArriving,
      etaMinutes: 4,
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );
    await snap(
      RiderActiveTripScreen(
        driverLocationOverride:
            LocationPoint(latitude: 31.9612, longitude: 35.9218),
        driverHeadingOverride: -142,
      ),
      'batch4-da-dark-en',
      status: TripStatus.driverArriving,
      etaMinutes: 4,
      themeMode: ThemeMode.dark,
      locale: const Locale('en'),
    );
    await snap(
      RiderActiveTripScreen(
        driverLocationOverride:
            LocationPoint(latitude: 31.9612, longitude: 35.9218),
        driverHeadingOverride: -142,
      ),
      'batch4-da-dark-ar',
      status: TripStatus.driverArriving,
      etaMinutes: 4,
      themeMode: ThemeMode.dark,
      locale: const Locale('ar'),
    );

    // Additional tracking state: driver car + independently separated rider GPS marker
    await snap(
      RiderActiveTripScreen(
        driverLocationOverride:
            LocationPoint(latitude: 31.9612, longitude: 35.9218),
        driverHeadingOverride: -142,
      ),
      'batch4-da-separated-gps',
      status: TripStatus.driverArriving,
      etaMinutes: 4,
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
      riderGpsPoint: LocationPoint(latitude: 31.9562, longitude: 35.9138),
    );

    // 2. Active Trip (Light EN, Dark EN, Dark AR)
    await snap(
      RiderActiveTripScreen(
        driverLocationOverride:
            LocationPoint(latitude: 31.9554, longitude: 35.9122),
        driverHeadingOverride: -35,
      ),
      'batch4-at-light-en',
      status: TripStatus.inProgress,
      etaMinutes: 14,
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );
    await snap(
      RiderActiveTripScreen(
        driverLocationOverride:
            LocationPoint(latitude: 31.9554, longitude: 35.9122),
        driverHeadingOverride: -35,
      ),
      'batch4-at-dark-en',
      status: TripStatus.inProgress,
      etaMinutes: 14,
      themeMode: ThemeMode.dark,
      locale: const Locale('en'),
    );
    await snap(
      RiderActiveTripScreen(
        driverLocationOverride:
            LocationPoint(latitude: 31.9554, longitude: 35.9122),
        driverHeadingOverride: -35,
      ),
      'batch4-at-dark-ar',
      status: TripStatus.inProgress,
      etaMinutes: 14,
      themeMode: ThemeMode.dark,
      locale: const Locale('ar'),
    );

    // 3. Trip Completion & Rating â€” Option C (Light EN, Dark EN, Dark AR + Selected State)
    await snap(
      const RatingScreen(),
      'batch4-tc-light-en',
      status: TripStatus.completed,
      etaMinutes: 0,
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );
    await snap(
      const RatingScreen(),
      'batch4-tc-dark-en',
      status: TripStatus.completed,
      etaMinutes: 0,
      themeMode: ThemeMode.dark,
      locale: const Locale('en'),
    );
    await snap(
      const RatingScreen(),
      'batch4-tc-dark-ar',
      status: TripStatus.completed,
      etaMinutes: 0,
      themeMode: ThemeMode.dark,
      locale: const Locale('ar'),
    );
    await snap(
      const RatingScreen(
        key: ValueKey('rating-selected-state'),
        initialRating: 5,
        initialTags: {'professional', 'clean_car'},
      ),
      'batch4-tc-selected',
      status: TripStatus.completed,
      etaMinutes: 0,
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );
  });
}
