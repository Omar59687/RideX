import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_handoff.dart';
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
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/trip_realtime_providers.dart';
import 'package:ridex/core/services/rider_trip_lifecycle_signals.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/services/trips/rider_trip_location_adapter.dart';
import 'package:ridex/core/services/trips/rider_trip_location_source.dart';
import 'package:ridex/core/services/trips/trip_realtime_adapter.dart';
import 'package:ridex/core/services/trips/trip_realtime_source.dart';
import 'package:ridex/features/booking/presentation/screens/payment_method_screen.dart';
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

  testWidgets('V3 targeted native payment & geographic arrival captures',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'ridex_onboarding_completed_v1': true,
    });
    await binding.convertFlutterSurfaceToImage();

    const arabicPaymentOnly = bool.fromEnvironment(
      'RIDEX_CAPTURE_AR_PAYMENT_ONLY',
    );
    final configs = arabicPaymentOnly
        ? [
            ('light_ar', false, const Locale('ar')),
            ('dark_ar', true, const Locale('ar')),
          ]
        : [
            ('light_en', false, const Locale('en')),
            ('dark_en', true, const Locale('en')),
            ('light_ar', false, const Locale('ar')),
            ('dark_ar', true, const Locale('ar')),
          ];

    for (final (suffix, dark, locale) in configs) {
      final isArabic = locale.languageCode == 'ar';
      final tripSource = _FixtureTripSource(
        TripRealtimeTrip(
          tripId: riderTripIdFixture,
          riderId: riderIdFixture,
          driverId: riderDriverIdFixture,
          version: 5,
          status: DriverTripLifecycleStatus.driverArriving,
        ),
      );
      final locationSource = _FixtureLocationSource()
        ..latest = RiderTripLocation(
          tripId: riderTripIdFixture,
          driverId: riderDriverIdFixture,
          point: LocationPoint(latitude: 31.9762, longitude: 35.9248),
          headingDegrees: 218.0,
          speedMetersPerSecond: 7.4,
          recordedAt: DateTime.now().toUtc(),
          receivedAt: DateTime.now().toUtc(),
          sequence: 7,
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
            label:
                isArabic ? 'شارع زيد بن ثابت ٣٢' : 'Zaid Ben Thabet Street 32',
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

      final lockedQuote = FareQuote(
        id: 'q1b2c3d4-e5f6-4a1b-8c2d-a1b2c3d4e5f6',
        bookingRequestId: riderBookingIdFixture,
        quoteVersion: 1,
        pricingVersion: 1,
        fixedFareFils: 3650,
        breakdown: const FareBreakdown(
          baseFareFils: 1000,
          distanceFils: 1850,
          durationFils: 800,
          stopsFils: 0,
          subtotalFils: 3650,
          minimumFareFils: 1500,
          roundingIncrementFils: 50,
          fixedFareFils: 3650,
        ),
        status: FareQuoteStatus.locked,
        expiresAt: DateTime.utc(2027, 1, 1),
        routeDistanceMeters: 7400,
        routeDurationSeconds: 840,
      );
      final cashHandoff = BookingHandoff(
        command: PendingFareLock(
          bookingRequestId: riderBookingIdFixture,
          expectedBookingVersion: 1,
          fareQuoteId: lockedQuote.id,
          expectedQuoteVersion: 1,
          riderId: riderIdFixture,
          status: PendingLockRecoveryStatus.uncertain,
          createdAt: DateTime.utc(2026, 12, 20, 9, 0),
        ),
        booking: CanonicalFareBooking(
          id: riderBookingIdFixture,
          riderId: riderIdFixture,
          version: 2,
          status: 'draft',
          paymentMethod: PaymentMethod.cash,
          fareQuoteId: lockedQuote.id,
          quotes: const [],
        ),
        quote: lockedQuote,
      );

      final container = ProviderContainer(overrides: [
        supabaseClientProvider.overrideWithValue(null),
        sessionControllerProvider.overrideWith(_AuditSession.new),
        pendingFareLockControllerProvider
            .overrideWith(() => _FixturePendingFareLockController(cashHandoff)),
        riderCheckoutReaderProvider
            .overrideWithValue(const _FixtureCheckoutReader()),
        riderReceiptReaderProvider
            .overrideWithValue(const _FixtureReceiptReader()),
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
        key: ValueKey('v3-capture-$suffix'),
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

      // 1. Payment Method — all 4 modes (actual /rider/payment-method route with verified Cash handoff)
      router.go(
        '/rider/payment-method',
        extra: PaymentMethodRouteData(
          quote: lockedQuote,
          riderId: riderIdFixture,
        ),
      );
      await settle(10);
      expect(find.byType(PaymentMethodScreen), findsOneWidget);
      if (isArabic) {
        for (final localizedLabel in [
          'Payment Method',
          'Verifying payment method',
          'Payment method unavailable',
          'Cannot switch to Cash',
          'Continue with Cash',
          'This fare was locked with Card.',
          'You will not be charged now.',
          'Payment method locked with this fare',
          'Pay your driver after the trip',
          'Pay securely with your card',
          'Currently unavailable',
          'Pay your driver when your trip is completed.',
          'Locked ride fare',
          'Selected',
          'Not selected',
          'Locked',
        ]) {
          expect(find.textContaining(localizedLabel), findsNothing,
              reason: 'Unlocalized English label: $localizedLabel');
        }
        expect(find.text('مختارة'), findsOneWidget);
        expect(find.text('Cash'), findsNothing);
        expect(find.text('Card'), findsNothing);
      }
      expect(tester.takeException(), isNull);
      await binding.takeScreenshot('payment_method_$suffix');

      // 2. Payment Status — Light Arabic & Dark Arabic (localized RiderCheckoutPanel)
      if (isArabic && !arabicPaymentOnly) {
        router.go('/rider/payment-status/$riderTripIdFixture');
        await settle(10);
        expect(find.byType(RiderPaymentStatusScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
        await binding.takeScreenshot('payment_status_$suffix');
      }

      // 3. Driver Arrival — Light EN & Dark AR (projected geographic driver marker, no fabricated route)
      if (!arabicPaymentOnly && (suffix == 'light_en' || suffix == 'dark_ar')) {
        router.go(
          '/rider/canonical-trip?trip=$riderTripIdFixture&booking=$riderBookingIdFixture',
        );
        await settle(12);
        expect(find.byType(CanonicalRiderTripScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
        await binding.takeScreenshot('arrival_verified_loc_$suffix');
      }
    }

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
