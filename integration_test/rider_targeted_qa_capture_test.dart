import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_handoff.dart';
import 'package:ridex/core/models/cash_payment.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/fare_lock_recovery.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/pending_fare_lock.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/rider_assigned_trip.dart';
import 'package:ridex/core/models/rider_trip_location.dart';
import 'package:ridex/core/models/trip_realtime.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/trip_realtime_providers.dart';
import 'package:ridex/core/repositories/profile_repository.dart';
import 'package:ridex/core/repositories/rider_canonical_trip_detail_repository.dart';
import 'package:ridex/core/services/rider_trip_lifecycle_signals.dart';
import 'package:ridex/core/services/supabase/rider_completed_ride_count.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/services/trips/rider_trip_location_adapter.dart';
import 'package:ridex/core/services/trips/rider_trip_location_source.dart';
import 'package:ridex/core/services/trips/trip_realtime_adapter.dart';
import 'package:ridex/core/services/trips/trip_realtime_source.dart';
import 'package:ridex/features/booking/application/rider_booking_integration_gate.dart';
import 'package:ridex/features/booking/presentation/screens/booking_confirmation_screen.dart';
import 'package:ridex/features/history/presentation/providers/rider_canonical_trip_detail_providers.dart';
import 'package:ridex/features/history/presentation/screens/rider_canonical_trip_detail_screen.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';
import 'package:ridex/features/p9_engagement/trip_rating_submission_screen.dart';
import 'package:ridex/features/profile/presentation/screens/rider_profile_screen.dart';
import 'package:ridex/features/rider_payments/models/rider_checkout_state.dart';
import 'package:ridex/features/rider_payments/models/rider_receipt_state.dart';
import 'package:ridex/features/rider_payments/presentation/providers/rider_checkout_controller_provider.dart';
import 'package:ridex/features/rider_payments/presentation/screens/rider_payment_status_screen.dart';
import 'package:ridex/features/trips/presentation/screens/canonical_rider_trip_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/helpers/fake_rider_trip_tracking_repository.dart';

const _auditUser = AppUser(
  id: riderIdFixture,
  name: 'Omar',
  email: 'omar@ridex.jo',
  role: RideRole.rider,
);

class _AuditSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(_auditUser);
}

class _FixtureProfileRepository implements ProfileRepository {
  const _FixtureProfileRepository({this.shouldFail = false});
  final bool shouldFail;

  @override
  Future<AppUser> getCurrentProfile() async {
    if (shouldFail) throw StateError('profile read unavailable');
    return _auditUser;
  }

  @override
  Future<AppUser> getProfile(String userId) => getCurrentProfile();
}

class _FixturePendingFareLockController extends PendingFareLockController {
  _FixturePendingFareLockController(this._handoff);
  final BookingHandoff _handoff;

  @override
  PendingFareLock? build() => _handoff.command;

  @override
  Future<BookingHandoff> bookingHandoff({
    bool confirm = false,
    String? bookingRequestId,
  }) async =>
      _handoff;
}

class _FixtureCheckoutReader implements RiderCheckoutReader {
  const _FixtureCheckoutReader();

  @override
  Future<RiderCheckoutTrip?> readTrip({required String tripId}) async {
    return RiderCheckoutTrip(
      tripId: tripId,
      bookingRequestId: riderBookingIdFixture,
      riderId: riderIdFixture,
      driverId: riderDriverIdFixture,
      version: 5,
      status: DriverTripLifecycleStatus.completed,
      paymentMethod: PaymentMethod.cash,
    );
  }

  @override
  Future<RiderCheckoutPaymentReadResult> readCardPayment({
    required String tripId,
  }) async {
    return const RiderCheckoutPaymentActionRequiredRead();
  }
}

class _FixtureReceiptReader implements RiderReceiptReader {
  const _FixtureReceiptReader();

  @override
  Future<RiderCanonicalReceiptReadResult> readReceipt({
    required String tripId,
    required String paymentId,
  }) async {
    return const RiderCanonicalReceiptNotIssued();
  }
}

class _FixtureRatingRepository implements TripRatingRepository {
  @override
  Future<TripRating> submitRating(SubmitTripRatingRequest request) async {
    return TripRating(
      id: 'rt1b2c3d4-e5f6-4a1b-8c2d-a1b2c3d4e5f6',
      tripId: request.tripId,
      riderId: riderIdFixture,
      driverId: riderDriverIdFixture,
      stars: request.stars,
      comment: request.comment,
      createdAt: DateTime.utc(2026, 12, 20, 9, 30),
    );
  }

