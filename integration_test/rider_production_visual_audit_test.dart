import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/booking_handoff.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/pending_fare_lock.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/rider_assigned_trip.dart';
import 'package:ridex/core/models/rider_booking_search.dart';
import 'package:ridex/core/models/rider_matching_request.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/mock_route_repository.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/booking/application/rider_booking_integration_gate.dart';
import 'package:ridex/features/booking/presentation/screens/canonical_ride_searching_screen.dart';
import 'package:ridex/features/booking/presentation/screens/destination_selection_screen.dart';
import 'package:ridex/features/booking/presentation/screens/pickup_selection_screen.dart';
import 'package:ridex/features/booking/presentation/screens/vehicle_type_selection_screen.dart';
import 'package:ridex/features/profile/presentation/screens/rider_profile_screen.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';
import 'package:ridex/features/rider_home/presentation/screens/saved_places_screen.dart';
import 'package:ridex/features/settings/presentation/screens/settings_screen.dart';
import 'package:ridex/features/trips/presentation/screens/canonical_rider_trip_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/helpers/fake_rider_booking_search_repository.dart';
import '../test/helpers/fake_rider_trip_tracking_repository.dart';

class _AuditSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
        id: riderIdFixture,
        name: 'Omar',
        email: 'omar@ridex.jo',
        role: RideRole.rider,
      ));
}

class _AwaitingDriverMatchingRepo implements RiderMatchingRequestRepository {
  @override
  Future<RiderMatchingRequestResult> requestMatching(
    ConfirmedBookingReference reference, {
    required int expectedBookingVersion,
  }) async {
    return RiderMatchingRequestResult(
      bookingRequestId: reference.command.bookingRequestId,
      fareQuoteId: reference.command.fareQuoteId,
      state: RiderMatchingState.awaitingDriver,
    );
  }
}

Future<MemorySavedPlacesStorage> _populatedSavedPlacesStorage() async {
  final storage = MemorySavedPlacesStorage();
  final now = DateTime.utc(2026, 12, 20, 9, 0);
  await storage.save(riderIdFixture, [
    SavedPlace(
      id: 'home',
      label: 'Home',
      kind: SavedPlaceKind.home,
      location: RideLocation(
        label: 'Home',
        address: "Tla' Al-Ali",
        point: LocationPoint(latitude: 31.9964, longitude: 35.8629),
        source: LocationSelectionSource.search,
      ),
      updatedAt: now,
    ),
    SavedPlace(
      id: 'work',
      label: 'Work',
      kind: SavedPlaceKind.work,
      location: RideLocation(
        label: 'Work',
        address: 'Abdali Boulevard',
        point: LocationPoint(latitude: 31.9642, longitude: 35.9073),
        source: LocationSelectionSource.search,
      ),
      updatedAt: now,
    ),
    SavedPlace(
      id: 'abdali-mall',
      label: 'Abdali Mall',
      kind: SavedPlaceKind.shoppingBag,
      location: RideLocation(
        label: 'Abdali Mall',
        address: 'Abdali, Amman',
        point: LocationPoint(latitude: 31.9632, longitude: 35.9082),
        source: LocationSelectionSource.search,
      ),
      updatedAt: now,
    ),
    SavedPlace(
      id: '7th-circle',
      label: '7th Circle',
      kind: SavedPlaceKind.bookmark,
      location: RideLocation(
        label: '7th Circle',
        address: 'Zahran Street',
        point: LocationPoint(latitude: 31.9539, longitude: 35.8568),
        source: LocationSelectionSource.search,
      ),
      updatedAt: now,
    ),
  ]);
  return storage;
}

