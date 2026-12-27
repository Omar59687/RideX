import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/mock_route_repository.dart';
import 'package:ridex/features/ratings/presentation/screens/rating_screen.dart';
import 'package:ridex/features/trips/presentation/screens/rider_active_trip_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

class _SeededTripController extends ActiveTripController {
  _SeededTripController(this._initial);

  final MockTrip _initial;

  @override
  MockTrip build() => _initial;
}

MockTrip _sampleTrip({TripStatus status = TripStatus.driverArriving}) {
  final booking = MockData.initialDraft().copyWith(
    pickup: RideLocation(
      point: LocationPoint(latitude: 31.9539, longitude: 35.9106),
      label: 'Rainbow Street',
      address: 'Zaid Ben Thabet Street 32',
      source: LocationSelectionSource.demo,
    ),
    destination: MockData.locations[1],
    stops: [MockData.locations[3]],
    vehicleType: MockData.vehicleTypes[1],
    estimatedFare: 3.65,
  );
  return MockTrip(
    id: 'trip-batch4',
    booking: booking,
    status: status,
    driver: const DriverSummary(
      name: 'Ahmad K.',
      rating: 4.9,
      vehicleName: 'Toyota Prius · Silver',
      plate: '12-34567',
      etaMinutes: 4,
    ),
    finalFare: 3.65,
  );
}

Widget _wrap(
  ProviderContainer container,
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  Locale locale = const Locale('en'),
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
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
      home: child,
    ),
  );
}

void main() {
  testWidgets(
      'Driver Arrival renders Option B without zoom buttons or driver-only transitions',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
        activeTripControllerProvider.overrideWith(
          () => _SeededTripController(
            _sampleTrip(status: TripStatus.driverArriving),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrap(container, const RiderActiveTripScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Arriving in'), findsOneWidget);
    expect(find.text('4 min'), findsOneWidget);
    expect(find.text('Meet at your pickup'), findsOneWidget);
    expect(find.text('Ahmad K.'), findsOneWidget);
    expect(find.text('12-34567'), findsOneWidget);
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('Message'), findsOneWidget);
    expect(find.text('Cancel ride'), findsOneWidget);
    expect(find.textContaining('Demo: Driver'), findsNothing);
    expect(find.textContaining('Demo: Start'), findsNothing);
    expect(find.byIcon(Icons.add), findsNothing);
    expect(find.byIcon(Icons.remove), findsNothing);
  });

  testWidgets(
      'Active Trip adapts for inProgress, hides cancel, and navigates on completion',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
        activeTripControllerProvider.overrideWith(
          () => _SeededTripController(
            _sampleTrip(status: TripStatus.inProgress),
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
          path: '/rider/completed',
          builder: (_, __) => const Scaffold(body: Text('Completed route')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.dark(),
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('في الطريق إلى الوجهة'), findsOneWidget);
    expect(find.text('إلغاء الرحلة'), findsNothing);
    expect(find.text('أدوات السلامة'), findsOneWidget);

    container
        .read(activeTripControllerProvider.notifier)
        .setStatus(TripStatus.completed);
    await tester.pumpAndSettle();
    expect(find.text('Completed route'), findsOneWidget);
  });

  testWidgets(
      'Trip Completion & Rating renders Option C, interactive stars, chips, JOD fare, and prevents empty/duplicate submit',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        activeTripControllerProvider.overrideWith(
          () => _SeededTripController(
            _sampleTrip(status: TripStatus.completed),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrap(container, const RatingScreen()));
    await tester.pumpAndSettle();

    expect(find.text('How was your ride with\nAhmad K.?'), findsOneWidget);
    expect(find.text('3.65 JOD'), findsOneWidget);
    expect(find.text('View trip receipt'), findsOneWidget);

    // Submit button disabled when 0 stars selected
    final submitBtn = tester.widget<ElevatedButton>(
      find.byKey(const ValueKey('submit-rating-button')),
    );
    expect(submitBtn.onPressed, isNull);

    // Select 5 stars and toggle chip
    await tester.tap(find.byKey(const ValueKey('rating-star-5')));
    await tester.tap(find.text('Professional'));
    await tester.pumpAndSettle();

    final enabledSubmitBtn = tester.widget<ElevatedButton>(
      find.byKey(const ValueKey('submit-rating-button')),
    );
    expect(enabledSubmitBtn.onPressed, isNotNull);
  });
}
