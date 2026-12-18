import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/core/repositories/route_repository.dart';
import 'package:ridex/features/booking/presentation/screens/destination_selection_screen.dart';
import 'package:ridex/features/booking/presentation/screens/fare_estimate_screen.dart';
import 'package:ridex/features/booking/presentation/screens/pickup_selection_screen.dart';
import 'package:ridex/features/booking/presentation/screens/ride_request_searching_screen.dart';
import 'package:ridex/features/booking/presentation/screens/vehicle_type_selection_screen.dart';
import 'package:ridex/features/history/presentation/screens/trip_details_screen.dart';
import 'package:ridex/features/history/presentation/screens/trip_history_screen.dart';
import 'package:ridex/features/notifications/presentation/screens/notifications_screen.dart';
import 'package:ridex/features/p9_rider/fake_rider_profile_help_repository.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_screen.dart';
import 'package:ridex/features/p9_rider/rider_workspace_controller.dart';
import 'package:ridex/features/profile/presentation/screens/rider_profile_screen.dart';
import 'package:ridex/features/ratings/presentation/screens/rating_screen.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';
import 'package:ridex/features/rider_home/presentation/screens/saved_places_screen.dart';
import 'package:ridex/features/settings/presentation/screens/settings_screen.dart';
import 'package:ridex/features/trips/presentation/screens/rider_active_trip_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

class _FixedSessionController extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(
        const AppUser(
          id: 'rider-heritage-demo',
          name: 'Omar Ahmad',
          email: 'omar@ridex.jo',
          role: RideRole.rider,
          driverApprovalStatus: DriverApprovalStatus.approved,
        ),
      );
}

class _FakeLocationRepository implements LocationRepository {
  @override
  Future<CurrentLocationState> inspectCurrentLocation() async {
    return CurrentLocationState(
      status: CurrentLocationStatus.available,
      permission: LocationPermissionStatus.granted,
      point: LocationPoint(latitude: 31.9690, longitude: 35.9106),
    );
  }

  @override
  Future<CurrentLocationState> requestPermissionAndLocate() =>
      inspectCurrentLocation();

  @override
  Future<bool> openAppSettings() async => false;

  @override
  Future<bool> openLocationSettings() async => false;
}

class _FakeRouteRepository implements RouteRepository {
  @override
  Future<RouteResult> calculateRoute(RouteRequest request) async {
    return RouteResult(
      request: request,
      geometry: [
        request.origin,
        request.destination,
      ],
      distanceMeters: 7900,
      durationSeconds: 1260,
    );
  }
}

class _SeededBookingController extends BookingController {
  _SeededBookingController(this._initial);

  final BookingDraft _initial;

  @override
  BookingDraft build() => _initial;
}

class _SeededActiveTripController extends ActiveTripController {
  _SeededActiveTripController(this._initial);

  final MockTrip? _initial;

  @override
  MockTrip? build() => _initial;
}

class _SeededRouteController extends RouteController {
  _SeededRouteController(this._draft);

  final BookingDraft _draft;

