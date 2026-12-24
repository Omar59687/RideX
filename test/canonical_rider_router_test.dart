import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/rider_booking_search.dart';
import 'package:ridex/core/models/rider_assigned_trip.dart';
import 'package:ridex/core/models/rider_trip_tracking_event.dart';
import 'package:ridex/core/repositories/rider_booking_search_repository.dart';
import 'package:ridex/core/repositories/rider_trip_tracking_repository.dart';
import 'package:ridex/core/services/fare/pending_fare_lock_store.dart';
import 'package:ridex/core/models/pending_fare_lock.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/features/booking/application/rider_booking_integration_gate.dart';
import 'package:ridex/features/booking/presentation/screens/canonical_ride_searching_screen.dart';
import 'package:ridex/features/trips/presentation/screens/canonical_rider_trip_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'helpers/in_memory_appearance_preferences.dart';

class _Session extends SessionController {
  @override
  SessionState build() => _session(RideRole.rider);
  void publish(SessionState next) => state = next;
}

class _NoLocation implements LocationRepository {
  @override
  Future<CurrentLocationState> inspectCurrentLocation() async =>
      const CurrentLocationState.initial();
  @override
  Future<CurrentLocationState> requestPermissionAndLocate() =>
      inspectCurrentLocation();
  @override
  Future<bool> openAppSettings() async => false;
  @override
  Future<bool> openLocationSettings() async => false;
}

const _startupRiderId = 'a5100000-0000-4000-8000-000000000001';
const _startupBookingId = 'a5100000-0000-4000-8000-000000000002';

class _StartupSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(AppUser(
        id: _startupRiderId,
        name: 'Restored Rider',
        email: 'restore@example.com',
        role: RideRole.rider,
      ));
}

class _StartupBookingRepository
    implements
        RiderBookingSearchRepository,
        RiderActiveBookingDiscoveryRepository {
  _StartupBookingRepository({this.fail = false});
  final bool fail;
  RiderBookingSearchSnapshot get snapshot => RiderBookingSearchSnapshot(
        bookingRequestId: _startupBookingId,
        riderId: _startupRiderId,
        version: 2,
        status: RiderBookingSearchStatus.searching,
        paymentMethod: PaymentMethod.cash,
      );

  @override
  Future<RiderBookingSearchSnapshot?> findActiveBooking() async {
    if (fail) {
      throw const RiderBookingSearchReadException(
          RiderBookingSearchReadFailure.unavailable);
    }
    return snapshot;
  }

  @override
  Future<RiderBookingSearchSnapshot?> readBooking(
          {required String bookingRequestId}) async =>
      bookingRequestId == _startupBookingId ? snapshot : null;
}

class _NoActiveTripRepository
    implements RiderTripTrackingRepository, RiderActiveTripDiscoveryRepository {
  @override
  Future<RiderAssignedTrip?> findActiveTrip() async => null;
  @override
  Future<RiderAssignedTrip?> findByBooking(
          {required String bookingRequestId}) async =>
      null;
  @override
  Future<RiderAssignedTrip?> findByTrip({required String tripId}) async => null;
  @override
  Stream<RiderTripTrackingEvent> watch({required String tripId}) =>
      const Stream.empty();
}

class _EmptyPendingFareStore implements PendingFareLockStore {
  @override
  Future<void> save(PendingFareLock command) async {}
  @override
  Future<PendingFareLock?> loadForRider(String riderId) async => null;
  @override
  Future<PendingFareLockSlot> inspectForRider(String riderId) async =>
      const PendingFareLockSlot.absent();
  @override
  Future<void> clearForRider(String riderId) async {}
}

SessionState _session(RideRole role) => SessionState.fromUser(AppUser(
      id: 'route-test-${role.name}',
      name: 'Route test',
      email: '${role.name}@example.com',
      role: role,
      driverApprovalStatus: DriverApprovalStatus.approved,
    ));

