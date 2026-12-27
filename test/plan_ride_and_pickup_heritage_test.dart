import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/core/repositories/mock_place_repository.dart';
import 'package:ridex/core/repositories/route_repository.dart';
import 'package:ridex/features/booking/presentation/screens/destination_selection_screen.dart';
import 'package:ridex/features/booking/presentation/screens/pickup_selection_screen.dart';
import 'package:ridex/features/booking/presentation/widgets/heritage_pickup_map.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

class _TestBookingController extends BookingController {
  _TestBookingController(this._initial);

  final BookingDraft _initial;

  @override
  BookingDraft build() => _initial;
}

class _TestLocationRepo implements LocationRepository {
  _TestLocationRepo(this._state);

  final CurrentLocationState _state;
  int refreshCalls = 0;

  @override
  Future<CurrentLocationState> inspectCurrentLocation() async {
    refreshCalls++;
    return _state;
  }

  @override
  Future<CurrentLocationState> requestPermissionAndLocate() =>
      inspectCurrentLocation();

  @override
  Future<bool> openAppSettings() async => false;

  @override
  Future<bool> openLocationSettings() async => false;
}

class _TestRouteRepo implements RouteRepository {
  @override
  Future<RouteResult> calculateRoute(RouteRequest request) async {
    return RouteResult(
      request: request,
      geometry: [request.origin, request.destination],
      distanceMeters: 6400,
      durationSeconds: 900,
    );
  }
}

Widget _buildHarness({
  required String initialLocation,
  required List<Override> overrides,
  required List<String> navigated,
  ThemeMode themeMode = ThemeMode.light,
  Locale locale = const Locale('en'),
}) {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/rider/destination',
        builder: (_, __) => const DestinationSelectionScreen(),
      ),
      GoRoute(
        path: '/rider/pickup',
        builder: (_, __) {
          navigated.add('/rider/pickup');
          return const PickupSelectionScreen();
        },
      ),
      GoRoute(
        path: '/rider/vehicle',
        builder: (_, __) {
          navigated.add('/rider/vehicle');
          return const Scaffold(body: Text('ROUTE:/rider/vehicle'));
        },
      ),
    ],
  );

  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      locale: locale,
      themeMode: themeMode,
      theme: AppTheme.light(locale: locale),
      darkTheme: AppTheme.dark(locale: locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  );
}