  @override
  RouteState build() {
    final request = RouteRequest.fromDraft(_draft);
    if (request == null) return const RouteState();
    return RouteState.ready(
      RouteResult(
        request: request,
        geometry: [request.origin, request.destination],
        distanceMeters: 7900,
        durationSeconds: 1260,
      ),
    );
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  var surfaceConverted = false;

  Future<void> captureScreen(
    WidgetTester tester, {
    required String name,
    required Widget child,
    required ThemeMode themeMode,
    required Locale locale,
    BookingDraft? bookingDraft,
    MockTrip? activeTrip,
  }) async {
    final draft = bookingDraft ??
        BookingDraft(
          pickup: MockData.locations[0],
          destination: MockData.locations[1],
          stops: [MockData.locations[2]],
          vehicleType: MockData.vehicleTypes[1],
          estimatedFare: 3.65,
        );

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (_, __) => child),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        key: ValueKey(name),
        overrides: [
          sessionControllerProvider.overrideWith(_FixedSessionController.new),
          locationRepositoryProvider
              .overrideWithValue(_FakeLocationRepository()),
          routeRepositoryProvider.overrideWithValue(_FakeRouteRepository()),
          routeControllerProvider
              .overrideWith(() => _SeededRouteController(draft)),
          bookingControllerProvider
              .overrideWith(() => _SeededBookingController(draft)),
          riderWorkspaceSessionProvider
              .overrideWithValue('rider-heritage-demo'),
          riderProfileHelpRepositoryProvider.overrideWithValue(
            FakeRiderProfileHelpRepository(
              riders: const [
                AppUser(
                  id: 'rider-heritage-demo',
                  name: 'Omar Ahmad',
                  email: 'omar@ridex.jo',
                  role: RideRole.rider,
                  driverApprovalStatus: DriverApprovalStatus.approved,
                ),
              ],
            ),
          ),
          if (activeTrip != null)
            activeTripControllerProvider
                .overrideWith(() => _SeededActiveTripController(activeTrip)),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.light(locale: locale),
          darkTheme: AppTheme.dark(locale: locale),
          themeMode: themeMode,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    if (Platform.isAndroid && !surfaceConverted) {
      await binding.convertFlutterSurfaceToImage();
      surfaceConverted = true;
      await tester.pump();
    }
    await binding.takeScreenshot(name);
  }

  testWidgets('capture Phase 2A Heritage Rider screens', (tester) async {
    final variants = [
      (prefix: 'light_en', theme: ThemeMode.light, locale: const Locale('en')),
      (prefix: 'dark_ar', theme: ThemeMode.dark, locale: const Locale('ar')),
    ];

    for (final v in variants) {
      await captureScreen(
        tester,
        name: '${v.prefix}_10_rider_home',
        child: const RiderHomeScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_11_plan_your_ride',
        child: const DestinationSelectionScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_12_pickup_confirmation',
        child: const PickupSelectionScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_13_route_vehicle',
        child: const VehicleTypeSelectionScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_13b_fare_estimate',
        child: const FareEstimateScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_14_driver_matching',
        child: const RideRequestSearchingScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      final sampleDraft = BookingDraft(
        pickup: MockData.locations[0],
        destination: MockData.locations[1],
        stops: [MockData.locations[2]],
        vehicleType: MockData.vehicleTypes[1],
        estimatedFare: 3.65,
      );
      final arrivalTrip = MockTrip(
        id: 'trip-heritage-1',
        booking: sampleDraft,
        driver: MockData.driver,
        status: TripStatus.driverArriving,
        finalFare: 3.65,
        occurredAt: DateTime(2026, 12, 18, 10, 24),
      );
      final activeTrip = arrivalTrip.copyWith(status: TripStatus.inProgress);
      await captureScreen(
        tester,
        name: '${v.prefix}_15_driver_arrival',
        child: const RiderActiveTripScreen(),
        themeMode: v.theme,
        locale: v.locale,
        activeTrip: arrivalTrip,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_16_active_trip',
        child: const RiderActiveTripScreen(),
        themeMode: v.theme,
        locale: v.locale,
        activeTrip: activeTrip,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_17_trip_completion',
        child: const RatingScreen(),
        themeMode: v.theme,
        locale: v.locale,
        activeTrip: activeTrip.copyWith(status: TripStatus.completed),
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_18_trip_details',
        child: TripDetailsScreen(tripId: MockData.history().first.id),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_19_activity',
        child: const TripHistoryScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_20_saved_places',
        child: const SavedPlacesScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_21_notifications',
        child: const NotificationsScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_22_account',
        child: const RiderProfileScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_23_settings',
        child: const SettingsScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_24_help_support',
        child: const RiderProfileHelpScreen(),
        themeMode: v.theme,
        locale: v.locale,
      );
    }
  });
}
