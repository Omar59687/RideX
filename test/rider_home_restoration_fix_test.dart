import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/fare_lock_recovery.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/pending_fare_lock.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/rider_assigned_trip.dart';
import 'package:ridex/core/models/rider_booking_search.dart';
import 'package:ridex/core/models/rider_trip_tracking_event.dart';
import 'package:ridex/core/models/trip_realtime.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/rider_booking_search_repository.dart';
import 'package:ridex/core/repositories/rider_trip_tracking_repository.dart';
import 'package:ridex/core/repositories/supabase_rider_booking_search_repository.dart';
import 'package:ridex/core/repositories/supabase_rider_trip_tracking_repository.dart';
import 'package:ridex/core/services/trips/trip_realtime_adapter.dart';
import 'package:ridex/core/services/trips/trip_realtime_source.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/fake_rider_trip_tracking_repository.dart';

class _TestSessionController extends SessionController {
  _TestSessionController(this._user);

  final AppUser _user;

  @override
  SessionState build() => SessionState.fromUser(_user);
}

class _NoopPendingFareLockController extends PendingFareLockController {
  @override
  PendingFareLock? build() => null;

  @override
  Future<FareLockRecovery?> recoverCanonically() async => null;
}

void _useRealLoopbackHttp() {
  final previous = HttpOverrides.current;
  HttpOverrides.global = null;
  addTearDown(() => HttpOverrides.global = previous);
}

final class _DiscoveryBookingRepo
    implements
        RiderBookingSearchRepository,
        RiderActiveBookingDiscoveryRepository {
  _DiscoveryBookingRepo(this.activeBooking);

  final RiderBookingSearchSnapshot? activeBooking;

  @override
  Future<RiderBookingSearchSnapshot?> findActiveBooking() async =>
      activeBooking;

  @override
  Future<RiderBookingSearchSnapshot?> readBooking({
    required String bookingRequestId,
  }) async =>
      activeBooking?.bookingRequestId == bookingRequestId
          ? activeBooking
          : null;
}

final class _DiscoveryTripRepo
    implements RiderTripTrackingRepository, RiderActiveTripDiscoveryRepository {
  _DiscoveryTripRepo(this.activeTrip);

  final RiderAssignedTrip? activeTrip;

  @override
  Future<RiderAssignedTrip?> findActiveTrip() async => activeTrip;

  @override
  Future<RiderAssignedTrip?> findByBooking({
    required String bookingRequestId,
  }) async =>
      activeTrip?.bookingRequestId == bookingRequestId ? activeTrip : null;

  @override
  Future<RiderAssignedTrip?> findByTrip({required String tripId}) async =>
      activeTrip?.tripId == tripId ? activeTrip : null;

  @override
  Stream<RiderTripTrackingEvent> watch({required String tripId}) =>
      const Stream.empty();
}

final class _UnusedTripRealtimeSource implements TripRealtimeSource {
  @override
  Object? get authenticatedSessionIdentity => null;

  @override
  String? get authenticatedUserId => null;

  @override
  Future<TripRealtimeTrip?> readCanonicalTrip(String tripId) async => null;

  @override
  Stream<TripRealtimeSourceSignal> watchTrip(String tripId) =>
      const Stream.empty();
}

Future<void> _setInitialSession(SupabaseClient client, String userId) async {
  final expiry = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'exp': expiry, 'sub': userId})))
      .replaceAll('=', '');
  await client.auth.setInitialSession(jsonEncode({
    'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.signature',
    'refresh_token': 'local-refresh-token',
    'token_type': 'bearer',
    'expires_in': 3600,
    'user': {
      'id': userId,
      'app_metadata': <String, Object?>{},
      'user_metadata': <String, Object?>{},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00Z',
    },
  }));
}

Widget _buildHomeHarness({
  required List<Override> overrides,
  required List<String> navigatedPaths,
}) {
  final router = GoRouter(
    initialLocation: '/rider/home',
    routes: [
      GoRoute(
        path: '/rider/home',
        builder: (_, __) => const RiderHomeScreen(),
      ),
      GoRoute(
        path: '/rider/canonical-trip',
        builder: (_, state) {
          navigatedPaths.add(state.uri.toString());
          return Scaffold(body: Text('CANONICAL_TRIP:${state.uri}'));
        },
      ),
      GoRoute(
        path: '/rider/cash-searching',
        builder: (_, state) {
          navigatedPaths.add(state.uri.toString());
          return Scaffold(body: Text('SEARCHING:${state.uri}'));
        },
      ),
    ],
  );

  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      theme: AppTheme.light(locale: const Locale('en')),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  );
}

