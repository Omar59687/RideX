import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/app.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/app_notification.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/core/repositories/profile_repository.dart';
import 'package:ridex/core/repositories/route_repository.dart';
import 'package:ridex/features/booking/presentation/screens/destination_selection_screen.dart';
import 'package:ridex/features/booking/presentation/screens/fare_estimate_screen.dart';
import 'package:ridex/features/booking/presentation/screens/pickup_selection_screen.dart';
import 'package:ridex/features/booking/presentation/screens/ride_request_searching_screen.dart';
import 'package:ridex/features/booking/presentation/screens/vehicle_type_selection_screen.dart';
import 'package:ridex/features/history/presentation/screens/rider_history_runtime_screens.dart';
import 'package:ridex/features/history/data/rider_history_summary_repository.dart';
import 'package:ridex/features/history/presentation/providers/rider_history_summary_provider.dart';
import 'package:ridex/features/notifications/presentation/screens/notifications_screen.dart';
import 'package:ridex/features/p9_rider/fake_rider_profile_help_repository.dart';
import 'package:ridex/features/p9_rider/rider_workspace_controller.dart';
import 'package:ridex/features/p9_backend/p9_rider_profile_help_route.dart';
import 'package:ridex/features/profile/presentation/screens/rider_profile_screen.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';
import 'package:ridex/features/rider_home/presentation/screens/saved_places_screen.dart';
import 'package:ridex/features/ratings/presentation/screens/rating_screen.dart';
import 'package:ridex/features/settings/presentation/screens/settings_screen.dart';
import 'package:ridex/features/trips/presentation/screens/rider_active_trip_screen.dart';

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

class _FixedLocaleController extends AppLocaleController {
  _FixedLocaleController(this.locale);

  final Locale locale;

  @override
  Locale build() => locale;
}

class _FixedAppearanceController extends AppearanceThemeModeController {
  _FixedAppearanceController(this.mode);

  final ThemeMode mode;

  @override
  ThemeMode build() => mode;
}

class _CaptureProfileRepository implements ProfileRepository {
  static const user = AppUser(
    id: 'rider-heritage-demo',
    name: 'Omar Ahmad',
    email: 'omar@ridex.jo',
    role: RideRole.rider,
    driverApprovalStatus: DriverApprovalStatus.approved,
  );

  @override
  Future<AppUser> getProfile(String userId) async => user;

  @override
  Future<AppUser> getCurrentProfile() async => user;
}

class _CaptureNotificationsController extends NotificationsController {
  @override
  List<AppNotification> build() => const [
        AppNotification(
          id: 'visual-ride-complete-1',
          title: 'Your ride is complete',
          body: 'Your trip to Abdali Mall has ended. View your receipt.',
          timeLabel: 'Just now',
        ),
        AppNotification(
          id: 'visual-ride-complete-2',
          title: 'Your ride is complete',
          body: 'Your trip to Abdali Mall has ended. View your receipt.',
          timeLabel: '10 min ago',
        ),
        AppNotification(
          id: 'visual-welcome',
          title: 'Welcome to RideX',
          body: 'Your next journey starts here.',
          timeLabel: '2 hours ago',
        ),
        AppNotification(
          id: 'visual-new-sign-in',
          title: 'New sign-in',
          body: 'Your account was accessed from a new device.',
          timeLabel: 'Yesterday',
          isRead: true,
        ),
        AppNotification(
          id: 'visual-trip-cancelled',
          title: 'Trip cancelled',
          body: 'Your ride to Mecca Mall was cancelled.',
          timeLabel: 'Yesterday',
          isRead: true,
        ),
      ];
}

class _CaptureHistoryReader implements RiderHistorySummaryReader {
  static const completedTripId = '00000000-0000-4000-8000-000000000001';
  static const cancelledTripId = '00000000-0000-4000-8000-000000000002';

  static final _rows = [
    RiderHistorySummary(
      tripId: completedTripId,
      version: 1,
      status: DriverTripLifecycleStatus.completed,
      createdAt: DateTime(2026, 12, 18, 10, 24),
      paymentId: null,
      paymentVersion: null,
      paymentMethod: PaymentMethod.cash,
      pickupLabel: 'Zaid Ben Thabet Street 32',
      destinationLabel: 'Abdali Mall',
    ),
    RiderHistorySummary(
      tripId: cancelledTripId,
      version: 1,
      status: DriverTripLifecycleStatus.cancelledByRider,
      createdAt: DateTime(2026, 12, 17, 16, 30),
      paymentId: null,
      paymentVersion: null,
      paymentMethod: PaymentMethod.cash,
      pickupLabel: 'Zaid Ben Thabet Street 32',
      destinationLabel: '7th Circle',
    ),
  ];

  @override
  Future<RiderHistorySummaryPage> readPage({
    int limit = 20,
    RiderHistorySummaryCursor? cursor,
  }) async =>
      RiderHistorySummaryPage(rows: _rows);

  @override
  Future<RiderHistorySummary?> readExactTrip(String tripId) async {
    for (final row in _rows) {
      if (row.tripId == tripId) return row;
    }
    return null;
  }
}