  @override
  Future<List<TripRating>> listMyRatings() async => const [];
}

final class _FixtureTripSource implements TripRealtimeSource {
  _FixtureTripSource(this.trip);
  TripRealtimeTrip trip;
  final _signals = StreamController<TripRealtimeSourceSignal>.broadcast();
  final _session = Object();

  @override
  String? get authenticatedUserId => riderIdFixture;

  @override
  Object? get authenticatedSessionIdentity => _session;

  @override
  Stream<TripRealtimeSourceSignal> watchTrip(String tripId) => _signals.stream;

  @override
  Future<TripRealtimeTrip?> readCanonicalTrip(String tripId) async => trip;

  Future<void> close() => _signals.close();
}

final class _FixtureLocationSource implements RiderTripLocationSource {
  final _signals = StreamController<RiderTripLocationSourceSignal>.broadcast();
  final _session = Object();
  RiderTripLocation? latest;

  @override
  String? get authenticatedUserId => riderIdFixture;

  @override
  Object? get authenticatedSessionIdentity => _session;

  @override
  Stream<RiderTripLocationSourceSignal> watchTripLocation(String tripId) =>
      _signals.stream;

  @override
  Future<RiderTripLocation?> readLatestTripLocation({
    required String tripId,
    required String driverId,
  }) async =>
      latest;

  Future<void> close() => _signals.close();
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Targeted Rider QA production-route captures', (tester) async {
    expect(EnvConfig.hasBackendConfig, isTrue);
    expect(riderCashMatchingIntegrationEnabled, isTrue);
    SharedPreferences.setMockInitialValues({});
    await binding.convertFlutterSurfaceToImage();