RiderAssignedTrip _heritageCanonicalTrip({
  required DriverTripLifecycleStatus status,
  required int durationSeconds,
  required bool isArabic,
}) {
  return RiderAssignedTrip(
    tripId: riderTripIdFixture,
    bookingRequestId: riderBookingIdFixture,
    riderId: riderIdFixture,
    version: 5,
    status: status,
    paymentMethod: PaymentMethod.cash,
    pickup: RiderTripPlace(
      point: LocationPoint(latitude: 31.9648, longitude: 35.9102),
      label: isArabic
          ? 'شارع زيد بن ثابت ٣٢'
          : 'Zaid Ben Thabet Street 32',
    ),
    destination: RiderTripPlace(
      point: LocationPoint(latitude: 31.9632, longitude: 35.9082),
      label: isArabic ? 'العبدلي مول' : 'Abdali Mall',
    ),
    routeDistanceMeters: 7400,
    routeDurationSeconds: durationSeconds,
    routeGeometryReference: 'heritage-audit-route',
    originalFareFils: 3650,
    currentFareFils: 3650,
    currency: 'JOD',
    driver: RiderDriverSummary(
      driverId: riderDriverIdFixture,
      displayName: isArabic ? 'أحمد خ.' : 'Ahmad K.',
      ratingAverage: 4.9,
      ratingCount: 312,
    ),
    vehicle: RiderVehicleSummary(
      vehicleId: riderVehicleIdFixture,
      make: 'Toyota',
      model: 'Prius',
      color: 'White',
      registrationPlate: '22-48192',
      seatCapacity: 4,
    ),
    acceptedAt: DateTime.utc(2026, 12, 20, 9, 0),
    updatedAt: DateTime.utc(2026, 12, 20, 9, 5),
  );
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Rider production routes full visual audit with equivalent fixtures',
      (tester) async {
    expect(EnvConfig.hasBackendConfig, isTrue);
    expect(riderCashMatchingIntegrationEnabled, isTrue);
    SharedPreferences.setMockInitialValues({});
    await binding.convertFlutterSurfaceToImage();

    final pickupLocation = RideLocation(
      label: 'Zaid Ben Thabet Street 32',
      address: 'Zaid Ben Thabet Street 32, Amman',
      point: LocationPoint(latitude: 31.9648, longitude: 35.9102),
      source: LocationSelectionSource.search,
    );
    final stopLocation = RideLocation(
      label: '7th Circle',
      address: 'Zahran Street',
      point: LocationPoint(latitude: 31.9539, longitude: 35.8568),
      source: LocationSelectionSource.search,
    );
    final destLocation = RideLocation(
      label: 'Abdali Mall',
      address: 'Abdali, Amman',
      point: LocationPoint(latitude: 31.9632, longitude: 35.9082),
      source: LocationSelectionSource.search,
    );

    for (final (suffix, dark, locale) in [
      ('light_en', false, const Locale('en')),
      ('dark_en', true, const Locale('en')),
      ('light_ar', false, const Locale('ar')),
      ('dark_ar', true, const Locale('ar')),
    ]) {
      final isArabic = locale.languageCode == 'ar';
      final savedStorage = await _populatedSavedPlacesStorage();
      final searchRepo = FakeRiderBookingSearchRepository(
        authenticatedRiderId: riderIdFixture,
        booking: riderBookingSearchFixture(
          status: RiderBookingSearchStatus.searching,
        ),
      );
      final tripRepo = FakeRiderTripTrackingRepository(
        trip: _heritageCanonicalTrip(
          status: DriverTripLifecycleStatus.driverArriving,
          durationSeconds: 240,
          isArabic: isArabic,
        ),
      );

      final confirmedRef = ConfirmedBookingReference(
        command: PendingFareLock(
          bookingRequestId: riderBookingIdFixture,
          expectedBookingVersion: 1,
          fareQuoteId: 'q1b2c3d4-e5f6-4a1b-8c2d-a1b2c3d4e5f6',
          expectedQuoteVersion: 1,
          riderId: riderIdFixture,
          status: PendingLockRecoveryStatus.uncertain,
          createdAt: DateTime.utc(2026, 12, 20, 9, 0),
        ),
        quote: FareQuote(
          id: 'q1b2c3d4-e5f6-4a1b-8c2d-a1b2c3d4e5f6',
          bookingRequestId: riderBookingIdFixture,
          pricingVersion: 1,
          quoteVersion: 1,
          status: FareQuoteStatus.locked,
          fixedFareFils: 3650,
          currency: 'JOD',
          expiresAt: DateTime.utc(2026, 12, 20, 10, 0),
          breakdown: const FareBreakdown(
            baseFareFils: 1000,
            distanceFils: 1550,
            durationFils: 500,
            stopsFils: 600,
            subtotalFils: 3650,
            minimumFareFils: 1000,
            roundingIncrementFils: 50,
            fixedFareFils: 3650,
          ),
        ),
      );

      final container = ProviderContainer(overrides: [
        supabaseClientProvider.overrideWithValue(null),
        routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
        sessionControllerProvider.overrideWith(_AuditSession.new),
        savedPlacesStorageProvider.overrideWithValue(savedStorage),
        riderBookingSearchRepositoryProvider.overrideWithValue(searchRepo),
        riderMatchingRequestRepositoryProvider
            .overrideWithValue(_AwaitingDriverMatchingRepo()),
        riderTripTrackingRepositoryProvider.overrideWithValue(tripRepo),
        confirmedBookingReferencesProvider
            .overrideWith((_) => [confirmedRef]),
      ]);

      // Seed equivalent booking draft for populated Home / Destination / Pickup / Vehicle / Matching
      final bookingCtrl = container.read(bookingControllerProvider.notifier);
      bookingCtrl.setPickup(pickupLocation);
      bookingCtrl.setDestination(destLocation);
      bookingCtrl.addStop(stopLocation);
      bookingCtrl.setVehicleType(MockData.vehicleTypes[1]);

      final router = container.read(appRouterProvider);
      addTearDown(() async {
        container.dispose();
        await tripRepo.close();
      });

      await tester.pumpWidget(UncontrolledProviderScope(
        key: ValueKey('audit-$suffix'),
        container: container,
        child: MaterialApp.router(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: dark
              ? AppTheme.dark(locale: locale)
              : AppTheme.light(locale: locale),
          routerConfig: router,
          debugShowCheckedModeBanner: false,
        ),
      ));

      Future<void> settleFrames([int count = 10]) async {
        for (var i = 0; i < count; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      // 1. Rider Home (populated equivalent state)
      router.go('/rider/home');
      await settleFrames(12);
      expect(find.byType(RiderHomeScreen), findsOneWidget);
      await binding.takeScreenshot('10_home_$suffix');

      // 2. Plan Your Ride (populated equivalent state: Stop 1 + Destination + Saved Places + Recents)
      router.go('/rider/destination');
      await settleFrames(10);
      expect(find.byType(DestinationSelectionScreen), findsOneWidget);
      await binding.takeScreenshot('11_plan_ride_$suffix');

      // 3. Pickup Confirmation
      router.go('/rider/pickup');
      await settleFrames(10);
      expect(find.byType(PickupSelectionScreen), findsOneWidget);
      await binding.takeScreenshot('12_pickup_$suffix');

      // 4. Route & Vehicle Selection
      router.go('/rider/vehicle');
      await settleFrames(10);
      expect(find.byType(VehicleTypeSelectionScreen), findsOneWidget);
      await binding.takeScreenshot('13_vehicle_$suffix');

      // 5. Canonical Driver Matching (/rider/cash-searching)
      router.go('/rider/cash-searching?booking=$riderBookingIdFixture');
      await settleFrames(10);
      expect(find.byType(CanonicalRideSearchingScreen), findsOneWidget);
      await binding.takeScreenshot('14_matching_$suffix');

      // 6. Canonical Driver Arrival (/rider/canonical-trip, status: driverArriving)
      tripRepo.trip = _heritageCanonicalTrip(
        status: DriverTripLifecycleStatus.driverArriving,
        durationSeconds: 240,
        isArabic: isArabic,
      );
      router.go(
        '/rider/canonical-trip?trip=$riderTripIdFixture&booking=$riderBookingIdFixture',
      );
      await settleFrames(12);
      expect(find.byType(CanonicalRiderTripScreen), findsOneWidget);
      await binding.takeScreenshot('15_arrival_$suffix');

      // 7. Canonical Active Trip (/rider/canonical-trip, status: inProgress)
      tripRepo.trip = _heritageCanonicalTrip(
        status: DriverTripLifecycleStatus.inProgress,
        durationSeconds: 840,
        isArabic: isArabic,
      );
      container.invalidate(riderTripLifecycleControllerProvider);
      await settleFrames(12);
      await binding.takeScreenshot('16_active_trip_$suffix');

      // 8. Canonical Trip Completion & Persistent Rating (/rider/canonical-trip, status: completed)
      tripRepo.trip = _heritageCanonicalTrip(
        status: DriverTripLifecycleStatus.completed,
        durationSeconds: 840,
        isArabic: isArabic,
      );
      container.invalidate(riderTripLifecycleControllerProvider);
      await settleFrames(12);
      expect(find.byKey(const ValueKey('canonical-trip-rate')), findsOneWidget);
      await binding.takeScreenshot('17_completed_$suffix');

      // 9. Saved Places
      router.go('/rider/saved-places');
      await settleFrames(10);
      expect(find.byType(SavedPlacesScreen), findsOneWidget);
      await binding.takeScreenshot('20_saved_places_$suffix');

      // 10. Account
      router.go('/rider/profile');
      await settleFrames(10);
      expect(find.byType(RiderProfileScreen), findsOneWidget);
      await binding.takeScreenshot('22_account_$suffix');

      // 11. Settings
      router.go('/settings');
      await settleFrames(10);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await binding.takeScreenshot('23_settings_$suffix');
    }

    // Separate Empty-State Verification (Light English) -> proves no empty headings or excess whitespace
    final emptyContainer = ProviderContainer(overrides: [
      supabaseClientProvider.overrideWithValue(null),
      sessionControllerProvider.overrideWith(_AuditSession.new),
      savedPlacesStorageProvider.overrideWithValue(MemorySavedPlacesStorage()),
    ]);
    final emptyRouter = emptyContainer.read(appRouterProvider);
    addTearDown(emptyContainer.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      key: const ValueKey('audit-empty'),
      container: emptyContainer,
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(locale: const Locale('en')),
        routerConfig: emptyRouter,
        debugShowCheckedModeBanner: false,
      ),
    ));

    emptyRouter.go('/rider/home');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Your places'), findsNothing);
    await binding.takeScreenshot('empty_home_light_en');

    emptyRouter.go('/rider/destination');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Your places'), findsNothing);
    await binding.takeScreenshot('empty_destination_light_en');

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