BookingDraft _prototypeRouteDraft() => BookingDraft(
      pickup: RideLocation(
        point: LocationPoint(latitude: 31.9706, longitude: 35.8991),
        label: 'Zaid Ben Thabet Street 32',
        address: 'Zaid Ben Thabet Street 32, Shmeisani, Amman',
        source: LocationSelectionSource.demo,
        providerName: 'demo',
        providerPlaceReference: 'heritage-zaid-ben-thabet-32',
      ),
      destination: MockData.locations[1],
      stops: [MockData.locations[3]],
      vehicleType: MockData.vehicleTypes[1],
      distanceKm: 7.9,
      etaMinutes: 21,
      estimatedFare: 3.65,
    );

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  var surfaceConverted = false;

  Future<void> captureScreen(
    WidgetTester tester, {
    required String name,
    required String route,
    required Type expectedScreen,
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

    final container = ProviderContainer(
      overrides: [
        sessionControllerProvider.overrideWith(_FixedSessionController.new),
        locationRepositoryProvider.overrideWithValue(_FakeLocationRepository()),
        routeRepositoryProvider.overrideWithValue(_FakeRouteRepository()),
        profileRepositoryProvider
            .overrideWithValue(_CaptureProfileRepository()),
        notificationsControllerProvider
            .overrideWith(_CaptureNotificationsController.new),
        riderHistorySummaryRepositoryProvider
            .overrideWithValue(_CaptureHistoryReader()),
        routeControllerProvider
            .overrideWith(() => _SeededRouteController(draft)),
        bookingControllerProvider
            .overrideWith(() => _SeededBookingController(draft)),
        riderWorkspaceSessionProvider.overrideWithValue('rider-heritage-demo'),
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
        appLocaleProvider.overrideWith(() => _FixedLocaleController(locale)),
        appearanceThemeModeProvider
            .overrideWith(() => _FixedAppearanceController(themeMode)),
        if (activeTrip != null)
          activeTripControllerProvider
              .overrideWith(() => _SeededActiveTripController(activeTrip)),
      ],
    );
    final router = container.read(appRouterProvider);
    addTearDown(() {
      router.dispose();
      container.dispose();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        key: ValueKey(name),
        container: container,
        child: const RideXApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    router.go(route);
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      final targetVisible =
          find.byType(expectedScreen).hitTestable().evaluate().isNotEmpty;
      final homeVisible =
          find.byType(RiderHomeScreen).hitTestable().evaluate().isNotEmpty;
      if (targetVisible && (route == '/rider/home' || !homeVisible)) break;
    }
    final resolvedPath = router.state.uri.path;
    final expectedIsVisible =
        find.byType(expectedScreen).hitTestable().evaluate().isNotEmpty;
    final riderHomeIsVisible =
        find.byType(RiderHomeScreen).hitTestable().evaluate().isNotEmpty;
    if (resolvedPath != route ||
        !expectedIsVisible ||
        (route != '/rider/home' && riderHomeIsVisible)) {
      throw StateError(
        'Capture $name requested $route ($expectedScreen), but production '
        'route was $resolvedPath and the expected screen was not mounted.',
      );
    }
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
        route: '/rider/home',
        expectedScreen: RiderHomeScreen,
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_11_plan_your_ride',
        route: '/rider/destination',
        expectedScreen: DestinationSelectionScreen,
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_12_pickup_confirmation',
        route: '/rider/pickup',
        expectedScreen: PickupSelectionScreen,
        themeMode: v.theme,
        locale: v.locale,
        bookingDraft: _prototypeRouteDraft(),
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_13_route_vehicle',
        route: '/rider/vehicle',
        expectedScreen: VehicleTypeSelectionScreen,
        themeMode: v.theme,
        locale: v.locale,
        bookingDraft: _prototypeRouteDraft(),
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_13b_fare_estimate',
        route: '/rider/fare',
        expectedScreen: FareEstimateScreen,
        themeMode: v.theme,
        locale: v.locale,
        bookingDraft: _prototypeRouteDraft(),
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_14_driver_matching',
        route: '/rider/searching',
        expectedScreen: RideRequestSearchingScreen,
        themeMode: v.theme,
        locale: v.locale,
        bookingDraft: _prototypeRouteDraft(),
      );
      final sampleDraft = _prototypeRouteDraft();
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
        route: '/rider/trip',
        expectedScreen: RiderActiveTripScreen,
        themeMode: v.theme,
        locale: v.locale,
        activeTrip: arrivalTrip,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_16_active_trip',
        route: '/rider/trip',
        expectedScreen: RiderActiveTripScreen,
        themeMode: v.theme,
        locale: v.locale,
        activeTrip: activeTrip,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_17_trip_completion',
        route: '/rider/rating',
        expectedScreen: RatingScreen,
        themeMode: v.theme,
        locale: v.locale,
        activeTrip: activeTrip.copyWith(status: TripStatus.completed),
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_18_trip_details',
        route: '/history/${_CaptureHistoryReader.completedTripId}',
        expectedScreen: RiderCanonicalHistoryDetailScreen,
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_19_activity',
        route: '/history',
        expectedScreen: RiderCanonicalHistoryScreen,
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_20_saved_places',
        route: '/rider/saved-places',
        expectedScreen: SavedPlacesScreen,
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_21_notifications',
        route: '/notifications',
        expectedScreen: NotificationsScreen,
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_22_account',
        route: '/rider/profile',
        expectedScreen: RiderProfileScreen,
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_23_settings',
        route: '/settings',
        expectedScreen: SettingsScreen,
        themeMode: v.theme,
        locale: v.locale,
      );
      await captureScreen(
        tester,
        name: '${v.prefix}_24_help_support',
        route: '/rider/profile-help',
        expectedScreen: P9RiderProfileHelpRoute,
        themeMode: v.theme,
        locale: v.locale,
      );
    }
  });
}