void main() {
  testWidgets(
    'RiderHomeScreen shows no restoration banner when active trip and booking are null',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final navigated = <String>[];
      await tester.pumpWidget(
        _buildHomeHarness(
          navigatedPaths: navigated,
          overrides: [
            sessionControllerProvider.overrideWith(
              () => _TestSessionController(
                const AppUser(
                  id: riderIdFixture,
                  name: 'Omar Ahmad',
                  email: 'omar@ridex.jo',
                  role: RideRole.rider,
                ),
              ),
            ),
            pendingFareLockControllerProvider.overrideWith(
              _NoopPendingFareLockController.new,
            ),
            riderBookingSearchRepositoryProvider.overrideWithValue(
              _DiscoveryBookingRepo(null),
            ),
            riderTripTrackingRepositoryProvider.overrideWithValue(
              _DiscoveryTripRepo(null),
            ),
            mapConfigurationProvider.overrideWith((ref) async => false),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('rider-home-restoration-banner')),
        findsNothing,
      );
      expect(
        find.text(
          'Active Booking or Trip status is unavailable. Home is not confirmed as clear.',
        ),
        findsNothing,
      );
      expect(navigated, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'RiderHomeScreen restores active trip even when findActiveBooking returns null',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final activeTrip = riderAssignedTripFixture(
        status: DriverTripLifecycleStatus.driverArriving,
      );
      final navigated = <String>[];
      await tester.pumpWidget(
        _buildHomeHarness(
          navigatedPaths: navigated,
          overrides: [
            sessionControllerProvider.overrideWith(
              () => _TestSessionController(
                const AppUser(
                  id: riderIdFixture,
                  name: 'Omar Ahmad',
                  email: 'omar@ridex.jo',
                  role: RideRole.rider,
                ),
              ),
            ),
            pendingFareLockControllerProvider.overrideWith(
              _NoopPendingFareLockController.new,
            ),
            riderBookingSearchRepositoryProvider.overrideWithValue(
              _DiscoveryBookingRepo(null),
            ),
            riderTripTrackingRepositoryProvider.overrideWithValue(
              _DiscoveryTripRepo(activeTrip),
            ),
            mapConfigurationProvider.overrideWith((ref) async => false),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Active Booking or Trip status is unavailable. Home is not confirmed as clear.',
        ),
        findsNothing,
      );
      expect(navigated, hasLength(1));
      expect(navigated.single, startsWith('/rider/canonical-trip?'));
      expect(navigated.single, contains('trip=${activeTrip.tripId}'));
      expect(
        navigated.single,
        contains('booking=${activeTrip.bookingRequestId}'),
      );
      expect(navigated.single, contains('restored=true'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'RiderHomeScreen shows Resume/Dismiss card instead of hijacking for searching booking',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final searchingBooking = RiderBookingSearchSnapshot(
        bookingRequestId: riderBookingIdFixture,
        riderId: riderIdFixture,
        version: 2,
        status: RiderBookingSearchStatus.searching,
        paymentMethod: PaymentMethod.cash,
      );
      final navigated = <String>[];
      await tester.pumpWidget(
        _buildHomeHarness(
          navigatedPaths: navigated,
          overrides: [
            sessionControllerProvider.overrideWith(
              () => _TestSessionController(
                const AppUser(
                  id: riderIdFixture,
                  name: 'Omar Ahmad',
                  email: 'omar@ridex.jo',
                  role: RideRole.rider,
                ),
              ),
            ),
            pendingFareLockControllerProvider.overrideWith(
              _NoopPendingFareLockController.new,
            ),
            riderBookingSearchRepositoryProvider.overrideWithValue(
              _DiscoveryBookingRepo(searchingBooking),
            ),
            riderTripTrackingRepositoryProvider.overrideWithValue(
              _DiscoveryTripRepo(null),
            ),
            mapConfigurationProvider.overrideWith((ref) async => false),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Must NOT auto-redirect away from Rider Home.
      expect(navigated, isEmpty);
      expect(
        find.byKey(const ValueKey('rider-home-resume-booking-card')),
        findsOneWidget,
      );

      // Tapping Resume navigates to searching screen.
      await tester.tap(
        find.byKey(const ValueKey('rider-home-resume-booking-cta')),
      );
      await tester.pumpAndSettle();

      expect(navigated, hasLength(1));
      expect(
        navigated.single,
        '/rider/cash-searching?booking=$riderBookingIdFixture&restored=true',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'RiderHomeScreen dismisses Resume/Dismiss card without navigating',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final confirmedBooking = RiderBookingSearchSnapshot(
        bookingRequestId: riderBookingIdFixture,
        riderId: riderIdFixture,
        version: 1,
        status: RiderBookingSearchStatus.confirmed,
        paymentMethod: PaymentMethod.cash,
      );
      final navigated = <String>[];
      await tester.pumpWidget(
        _buildHomeHarness(
          navigatedPaths: navigated,
          overrides: [
            sessionControllerProvider.overrideWith(
              () => _TestSessionController(
                const AppUser(
                  id: riderIdFixture,
                  name: 'Omar Ahmad',
                  email: 'omar@ridex.jo',
                  role: RideRole.rider,
                ),
              ),
            ),
            pendingFareLockControllerProvider.overrideWith(
              _NoopPendingFareLockController.new,
            ),
            riderBookingSearchRepositoryProvider.overrideWithValue(
              _DiscoveryBookingRepo(confirmedBooking),
            ),
            riderTripTrackingRepositoryProvider.overrideWithValue(
              _DiscoveryTripRepo(null),
            ),
            mapConfigurationProvider.overrideWith((ref) async => false),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('rider-home-resume-booking-card')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('rider-home-dismiss-booking-cta')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('rider-home-resume-booking-card')),
        findsNothing,
      );
      expect(navigated, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'SupabaseRiderBookingSearchRepository.findActiveBooking queries only confirmed/searching Cash rows and tolerates session refresh',
    () async {
      _useRealLoopbackHttp();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <Uri>[];
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'local-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      const newestBookingId = '00000000-0000-4000-8000-000000000099';
      var readCount = 0;
      SessionState currentSession() {
        readCount++;
        // Return a fresh SessionState instance on each read to simulate refresh.
        return SessionState.fromUser(
          AppUser(
            id: riderIdFixture,
            name: 'Rider $readCount',
            email: 'rider@example.test',
            role: RideRole.rider,
          ),
        );
      }

      server.listen((request) async {
        requests.add(request.uri);
        request.response.headers.contentType = ContentType.json;
        if (request.uri.path == '/rest/v1/users') {
          request.response.write(jsonEncode([
            {'id': riderIdFixture, 'role': 'rider', 'is_blocked': false}
          ]));
        } else if (request.uri.path == '/rest/v1/booking_requests') {
          // Simulate PostgREST returning the newest confirmed/searching Cash row.
          request.response.write(jsonEncode([
            {
              'id': newestBookingId,
              'rider_id': riderIdFixture,
              'version': 2,
              'status': 'searching',
              'payment_method': 'cash',
            },
          ]));
        } else {
          request.response.statusCode = HttpStatus.notFound;
          request.response.write('{}');
        }
        await request.response.close();
      });
      addTearDown(() async {
        await client.dispose();
        await server.close(force: true);
      });
      await _setInitialSession(client, riderIdFixture);

      final repository = SupabaseRiderBookingSearchRepository(
        client,
        readSession: currentSession,
      );

      final snapshot = await repository.findActiveBooking();

      expect(snapshot, isNotNull);
      expect(snapshot!.bookingRequestId, newestBookingId);
      expect(snapshot.status, RiderBookingSearchStatus.searching);
      expect(snapshot.paymentMethod, PaymentMethod.cash);
      expect(snapshot.version, 2);

      final bookingUri = requests.singleWhere(
        (uri) => uri.path == '/rest/v1/booking_requests',
      );
      expect(bookingUri.queryParameters['rider_id'], 'eq.$riderIdFixture');
      expect(bookingUri.queryParameters['payment_method'], 'eq.cash');
      expect(
        bookingUri.queryParameters['status'],
        'in.("confirmed","searching")',
      );
      expect(bookingUri.queryParameters['order'], 'created_at.desc.nullslast');
      expect(bookingUri.queryParameters['limit'], '1');
    },
  );

  test(
    'SupabaseRiderTripTrackingRepository.findActiveTrip queries non-terminal statuses and returns active trip or null',
    () async {
      _useRealLoopbackHttp();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <Uri>[];
      var hasActiveTrip = false;
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'local-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final session = SessionState.fromUser(
        const AppUser(
          id: riderIdFixture,
          name: 'Rider',
          email: 'rider@example.test',
          role: RideRole.rider,
        ),
      );
      final driverId = '00000000-0000-4000-8000-000000000020';
      final vehicleId = '00000000-0000-4000-8000-000000000030';

      server.listen((request) async {
        requests.add(request.uri);
        request.response.headers.contentType = ContentType.json;
        if (request.uri.path == '/rest/v1/users') {
          request.response.write(jsonEncode([
            {'id': riderIdFixture, 'role': 'rider', 'is_blocked': false}
          ]));
        } else if (request.uri.path == '/rest/v1/trips') {
          if (!hasActiveTrip) {
            request.response.write(jsonEncode([]));
          } else if (request.uri.queryParameters['select'] == 'id') {
            request.response.write(jsonEncode([
              {'id': riderTripIdFixture}
            ]));
          } else {
            request.response.write(jsonEncode({
              'id': riderTripIdFixture,
              'booking_request_id': riderBookingIdFixture,
              'rider_id': riderIdFixture,
              'driver_id': driverId,
              'vehicle_id': vehicleId,
              'version': 3,
              'status': 'accepted',
              'payment_method': 'cash',
              'pickup': {'latitude': 31.96, 'longitude': 35.91, 'label': 'A'},
              'destination': {
                'latitude': 31.97,
                'longitude': 35.92,
                'label': 'B'
              },
              'route_distance_meters': 4200,
              'route_duration_seconds': 720,
              'original_fare_fils': 2500,
              'current_fare_fils': 2500,
              'currency': 'JOD',
              'accepted_at': '2026-01-01T10:00:00Z',
              'updated_at': '2026-01-01T10:00:00Z',
            }));
          }
        } else if (request.uri.path == '/rest/v1/trip_stops') {
          request.response.write(jsonEncode([]));
        } else if (request.uri.path == '/rest/v1/vehicles') {
          request.response.write(jsonEncode({
            'id': vehicleId,
            'driver_id': driverId,
            'make': 'Toyota',
            'model': 'Prius',
            'color': 'White',
            'registration_plate': '20-12345',
            'seat_capacity': 4,
          }));
        } else {
          request.response.statusCode = HttpStatus.notFound;
          request.response.write('{}');
        }
        await request.response.close();
      });
      addTearDown(() async {
        await client.dispose();
        await server.close(force: true);
      });
      await _setInitialSession(client, riderIdFixture);

      final repository = SupabaseRiderTripTrackingRepository(
        client,
        realtime: TripRealtimeAdapter(_UnusedTripRealtimeSource()),
        readSession: () => session,
      );

      expect(await repository.findActiveTrip(), isNull);
      final discoveryUri = requests.firstWhere(
        (uri) => uri.path == '/rest/v1/trips',
      );
      expect(discoveryUri.queryParameters['rider_id'], 'eq.$riderIdFixture');
      expect(
        discoveryUri.queryParameters['status'],
        'in.("accepted","driverArriving","driverArrived","inProgress")',
      );
      expect(
          discoveryUri.queryParameters['order'], 'created_at.desc.nullslast');
      expect(discoveryUri.queryParameters['limit'], '1');

      hasActiveTrip = true;
      final active = await repository.findActiveTrip();
      expect(active, isNotNull);
      expect(active!.tripId, riderTripIdFixture);
      expect(active.bookingRequestId, riderBookingIdFixture);
      expect(active.status, DriverTripLifecycleStatus.accepted);
    },
  );
}
