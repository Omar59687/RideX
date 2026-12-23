import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/mocks/mock_repositories.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/models/ride_category_catalog.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/mock_route_repository.dart';
import 'package:ridex/features/booking/presentation/screens/fare_estimate_screen.dart';
import 'package:ridex/features/booking/presentation/screens/ride_request_searching_screen.dart';
import 'package:ridex/features/booking/presentation/screens/vehicle_type_selection_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

ProviderContainer _createBatch3Container() {
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
      bookingRepositoryProvider.overrideWith((ref) => MockBookingRepository()),
      routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
      tripsRepositoryProvider.overrideWith((ref) => MockTripsRepository()),
    ],
  );
  final booking = container.read(bookingControllerProvider.notifier);
  booking.setPickup(MockData.locations[0]);
  booking.setDestination(MockData.locations[1]);
  booking.addStop(MockData.locations[3]);
  booking.setVehicleType(RideCategoryCatalog.supported[1]);
  container.read(routeControllerProvider);
  return container;
}

Widget _wrapScreen(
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
      'Route & Vehicle Selection renders Heritage Option B without zoom buttons or driver ETA',
      (tester) async {
    final container = _createBatch3Container();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      _wrapScreen(container, const VehicleTypeSelectionScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Route & Vehicle Selection'), findsOneWidget);
    expect(find.text('Economy'), findsOneWidget);
    expect(find.text('Comfort'), findsOneWidget);
    expect(find.text('XL'), findsOneWidget);
    expect(find.text('Confirm Comfort'), findsOneWidget);
    expect(find.textContaining('Arrives in'), findsNothing);
    expect(find.byIcon(Icons.add), findsNothing);
    expect(find.byIcon(Icons.remove), findsNothing);

    await tester.ensureVisible(find.text('XL'));
    await tester.tap(find.text('XL'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm XL'), findsOneWidget);
  });

  testWidgets('Route & Vehicle Selection supports Dark Arabic RTL',
      (tester) async {
    final container = _createBatch3Container();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      _wrapScreen(
        container,
        const VehicleTypeSelectionScreen(),
        themeMode: ThemeMode.dark,
        locale: const Locale('ar'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('المسار واختيار المركبة'), findsOneWidget);
    expect(find.text('نقداً'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Fare Estimate preserves the route and reports unavailable pricing',
      (tester) async {
    final container = _createBatch3Container();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      _wrapScreen(container, const FareEstimateScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Review booking'), findsOneWidget);
    expect(find.text('7th Circle'), findsOneWidget);
    expect(find.text('Cash'), findsOneWidget);
    expect(find.text('Payment'), findsOneWidget);
    expect(find.textContaining('Arrives in'), findsNothing);
    expect(find.textContaining('JOD'), findsNothing);
  });

  testWidgets('matching cannot bypass a missing authoritative fare',
      (tester) async {
    final container = _createBatch3Container();
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/rider/search',
      routes: [
        GoRoute(
          path: '/rider/search',
          builder: (_, __) => UncontrolledProviderScope(
            container: container,
            child: const RideRequestSearchingScreen(),
          ),
        ),
        GoRoute(
          path: '/rider/vehicle',
          builder: (_, __) =>
              const Scaffold(body: Text('Vehicle selection remains required')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.light(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Vehicle selection remains required'), findsOneWidget);
    expect(find.text('Finding your driver'), findsNothing);
    expect(find.text('Demo: Driver found'), findsNothing);
    expect(container.read(activeTripControllerProvider), isNull);
    expect(tester.takeException(), isNull);
  });
}
