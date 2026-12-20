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
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/core/repositories/mock_route_repository.dart';
import 'package:ridex/features/booking/presentation/screens/fare_estimate_screen.dart';
import 'package:ridex/features/booking/presentation/screens/ride_request_searching_screen.dart';
import 'package:ridex/features/booking/presentation/screens/vehicle_type_selection_screen.dart';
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
  Future<CurrentLocationState> inspectCurrentLocation() async => _state;

  @override
  Future<CurrentLocationState> getCurrentLocation() async => _state;

  @override
  Future<CurrentLocationState> requestPermissionAndLocate() async => _state;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;
}

ProviderContainer _seedContainer({bool includeStop = true}) {
  final pickup = RideLocation(
    point: LocationPoint(latitude: 31.9539, longitude: 35.9106),
    label: 'Rainbow Street',
    address: 'Jabal Amman, Amman, Jordan',
    source: LocationSelectionSource.demo,
    providerName: 'demo',
    providerPlaceReference: 'demo-rainbow-street',
  );
  final dest = MockData.locations[1]; // Abdali Mall
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
      bookingRepositoryProvider.overrideWith((ref) => MockBookingRepository()),
      routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
      tripsRepositoryProvider.overrideWith((ref) => MockTripsRepository()),
      locationRepositoryProvider.overrideWithValue(
        _FixedLocationRepository(
          LocationPoint(latitude: 31.9548, longitude: 35.9092),
        ),
      ),
    ],
  );
  final booking = container.read(bookingControllerProvider.notifier);
  booking.setPickup(pickup);
  booking.setDestination(dest);
  if (includeStop) {
    booking.addStop(MockData.locations[3]); // 7th Circle
  }
  booking.setVehicleType(MockData.vehicleTypes[1]); // Standard
  container.read(routeControllerProvider);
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

  testWidgets('capture Batch 3 Heritage screens', (tester) async {
    await binding.convertFlutterSurfaceToImage();

    Future<void> snap(
      Widget screen,
      String name, {
      required ThemeMode themeMode,
      required Locale locale,
      bool infiniteAnimation = false,
      bool seedTrip = false,
    }) async {
      final container = _seedContainer(includeStop: true);
      if (seedTrip) {
        await container.read(bookingControllerProvider.notifier).estimateFare();
      }
      await tester.pumpWidget(
        _buildApp(
          container,
          screen,
          themeMode: themeMode,
          locale: locale,
        ),
      );
      if (infiniteAnimation) {
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 500));
      } else {
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
      }
      await binding.takeScreenshot(name);
      container.dispose();
    }

    // 1. Route & Vehicle Selection (Light EN, Dark EN, Dark AR)
    await snap(
      const VehicleTypeSelectionScreen(),
      'batch3-rv-light-en',
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );
    await snap(
      const VehicleTypeSelectionScreen(),
      'batch3-rv-dark-en',
      themeMode: ThemeMode.dark,
      locale: const Locale('en'),
    );
    await snap(
      const VehicleTypeSelectionScreen(),
      'batch3-rv-dark-ar',
      themeMode: ThemeMode.dark,
      locale: const Locale('ar'),
    );

    // 2. Fare Estimate (Light EN, Dark EN, Dark AR)
    await snap(
      const FareEstimateScreen(),
      'batch3-fare-light-en',
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );
    await snap(
      const FareEstimateScreen(),
      'batch3-fare-dark-en',
      themeMode: ThemeMode.dark,
      locale: const Locale('en'),
    );
    await snap(
      const FareEstimateScreen(),
      'batch3-fare-dark-ar',
      themeMode: ThemeMode.dark,
      locale: const Locale('ar'),
    );

    // 3. Driver Matching (Light EN, Dark EN, Dark AR)
    await snap(
      const RideRequestSearchingScreen(),
      'batch3-dm-light-en',
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
      infiniteAnimation: true,
      seedTrip: true,
    );
    await snap(
      const RideRequestSearchingScreen(),
      'batch3-dm-dark-en',
      themeMode: ThemeMode.dark,
      locale: const Locale('en'),
      infiniteAnimation: true,
      seedTrip: true,
    );
    await snap(
      const RideRequestSearchingScreen(),
      'batch3-dm-dark-ar',
      themeMode: ThemeMode.dark,
      locale: const Locale('ar'),
      infiniteAnimation: true,
      seedTrip: true,
    );
  });
}
