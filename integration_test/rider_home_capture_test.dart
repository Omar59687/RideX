import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/app.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/models/app_notification.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';

class _CaptureSessionController extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(
        const AppUser(
          id: 'rider-capture-demo',
          name: 'Omar Ahmad',
          email: 'omar@ridex.jo',
          role: RideRole.rider,
          driverApprovalStatus: DriverApprovalStatus.approved,
        ),
      );
}

class _CaptureNotificationsController extends NotificationsController {
  @override
  List<AppNotification> build() => const [
        AppNotification(
          id: 'n-capture-1',
          title: 'RideX ready',
          body: 'Nearby drivers are available.',
          timeLabel: 'Now',
          isRead: false,
        ),
      ];
}

class _CaptureBookingController extends BookingController {
  @override
  BookingDraft build() => BookingDraft(
        pickup: RideLocation(
          point: LocationPoint(latitude: 31.9706, longitude: 35.8991),
          label: 'Zaid Ben Thabet Street 32',
          address: 'Zaid Ben Thabet Street 32, Shmeisani, Amman',
          source: LocationSelectionSource.gps,
        ),
      );
}

class _CaptureLocationRepository implements LocationRepository {
  @override
  Future<CurrentLocationState> inspectCurrentLocation() async {
    return CurrentLocationState(
      status: CurrentLocationStatus.available,
      permission: LocationPermissionStatus.granted,
      point: LocationPoint(latitude: 31.9706, longitude: 35.8991),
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

  Future<void> captureVariant(
    WidgetTester tester, {
    required String name,
    required ThemeMode themeMode,
    required Locale locale,
    bool expandMap = false,
  }) async {
    final container = ProviderContainer(
      overrides: [
        sessionControllerProvider.overrideWith(_CaptureSessionController.new),
        notificationsControllerProvider
            .overrideWith(_CaptureNotificationsController.new),
        bookingControllerProvider.overrideWith(_CaptureBookingController.new),
        locationRepositoryProvider
            .overrideWithValue(_CaptureLocationRepository()),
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
    router.go('/rider/home');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(RiderHomeScreen).hitTestable().evaluate().isNotEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();

    if (expandMap) {
      final expandBtn = find.byKey(const ValueKey('rider-home-expand-map'));
      await tester.ensureVisible(expandBtn);
      await tester.tap(expandBtn);
      await tester.pumpAndSettle();
    }

    if (Platform.isAndroid && !surfaceConverted) {
      await binding.convertFlutterSurfaceToImage();
      surfaceConverted = true;
      await tester.pump();
    }
    await binding.takeScreenshot(name);
  }

  testWidgets('capture Rider Home Everyday Option A variants', (tester) async {
    await captureVariant(
      tester,
      name: '01-rider-home-light-en',
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
    );
    await captureVariant(
      tester,
      name: '02-rider-home-dark-en',
      themeMode: ThemeMode.dark,
      locale: const Locale('en'),
    );
    await captureVariant(
      tester,
      name: '03-rider-home-dark-ar',
      themeMode: ThemeMode.dark,
      locale: const Locale('ar'),
    );
    await captureVariant(
      tester,
      name: '04-rider-home-expanded-map',
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
      expandMap: true,
    );
  });
}