void main() {
  testWidgets(
      'Plan Your Ride supports destination-first flow, stops reorder/remove, map picker, and Continue',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigated = <String>[];
    final locRepo = _TestLocationRepo(
      CurrentLocationState(
        status: CurrentLocationStatus.available,
        permission: LocationPermissionStatus.granted,
        point: MockData.locations[0].point,
      ),
    );

    await tester.pumpWidget(
      _buildHarness(
        initialLocation: '/rider/destination',
        navigated: navigated,
        overrides: [
          bookingControllerProvider.overrideWith(
            () => _TestBookingController(const BookingDraft()),
          ),
          locationRepositoryProvider.overrideWithValue(locRepo),
          placeRepositoryProvider.overrideWithValue(MockPlaceRepository()),
          routeRepositoryProvider.overrideWithValue(_TestRouteRepo()),
          mapConfigurationProvider.overrideWith((ref) async => false),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // Destination-first: no pickup field on Plan Your Ride.
    expect(find.text('Plan your ride'), findsOneWidget);
    expect(find.text('Where to?'), findsWidgets);
    expect(find.text('Pickup location'), findsNothing);
    expect(find.text('Add a stop'), findsOneWidget);

    // Selecting a destination via shortcut stays on Plan Your Ride.
    await tester.tap(find.byKey(const ValueKey('journey-place-work')));
    await tester.pumpAndSettle();
    expect(find.byType(DestinationSelectionScreen), findsOneWidget);

    // Add 2 intermediate stops, reorder them, and remove one.
    await tester.tap(find.byKey(const ValueKey('journey-add-stop-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('journey-place-home')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('journey-stop-row-0')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('journey-add-stop-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Queen Alia Airport'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('journey-stop-row-1')), findsOneWidget);

    // Reorder stop 0 down.
    await tester.tap(find.byKey(const ValueKey('journey-stop-down-0')));
    await tester.pumpAndSettle();
    // Remove stop 1.
    await tester.tap(find.byKey(const ValueKey('journey-stop-remove-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('journey-stop-row-1')), findsNothing);

    // Open and close Choose on map overlay.
    await tester.ensureVisible(
      find.byKey(const ValueKey('destination-choose-on-map')),
    );
    await tester.tap(find.byKey(const ValueKey('destination-choose-on-map')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('destination-map-picker-overlay')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Close map'));
    await tester.pumpAndSettle();

    // Continue navigates to Pickup Confirmation preserving destination & stops.
    await tester.tap(find.byKey(const ValueKey('plan-ride-continue')));
    await tester.pumpAndSettle();
    expect(navigated.last, '/rider/pickup');
    expect(find.byType(PickupSelectionScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Pickup Confirmation renders map-first layout, GPS recenter, search, and Confirm pickup',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigated = <String>[];
    final locRepo = _TestLocationRepo(
      CurrentLocationState(
        status: CurrentLocationStatus.available,
        permission: LocationPermissionStatus.granted,
        point: MockData.locations[0].point,
      ),
    );

    await tester.pumpWidget(
      _buildHarness(
        initialLocation: '/rider/pickup',
        navigated: navigated,
        overrides: [
          bookingControllerProvider.overrideWith(
            () => _TestBookingController(
              BookingDraft(
                pickup: MockData.locations[0],
                destination: MockData.locations[1],
                stops: [MockData.locations[3]],
              ),
            ),
          ),
          locationRepositoryProvider.overrideWithValue(locRepo),
          placeRepositoryProvider.overrideWithValue(MockPlaceRepository()),
          routeRepositoryProvider.overrideWithValue(_TestRouteRepo()),
          mapConfigurationProvider.overrideWith((ref) async => false),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pickup location'), findsOneWidget);
    expect(find.text('Confirm pickup'), findsOneWidget);
    expect(find.byKey(const ValueKey('pickup-zoom-in')), findsNothing);
    expect(find.byKey(const ValueKey('pickup-zoom-out')), findsNothing);
    expect(find.byKey(const ValueKey('pickup-back-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('pickup-gps-recenter')), findsOneWidget);

    // GPS recenter triggers location refresh.
    final before = locRepo.refreshCalls;
    await tester.tap(find.byKey(const ValueKey('pickup-gps-recenter')));
    await tester.pumpAndSettle();
    expect(locRepo.refreshCalls, greaterThan(before));

    // Confirm pickup navigates to /rider/vehicle.
    await tester.tap(find.byKey(const ValueKey('pickup-confirm-button')));
    await tester.pumpAndSettle();
    expect(find.text('ROUTE:/rider/vehicle'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Plan Your Ride and Pickup Confirmation render cleanly in Dark AR RTL',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigated = <String>[];
    final locRepo = _TestLocationRepo(
      CurrentLocationState(
        status: CurrentLocationStatus.available,
        permission: LocationPermissionStatus.granted,
        point: MockData.locations[0].point,
      ),
    );
    await tester.pumpWidget(
      _buildHarness(
        initialLocation: '/rider/destination',
        themeMode: ThemeMode.dark,
        locale: const Locale('ar'),
        navigated: navigated,
        overrides: [
          bookingControllerProvider.overrideWith(
            () => _TestBookingController(
              BookingDraft(
                pickup: MockData.locations[0],
                destination: MockData.locations[1],
                stops: [MockData.locations[3]],
              ),
            ),
          ),
          locationRepositoryProvider.overrideWithValue(locRepo),
          placeRepositoryProvider.overrideWithValue(MockPlaceRepository()),
          routeRepositoryProvider.overrideWithValue(_TestRouteRepo()),
          mapConfigurationProvider.overrideWith((ref) async => false),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('خطط لرحلتك'), findsOneWidget);
    expect(find.text('إلى أين؟'), findsWidgets);
    expect(find.text('متابعة'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('plan-ride-continue')));
    await tester.pumpAndSettle();
    expect(find.text('موقع الانطلاق'), findsOneWidget);
    expect(find.text('تأكيد موقع الانطلاق'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Pickup Confirmation separates real GPS location from pickup and never fabricates unavailable GPS',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final gpsPoint = LocationPoint(latitude: 31.9706, longitude: 35.8991);
    final pickupLoc = MockData.locations[0]; // distinct from gpsPoint
    final navigated = <String>[];

    await tester.pumpWidget(
      _buildHarness(
        initialLocation: '/rider/pickup',
        navigated: navigated,
        overrides: [
          bookingControllerProvider.overrideWith(
            () => _TestBookingController(
              BookingDraft(
                pickup: pickupLoc,
                destination: MockData.locations[1],
              ),
            ),
          ),
          locationRepositoryProvider.overrideWithValue(
            _TestLocationRepo(
              CurrentLocationState(
                status: CurrentLocationStatus.available,
                permission: LocationPermissionStatus.granted,
                point: gpsPoint,
              ),
            ),
          ),
          placeRepositoryProvider.overrideWithValue(MockPlaceRepository()),
          routeRepositoryProvider.overrideWithValue(_TestRouteRepo()),
          mapConfigurationProvider.overrideWith((ref) async => false),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final mapWidget =
        tester.widget<HeritagePickupMap>(find.byType(HeritagePickupMap));
    expect(mapWidget.currentLocation, equals(gpsPoint));
    expect(mapWidget.pickupPoint, equals(pickupLoc.point));
    expect(mapWidget.currentLocation, isNot(equals(mapWidget.pickupPoint)));

    // Denied / unavailable GPS must pass null (never fabricate coordinates).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(
      _buildHarness(
        initialLocation: '/rider/pickup',
        navigated: <String>[],
        overrides: [
          bookingControllerProvider.overrideWith(
            () => _TestBookingController(
              BookingDraft(
                pickup: pickupLoc,
                destination: MockData.locations[1],
              ),
            ),
          ),
          locationRepositoryProvider.overrideWithValue(
            _TestLocationRepo(
              const CurrentLocationState(
                status: CurrentLocationStatus.unavailable,
                permission: LocationPermissionStatus.denied,
              ),
            ),
          ),
          placeRepositoryProvider.overrideWithValue(MockPlaceRepository()),
          routeRepositoryProvider.overrideWithValue(_TestRouteRepo()),
          mapConfigurationProvider.overrideWith((ref) async => false),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final deniedMap =
        tester.widget<HeritagePickupMap>(find.byType(HeritagePickupMap));
    expect(deniedMap.currentLocation, isNull);
    expect(deniedMap.pickupPoint, equals(pickupLoc.point));
    expect(tester.takeException(), isNull);
  });
}
