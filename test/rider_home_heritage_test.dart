import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/app_notification.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';

class _TestSessionController extends SessionController {
  _TestSessionController(this._user);

  final AppUser _user;

  @override
  SessionState build() => SessionState.fromUser(_user);
}

class _LoadedEmptySavedPlacesController extends SavedPlacesController {
  @override
  SavedPlacesState build() => const SavedPlacesState(loaded: true);
}

class _TestNotificationsController extends NotificationsController {
  _TestNotificationsController(this._items);

  final List<AppNotification> _items;

  @override
  List<AppNotification> build() => _items;
}

class _TestBookingController extends BookingController {
  _TestBookingController(this._initial);

  final BookingDraft _initial;

  @override
  BookingDraft build() => _initial;
}

class _CountingLocationRepository implements LocationRepository {
  int inspectCount = 0;

  @override
  Future<CurrentLocationState> inspectCurrentLocation() async {
    inspectCount++;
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

Widget _buildRouterHarness({
  required List<Override> overrides,
  required List<String> navigatedPaths,
  ThemeMode themeMode = ThemeMode.light,
  Locale locale = const Locale('en'),
}) {
  final router = GoRouter(
    initialLocation: '/rider/home',
    routes: [
      GoRoute(
        path: '/rider/home',
        builder: (_, __) => const RiderHomeScreen(),
      ),
      for (final path in const [
        '/notifications',
        '/rider/pickup',
        '/rider/destination',
        '/history',
        '/rider/saved-places',
        '/rider/profile',
      ])
        GoRoute(
          path: path,
          builder: (_, __) {
            navigatedPaths.add(path);
            return Scaffold(body: Text('ROUTE:$path'));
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
      'Rider Home renders approved Everyday Option A sections and supports all interactions',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final locationRepo = _CountingLocationRepository();
    final navigated = <String>[];
    final overrides = <Override>[
      sessionControllerProvider.overrideWith(
        () => _TestSessionController(
          const AppUser(
            id: 'u1',
            name: 'Omar Ahmad',
            email: 'omar@ridex.jo',
            role: RideRole.rider,
          ),
        ),
      ),
      notificationsControllerProvider.overrideWith(
        () => _TestNotificationsController(
          [
            const AppNotification(
              id: 'n1',
              title: 'Driver nearby',
              body: 'Arriving soon',
              timeLabel: '2m ago',
              isRead: false,
            ),
          ],
        ),
      ),
      bookingControllerProvider.overrideWith(
        () => _TestBookingController(
          BookingDraft(
            pickup: RideLocation(
              point: LocationPoint(latitude: 31.9706, longitude: 35.8991),
              label: 'Zaid Ben Thabet Street 32',
              address: 'Zaid Ben Thabet Street 32, Shmeisani, Amman',
              source: LocationSelectionSource.gps,
            ),
          ),
        ),
      ),
      locationRepositoryProvider.overrideWithValue(locationRepo),
      mapConfigurationProvider.overrideWith((ref) async => false),
    ];

    await tester.pumpWidget(
      _buildRouterHarness(overrides: overrides, navigatedPaths: navigated),
    );
    await tester.pumpAndSettle();

    // Dynamic greeting, current location, Where to?, Your places, Recent, Around you, Bottom nav.
    expect(find.text('Good morning, Omar'), findsOneWidget);
    expect(find.text('Zaid Ben Thabet Street 32'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('Where to?'), findsOneWidget);
    expect(find.text('Your places'), findsOneWidget);
    expect(find.text('Home'), findsWidgets);
    expect(find.text('Work'), findsOneWidget);
    expect(find.text('Recent destinations'), findsOneWidget);
    expect(find.text('See all'), findsOneWidget);
    expect(find.text('Around you'), findsOneWidget);
    expect(find.text('Expand map'), findsOneWidget);
    expect(find.text('Your area'), findsOneWidget);
    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('Account'), findsOneWidget);

    // No extra unapproved QuickAccessCard buttons.
    expect(find.byKey(const ValueKey('rider-canonical-payment-entry')),
        findsNothing);

    // Expand and collapse map overlay.
    await tester
        .ensureVisible(find.byKey(const ValueKey('rider-home-expand-map')));
    await tester.tap(find.byKey(const ValueKey('rider-home-expand-map')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rider-home-expanded-map-overlay')),
        findsOneWidget);
    expect(find.text('Set pickup here'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rider-home-map-collapse')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rider-home-expanded-map-overlay')),
        findsNothing);

    // GPS recenter button triggers location refresh.
    final beforeRecenter = locationRepo.inspectCount;
    await tester
        .ensureVisible(find.byKey(const ValueKey('rider-home-recenter-map')));
    await tester.tap(find.byKey(const ValueKey('rider-home-recenter-map')));
    await tester.pumpAndSettle();
    expect(locationRepo.inspectCount, greaterThan(beforeRecenter));

    // Notifications button navigates to /notifications.
    await tester
        .ensureVisible(find.byKey(const ValueKey('rider-home-notifications')));
    await tester.tap(find.byKey(const ValueKey('rider-home-notifications')));
    await tester.pumpAndSettle();
    expect(navigated.last, '/notifications');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Rider Home supports Dark Arabic RTL without layout exceptions',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigated = <String>[];
    await tester.pumpWidget(
      _buildRouterHarness(
        themeMode: ThemeMode.dark,
        locale: const Locale('ar'),
        navigatedPaths: navigated,
        overrides: [
          sessionControllerProvider.overrideWith(
            () => _TestSessionController(
              const AppUser(
                id: 'u1',
                name: 'Omar Ahmad',
                email: 'omar@ridex.jo',
                role: RideRole.rider,
              ),
            ),
          ),
          bookingControllerProvider.overrideWith(
            () => _TestBookingController(
              BookingDraft(pickup: MockData.locations.first),
            ),
          ),
          savedPlacesControllerProvider
              .overrideWith(_LoadedEmptySavedPlacesController.new),
          mapConfigurationProvider.overrideWith((ref) async => false),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('إلى أين؟'), findsOneWidget);
    expect(find.text('أماكنك'), findsOneWidget);
    expect(find.text('الوجهات الأخيرة'), findsOneWidget);
    expect(find.text('من حولك'), findsOneWidget);
    expect(find.text('توسيع الخريطة'), findsOneWidget);
    if (EnvConfig.hasBackendConfig) {
      expect(find.text('العبدلي مول'), findsNothing);
      expect(find.text('الجامعة الهاشمية'), findsNothing);
    } else {
      expect(find.text('المنزل'), findsOneWidget);
      expect(find.text('العمل'), findsOneWidget);
      expect(find.text('مطار الملكة علياء'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Arabic Rider Home preserves real non-demo addresses verbatim',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigated = <String>[];
    await tester.pumpWidget(
      _buildRouterHarness(
        themeMode: ThemeMode.dark,
        locale: const Locale('ar'),
        navigatedPaths: navigated,
        overrides: [
          sessionControllerProvider.overrideWith(
            () => _TestSessionController(
              const AppUser(
                id: 'u1',
                name: 'Omar Ahmad',
                email: 'omar@ridex.jo',
                role: RideRole.rider,
              ),
            ),
          ),
          bookingControllerProvider.overrideWith(
            () => _TestBookingController(
              BookingDraft(
                pickup: RideLocation(
                  point: LocationPoint(latitude: 31.9706, longitude: 35.8991),
                  label: 'Zaid Ben Thabet Street 32',
                  address: 'Zaid Ben Thabet Street 32, Shmeisani, Amman',
                  source: LocationSelectionSource.gps,
                ),
              ),
            ),
          ),
          mapConfigurationProvider.overrideWith((ref) async => false),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Zaid Ben Thabet Street 32'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Rider Home has no overflow at 320px width and 2x text scale',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() {
      tester.binding.setSurfaceSize(null);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    final navigated = <String>[];
    await tester.pumpWidget(
      _buildRouterHarness(
        navigatedPaths: navigated,
        overrides: [
          sessionControllerProvider.overrideWith(
            () => _TestSessionController(
              const AppUser(
                id: 'u1',
                name: 'Omar Ahmad',
                email: 'omar@ridex.jo',
                role: RideRole.rider,
              ),
            ),
          ),
          bookingControllerProvider.overrideWith(
            () => _TestBookingController(
              BookingDraft(pickup: MockData.locations.first),
            ),
          ),
          mapConfigurationProvider.overrideWith((ref) async => false),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
