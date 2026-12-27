import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
  _SeededTripController(this._trip);
  final MockTrip _trip;
  @override
  MockTrip build() => _trip;
}

MockTrip _tripFor(TripStatus status) {
  return MockTrip(
    id: 'dpr-trip',
    booking: MockData.initialDraft().copyWith(
      pickup: RideLocation(
        point: LocationPoint(latitude: 31.9539, longitude: 35.9106),
        label: 'Zaid Ben Thabet St',
        address: 'Zaid Ben Thabet Street 32',
        source: LocationSelectionSource.demo,
      ),
      destination: MockData.locations[1],
      stops: [MockData.locations[3]],
      vehicleType: MockData.vehicleTypes[1],
      estimatedFare: 3.65,
    ),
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

void main() {
  for (final dpr in [1.0, 2.0, 3.0]) {
    testWidgets(
        'Heritage Driver Arrival & Trip Completion render cleanly at ${dpr}x DPR (Light EN & Dark AR)',
        (tester) async {
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = Size(390 * dpr, 844 * dpr);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final container = ProviderContainer(
        overrides: [
          routeRepositoryProvider
              .overrideWithValue(const MockRouteRepository()),
          activeTripControllerProvider.overrideWith(
            () => _SeededTripController(_tripFor(TripStatus.driverArriving)),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: ThemeMode.light,
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const RiderActiveTripScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Meet at your pickup'), findsOneWidget);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: ThemeMode.dark,
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const RatingScreen(
              key: ValueKey('dpr-rating'),
              initialRating: 5,
              initialTags: {'professional'},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('كيف كانت رحلتك مع Ahmad K.؟'), findsOneWidget);
    });
  }
}
