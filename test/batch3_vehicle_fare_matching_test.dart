import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/mocks/mock_repositories.dart';
import 'package:ridex/core/models/mock_trip.dart';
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
  booking.setVehicleType(MockData.vehicleTypes[1]);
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
    expect(find.text('Standard'), findsOneWidget);
    expect(find.text('Premium'), findsOneWidget);
    expect(find.text('Confirm Standard'), findsOneWidget);
    expect(find.textContaining('Arrives in'), findsNothing);
    expect(find.byIcon(Icons.add), findsNothing);
    expect(find.byIcon(Icons.remove), findsNothing);

    await tester.ensureVisible(find.text('Premium'));
    await tester.tap(find.text('Premium'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm Premium'), findsOneWidget);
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
      'Fare Estimate renders JOD fare, preserves stops, and omits driver ETA',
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
    expect(find.text('Card & Wallet'), findsOneWidget);
    expect(find.text('Unavailable'), findsOneWidget);
    expect(find.textContaining('Arrives in'), findsNothing);
    expect(find.textContaining('JOD'), findsWidgets);
  });

  testWidgets(
      'Driver Matching renders Option A Live Search in EN and Dark AR RTL and supports no-driver recovery',
      (tester) async {
    final container = _createBatch3Container();
    addTearDown(container.dispose);
    await container.read(bookingControllerProvider.notifier).estimateFare();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SizedBox.shrink(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    await tester.pumpWidget(
      _wrapScreen(container, const RideRequestSearchingScreen()),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Finding your driver'), findsOneWidget);
    expect(find.text('Cash payment'), findsOneWidget);
    expect(find.text('Cancel ride'), findsOneWidget);

    // Transition to no-driver recovery state
    container
        .read(activeTripControllerProvider.notifier)
        .setStatus(TripStatus.noDriverFound);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('No drivers available'), findsOneWidget);
    expect(find.text('Retry search'), findsOneWidget);
    expect(find.text('Back to vehicles'), findsOneWidget);

    // Dark Arabic RTL
    await container.read(activeTripControllerProvider.notifier).createTrip();
    await tester.pumpWidget(
      _wrapScreen(
        container,
        const RideRequestSearchingScreen(),
        themeMode: ThemeMode.dark,
        locale: const Locale('ar'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('جارٍ البحث عن سائق'), findsOneWidget);
    expect(find.text('الدفع نقداً'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