void main() {
  for (final offline in [false, true]) {
    testWidgets(
        'authenticated Rider startup ${offline ? 'retains uncertainty offline' : 'restores active Booking'}',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final bookingRepository = _StartupBookingRepository(fail: offline);
      final container = ProviderContainer(overrides: [
        sessionControllerProvider.overrideWith(_StartupSession.new),
        locationRepositoryProvider.overrideWithValue(_NoLocation()),
        appearancePreferencesProvider
            .overrideWithValue(InMemoryAppearancePreferences()),
        riderBookingSearchRepositoryProvider
            .overrideWithValue(bookingRepository),
        riderTripTrackingRepositoryProvider
            .overrideWithValue(_NoActiveTripRepository()),
        pendingFareLockStoreProvider
            .overrideWithValue(_EmptyPendingFareStore()),
      ]);
      final router = container.read(appRouterProvider);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child:
            MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
      ));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (offline) {
        expect(router.routeInformationProvider.value.uri.path, '/rider/home');
        expect(find.textContaining('Home is not confirmed as clear'),
            findsOneWidget);
      } else {
        expect(router.routeInformationProvider.value.uri.path,
            '/rider/cash-searching');
        expect(
            router
                .routeInformationProvider.value.uri.queryParameters['booking'],
            _startupBookingId);
        expect(find.byKey(const ValueKey('recovered-booking-label')),
            findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      container.dispose();
    });
  }

  for (final path in ['/rider/cash-searching', '/rider/canonical-trip']) {
    testWidgets('production GoRouter protects and refreshes $path',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(overrides: [
        sessionControllerProvider.overrideWith(_Session.new),
        locationRepositoryProvider.overrideWithValue(_NoLocation()),
        appearancePreferencesProvider
            .overrideWithValue(InMemoryAppearancePreferences()),
      ]);
      final router = container.read(appRouterProvider);
      final session =
          container.read(sessionControllerProvider.notifier) as _Session;
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child:
            MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
      ));
      Future<void> settleRoute() async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      // Invalid locators deliberately exercise the real screen's fail-closed
      // state without constructing booking/Trip authority or hosted clients.
      final restored = path.endsWith('canonical-trip');
      final uri = '$path?booking=a5100000-0000-4000-8000-000000000003'
          '&trip=a5100000-0000-4000-8000-000000000004'
          '${restored ? '&restored=true' : ''}';
      router.go(uri);
      await settleRoute();
      expect(router.routeInformationProvider.value.uri.toString(), uri);
      if (path.endsWith('cash-searching')) {
        expect(find.byType(CanonicalRideSearchingScreen), findsOneWidget);
      } else {
        expect(find.byType(CanonicalRiderTripScreen), findsOneWidget);
        expect(find.text('Recovered active Trip'), findsOneWidget);
      }

      for (final role in [RideRole.driver, RideRole.admin]) {
        // RouterRefresh must evict an already-mounted Rider page on a session
        // replacement, and reject a subsequent direct navigation as well.
        session.publish(_session(role));
        await settleRoute();
        final home = role == RideRole.driver ? '/driver/home' : '/admin';
        expect(router.routeInformationProvider.value.uri.path, home);
        router.go(uri);
        await settleRoute();
        expect(router.routeInformationProvider.value.uri.path, home);
        session.publish(_session(RideRole.rider));
        router.go(uri);
        await settleRoute();
        expect(router.routeInformationProvider.value.uri.path, path);
      }

      session.publish(const SessionState.unauthenticated());
      await settleRoute();
      expect(router.routeInformationProvider.value.uri.path, '/sign-in');
      router.go(uri);
      await settleRoute();
      expect(router.routeInformationProvider.value.uri.path, '/sign-in');

      session.publish(_session(RideRole.rider));
      for (final existing in ['/rider/destination', '/history', '/settings']) {
        router.go(existing);
        await settleRoute();
        expect(router.routeInformationProvider.value.uri.path, existing);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      container.dispose();
    },
        skip: path.endsWith('cash-searching') &&
            !riderCashMatchingIntegrationEnabled);
  }
}