    final handoff = BookingHandoff(
      command: PendingFareLock(
        bookingRequestId: riderBookingIdFixture,
        expectedBookingVersion: 1,
        fareQuoteId: 'q1b2c3d4-e5f6-4a1b-8c2d-a1b2c3d4e5f6',
        expectedQuoteVersion: 1,
        riderId: riderIdFixture,
        status: PendingLockRecoveryStatus.uncertain,
        createdAt: DateTime.utc(2026, 12, 20, 9, 0),
      ),
      booking: CanonicalFareBooking(
        id: riderBookingIdFixture,
        riderId: riderIdFixture,
        version: 3,
        status: 'confirmed',
        paymentMethod: PaymentMethod.cash,
        fareQuoteId: 'q1b2c3d4-e5f6-4a1b-8c2d-a1b2c3d4e5f6',
        quotes: const [],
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

    final canonicalPaymentDetail = RiderCanonicalTripDetail.forTest(
      tripId: riderTripIdFixture,
      tripVersion: 5,
      payment: CashPayment(
        paymentId: 'p1b2c3d4-e5f6-4a1b-8c2d-a1b2c3d4e5f6',
        bookingRequestId: riderBookingIdFixture,
        tripId: riderTripIdFixture,
        amountFils: 3650,
        currency: 'JOD',
        status: CashPaymentStatus.paid,
        version: 2,
      ),
      receipt: RiderReceiptEvidence.issued,
      receiptNumber: 'RX-2026-00418',
      receiptIssuedAt: DateTime.utc(2026, 12, 20, 9, 26),
    );

    for (final (suffix, dark, locale) in [
      ('light_en', false, const Locale('en')),
      ('dark_en', true, const Locale('en')),
      ('light_ar', false, const Locale('ar')),
      ('dark_ar', true, const Locale('ar')),
    ]) {
      final isArabic = locale.languageCode == 'ar';
      final now = DateTime.now().toUtc();
      final tripSource = _FixtureTripSource(
        TripRealtimeTrip(
          tripId: riderTripIdFixture,
          riderId: riderIdFixture,
          driverId: riderDriverIdFixture,
          status: DriverTripLifecycleStatus.driverArriving,
          version: 5,
        ),
      );
      final locationSource = _FixtureLocationSource()
        ..latest = RiderTripLocation(
          tripId: riderTripIdFixture,
          driverId: riderDriverIdFixture,
          point: LocationPoint(latitude: 31.9612, longitude: 35.9154),
          headingDegrees: 218.0,
          sequence: 7,
          recordedAt: now.subtract(const Duration(seconds: 4)),
          receivedAt: now,
        );
      final locationAdapter = RiderTripLocationAdapter(
        trips: TripRealtimeAdapter(tripSource),
        locations: locationSource,
      );
      final tripRepo = FakeRiderTripTrackingRepository(
        trip: RiderAssignedTrip(
          tripId: riderTripIdFixture,
          bookingRequestId: riderBookingIdFixture,
          riderId: riderIdFixture,
          version: 5,
          status: DriverTripLifecycleStatus.driverArriving,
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
          routeDurationSeconds: 840,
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
        ),
      );

      final ratingController = TripRatingController(
        repository: _FixtureRatingRepository(),
      );

      final container = ProviderContainer(overrides: [
        supabaseClientProvider.overrideWithValue(null),
        sessionControllerProvider.overrideWith(_AuditSession.new),
        profileRepositoryProvider
            .overrideWithValue(const _FixtureProfileRepository()),
        riderCompletedRideCountProvider.overrideWith((_) async => 14),
        pendingFareLockControllerProvider
            .overrideWith(() => _FixturePendingFareLockController(handoff)),
        riderCanonicalTripDetailProvider
            .overrideWith((_) async => canonicalPaymentDetail),
        riderCheckoutReaderProvider
            .overrideWithValue(const _FixtureCheckoutReader()),
        riderReceiptReaderProvider
            .overrideWithValue(const _FixtureReceiptReader()),
        p9TripRatingControllerProvider.overrideWith((_) => ratingController),
        riderTripTrackingRepositoryProvider.overrideWithValue(tripRepo),
        riderTripLocationAdapterProvider.overrideWithValue(locationAdapter),
        riderTripAppLifecycleSignalSourceProvider.overrideWithValue(
          const NoopRiderTripAppLifecycleSignalSource(),
        ),
        riderTripConnectionSignalSourceProvider.overrideWithValue(
          const NoopRiderTripConnectionSignalSource(),
        ),
      ]);
      final router = container.read(appRouterProvider);
      addTearDown(() async {
        container.dispose();
        await tripRepo.close();
        await tripSource.close();
        await locationSource.close();
      });

      await tester.pumpWidget(UncontrolledProviderScope(
        key: ValueKey('targeted-$suffix'),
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

      Future<void> settle([int frames = 10]) async {
        for (var i = 0; i < frames; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      // 1. Account (populated!)
      router.go('/rider/profile');
      await settle(12);
      expect(find.byType(RiderProfileScreen), findsOneWidget);
      expect(find.byKey(const Key('profile-content')), findsOneWidget);
      await binding.takeScreenshot('account_$suffix');

      // 2. Booking Confirmation
      router.go('/rider/confirmation?booking=$riderBookingIdFixture');
      await settle(10);
      expect(find.byType(BookingConfirmationScreen), findsOneWidget);
      await binding.takeScreenshot('booking_confirmation_$suffix');

      // 3. Canonical Payment
      router.go('/rider/canonical-payment');
      await settle(10);
      expect(find.byType(RiderCanonicalTripDetailScreen), findsOneWidget);
      await binding.takeScreenshot('canonical_payment_$suffix');

      // 4. Payment Status
      router.go('/rider/payment-status/$riderTripIdFixture');
      await settle(10);
      expect(find.byType(RiderPaymentStatusScreen), findsOneWidget);
      await binding.takeScreenshot('payment_status_$suffix');

      // 5. Standalone Persistent Rating
      router.go('/rider/rating/$riderTripIdFixture');
      await settle(10);
      expect(find.byType(TripRatingSubmissionScreen), findsOneWidget);
      await binding.takeScreenshot('standalone_rating_$suffix');

      // 6. Updated Arrival (honest ETA + verified fresh driver location)
      if (suffix == 'light_en' || suffix == 'dark_ar') {
        router.go(
          '/rider/canonical-trip?trip=$riderTripIdFixture&booking=$riderBookingIdFixture',
        );
        await settle(12);
        expect(find.byType(CanonicalRiderTripScreen), findsOneWidget);
        await binding.takeScreenshot('arrival_verified_loc_$suffix');
      }
    }

    // Separate Account Error-State Verification (Light EN)
    final errContainer = ProviderContainer(overrides: [
      supabaseClientProvider.overrideWithValue(null),
      sessionControllerProvider.overrideWith(_AuditSession.new),
      profileRepositoryProvider
          .overrideWithValue(const _FixtureProfileRepository(shouldFail: true)),
    ]);
    final errRouter = errContainer.read(appRouterProvider);
    addTearDown(errContainer.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      key: const ValueKey('targeted-account-error'),
      container: errContainer,
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(locale: const Locale('en')),
        routerConfig: errRouter,
        debugShowCheckedModeBanner: false,
      ),
    ));
    errRouter.go('/rider/profile');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Profile could not be loaded'), findsOneWidget);
    await binding.takeScreenshot('account_error_light_en');

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
