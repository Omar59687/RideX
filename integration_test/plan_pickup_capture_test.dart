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
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/core/repositories/route_repository.dart';
import 'package:ridex/features/booking/presentation/screens/pickup_selection_screen.dart';

class _CaptureSessionController extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(
        const AppUser(
          id: 'rider-pickup-capture',
          name: 'Omar Ahmad',
          email: 'omar@ridex.jo',
          role: RideRole.rider,
          driverApprovalStatus: DriverApprovalStatus.approved,
        ),
      );
}

class _SeededBookingController extends BookingController {
  _SeededBookingController(this._initial);

  final BookingDraft _initial;

  @override
  BookingDraft build() => _initial;
}

class _CaptureLocationRepo implements LocationRepository {
  _CaptureLocationRepo(this._point);

  final LocationPoint _point;

  @override
  Future<CurrentLocationState> inspectCurrentLocation() async {
    return CurrentLocationState(
      status: CurrentLocationStatus.available,
      permission: LocationPermissionStatus.granted,
      point: _point,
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

class _CaptureRouteRepo implements RouteRepository {
  @override
  Future<RouteResult> calculateRoute(RouteRequest request) async {
    return RouteResult(
      request: request,
      geometry: [request.origin, request.destination],
      distanceMeters: 7900,
      durationSeconds: 1260,
    );
  }
}

class _FixedLocaleController extends AppLocaleController {
  _FixedLocaleController(this._locale);

  final Locale _locale;

  @override
  Locale build() => _locale;
}

class _FixedThemeController extends AppearanceThemeModeController {
  _FixedThemeController(this._mode);

  final ThemeMode _mode;

  @override
  ThemeMode build() => _mode;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  var surfaceConverted = false;

  final userGpsPoint = LocationPoint(latitude: 31.9706, longitude: 35.8991);

  BookingDraft overlappingDraft() => BookingDraft(
        pickup: RideLocation(
          point: userGpsPoint,
          label: 'Zaid Ben Thabet Street 32',
          address: 'Shmeisani, Amman',
          source: LocationSelectionSource.gps,
        ),
        destination: MockData.locations[1],
        stops: [MockData.locations[3]],
      );

  BookingDraft separatedDraft() => BookingDraft(
        pickup: RideLocation(
          point: LocationPoint(latitude: 31.9632, longitude: 35.9084),
          label: 'Abdali Boulevard',
          address: 'Al-Abdali, Amman',
          source: LocationSelectionSource.map,
        ),
        destination: MockData.locations[2],
        stops: [MockData.locations[3]],
      );

  Future<void> capturePickupVariant(
    WidgetTester tester, {
    required String name,
    required ThemeMode themeMode,
    required Locale locale,
    required BookingDraft draft,
  }) async {
    final container = ProviderContainer(
      overrides: [
        sessionControllerProvider.overrideWith(_CaptureSessionController.new),
        bookingControllerProvider
            .overrideWith(() => _SeededBookingController(draft)),
        locationRepositoryProvider
            .overrideWithValue(_CaptureLocationRepo(userGpsPoint)),
        routeRepositoryProvider.overrideWithValue(_CaptureRouteRepo()),
        mapConfigurationProvider.overrideWith((ref) async => false),
        appLocaleProvider.overrideWith(() => _FixedLocaleController(locale)),
        appearanceThemeModeProvider
            .overrideWith(() => _FixedThemeController(themeMode)),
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
    router.go('/rider/pickup');
    // Wait for route transition + location + route calculation to settle 100%.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.byType(PickupSelectionScreen), findsOneWidget);

    if (Platform.isAndroid && !surfaceConverted) {
      await binding.convertFlutterSurfaceToImage();
      surfaceConverted = true;
      await tester.pump();
    }
    await binding.takeScreenshot(name);
  }

  testWidgets('capture Pickup Confirmation corrected variants', (tester) async {
    await capturePickupVariant(
      tester,
      name: '05-pickup-confirm-light-en',
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
      draft: overlappingDraft(),
    );
    await capturePickupVariant(
      tester,
      name: '06-pickup-confirm-dark-en',
      themeMode: ThemeMode.dark,
      locale: const Locale('en'),
      draft: overlappingDraft(),
    );
    await capturePickupVariant(
      tester,
      name: '07-pickup-confirm-dark-ar',
      themeMode: ThemeMode.dark,
      locale: const Locale('ar'),
      draft: overlappingDraft(),
    );
    await capturePickupVariant(
      tester,
      name: '08-pickup-confirm-separated-gps',
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
      draft: separatedDraft(),
    );
  });
}
