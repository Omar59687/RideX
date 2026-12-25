import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/models/trip_realtime.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/supabase_rider_trip_tracking_repository.dart';
import 'package:ridex/core/services/supabase/auth_service.dart';
import 'package:ridex/core/services/supabase/supabase_initialization_provenance.dart';
import 'package:ridex/core/services/trips/trip_realtime_adapter.dart';
import 'package:ridex/core/services/trips/trip_realtime_source.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/data/driver_trip_journey_port.dart';
import 'package:ridex/features/driver_flow/data/supabase_canonical_driver_port.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'driver_authority_foundation_test.dart' as auth;
import 'helpers/fake_canonical_driver_port.dart' as f;

const _riderId = 'b7000000-0000-4000-8000-000000000001';
const _driverId = 'a7000000-0000-4000-8000-000000000001';
const _tripId = 'c7000000-0000-4000-8000-000000000001';
const _bookingId = 'd7000000-0000-4000-8000-000000000001';
const _vehicleId = 'e7000000-0000-4000-8000-000000000001';

final class _IdleTripRealtimeSource implements TripRealtimeSource {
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

Map<String, Object?> _tripRow() => {
      'id': _tripId,
      'booking_request_id': _bookingId,
      'rider_id': _riderId,
      'driver_id': _driverId,
      'vehicle_id': _vehicleId,
      'version': 2,
      'status': 'accepted',
      'payment_method': 'cash',
      'pickup': {
        'latitude': 31.9539,
        'longitude': 35.9106,
        'label': 'Abdali Mall',
      },
      'destination': {
        'latitude': 31.9700,
        'longitude': 35.8900,
        'label': 'University of Jordan',
      },
      'route_distance_meters': 4200,
      'route_duration_seconds': 780,
      'route_geometry_reference': null,
      'original_fare_fils': 3500,
      'current_fare_fils': 3750,
      'currency': 'JOD',
      'accepted_at': '2026-12-26T00:10:00Z',
      'updated_at': '2026-12-26T00:12:00Z',
    };

Map<String, Object?> _vehicleRow() => {
      'id': _vehicleId,
      'driver_id': _driverId,
      'make': 'Hyundai',
      'model': 'Elantra',
      'color': 'Silver',
      'registration_plate': '20-12345',
      'seat_capacity': 4,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SupabaseRiderTripTrackingRepository driver profile RPC', () {
    late HttpServer server;
    late SupabaseInitializationProvenance provenance;
    late AuthService service;
    late SupabaseRiderTripTrackingRepository repository;
    late SessionState session;
    HttpOverrides? previous;

    Object? rpcResponse;
    int rpcStatus = 200;
    final rpcRequests = <(Uri, Map<String, dynamic>?)>[];

    setUp(() async {
      rpcResponse = {
        'display_name': '  Tariq Al-Majali  ',
        'rating_average': 4.85,
        'rating_count': 42,
      };
      rpcStatus = 200;
      rpcRequests.clear();
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('com.llfbandit.app_links/events'),
        (_) async => null,
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final content = await utf8.decoder.bind(request).join();
        final payload = content.isEmpty
            ? null
            : jsonDecode(content) as Map<String, dynamic>;
        request.response.headers.contentType = ContentType.json;
        final path = request.uri.path;
        Object? response;
        if (path == '/auth/v1/token') {
          response = auth.authResponse(id: _riderId);
        } else if (path == '/auth/v1/logout') {
          request.response.statusCode = 204;
        } else if (path == '/rest/v1/users') {
          response = {
            'id': _riderId,
            'role': 'rider',
            'is_blocked': false,
          };
        } else if (path == '/rest/v1/trips') {
          response = _tripRow();
        } else if (path == '/rest/v1/trip_stops') {
          response = <Object?>[];
        } else if (path == '/rest/v1/vehicles') {
          response = _vehicleRow();
        } else if (path == '/rest/v1/rpc/rider_active_trip_driver_profile') {
          rpcRequests.add((request.uri, payload));
          request.response.statusCode = rpcStatus;
          response = rpcResponse;
        } else {
          request.response.statusCode = 404;
          response = {'code': 'unexpected', 'message': 'Unexpected path $path'};
        }
        if (response != null) request.response.write(jsonEncode(response));
        await request.response.close();
      });
      previous = HttpOverrides.current;
      HttpOverrides.global = auth.LocalHttp(server.port);
      provenance = SupabaseInitializationProvenance();
      await provenance.initialize(auth.environment);
      final client = Supabase.instance.client;
      client.auth.stopAutoRefresh();
      service = AuthService(client);
      await service.signIn(
        email: 'rider@unit-test.invalid',
        password: 'local-only',
      );
      session = const SessionState(
        status: SessionStatus.authenticated,
        user: AppUser(
          id: _riderId,
          name: 'Rider User',
          email: 'rider@unit-test.invalid',
          role: RideRole.rider,
        ),
      );
      repository = SupabaseRiderTripTrackingRepository(
        client,
        realtime: TripRealtimeAdapter(_IdleTripRealtimeSource()),
        readSession: () => session,
      );
    });

    tearDown(() async {
      await Supabase.instance.dispose();
      await server.close(force: true);
      HttpOverrides.global = previous;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('com.llfbandit.app_links/events'),
        null,
      );
    });

    test('populates driver displayName, ratingAverage, and ratingCount',
        () async {
      final trip = await repository.findByTrip(tripId: _tripId);
      expect(trip, isNotNull);
      expect(trip!.driver.driverId, _driverId);
      expect(trip.driver.displayName, 'Tariq Al-Majali');
      expect(trip.driver.ratingAverage, 4.85);
      expect(trip.driver.ratingCount, 42);
      expect(rpcRequests, hasLength(1));
      expect(rpcRequests.single.$2, {'target_trip_id': _tripId});
    });

    test('falls back to null driver details when RPC returns null', () async {
      rpcResponse = null;
      final trip = await repository.findByTrip(tripId: _tripId);
      expect(trip, isNotNull);
      expect(trip!.driver.driverId, _driverId);
      expect(trip.driver.displayName, isNull);
      expect(trip.driver.ratingAverage, isNull);
      expect(trip.driver.ratingCount, isNull);
    });

    test('degrades gracefully when RPC fails with an error', () async {
      rpcStatus = 404;
      rpcResponse = {'code': 'PGRST202', 'message': 'function not found'};
      final trip = await repository.findByTrip(tripId: _tripId);
      expect(trip, isNotNull);
      expect(trip!.driver.driverId, _driverId);
      expect(trip.driver.displayName, isNull);
      expect(trip.driver.ratingAverage, isNull);
      expect(trip.driver.ratingCount, isNull);
    });

    test('rejects UUID display_name and unpaired or out-of-range ratings',
        () async {
      rpcResponse = {
        'display_name': _driverId,
        'rating_average': 4.7,
        'rating_count': null,
      };
      final first = await repository.findByTrip(tripId: _tripId);
      expect(first, isNotNull);
      expect(first!.driver.displayName, isNull);
      expect(first.driver.ratingAverage, isNull);
      expect(first.driver.ratingCount, isNull);

      rpcResponse = {
        'display_name': 'Omar Driver',
        'rating_average': 5.5,
        'rating_count': 3,
      };
      final second = await repository.findByTrip(tripId: _tripId);
      expect(second, isNotNull);
      expect(second!.driver.displayName, 'Omar Driver');
      expect(second.driver.ratingAverage, isNull);
      expect(second.driver.ratingCount, isNull);
    });
  });

  group('DriverJourneyDetails.currentFareFils', () {
    test('defaults to null when omitted', () {
      final details = DriverJourneyDetails(
        pickup: DriverJourneyPlace(
          'Pickup',
          LocationPoint(latitude: 31.95, longitude: 35.91),
        ),
        destination: DriverJourneyPlace(
          'Destination',
          LocationPoint(latitude: 31.97, longitude: 35.89),
        ),
        stops: const [],
      );
      expect(details.currentFareFils, isNull);
    });

    test('SupabaseCanonicalDriverPort.readJourney selects current_fare_fils',
        () async {
      final rows = f.FakeCanonicalDriverPort();
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('com.llfbandit.app_links/events'),
        (_) async => null,
      );
      final selectParams = <String>[];
      Object? fareValue = 3750;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final previous = HttpOverrides.current;
      server.listen((request) async {
        await utf8.decoder.bind(request).join();
        request.response.headers.contentType = ContentType.json;
        final path = request.uri.path;
        Object? response;
        if (path == '/auth/v1/token') {
          response = auth.authResponse(id: f.driverId);
        } else if (path == '/auth/v1/logout') {
          request.response.statusCode = 204;
        } else if (path == '/rest/v1/users') {
          response = rows.user;
        } else if (path == '/rest/v1/driver_profiles') {
          response = rows.profile;
        } else if (path == '/rest/v1/driver_availability') {
          response = {
            'driver_id': f.driverId,
            'state': 'onTrip',
            'vehicle_id': f.vehicleId,
            'reserved_booking_request_id': null,
            'active_trip_id': f.tripId,
            'version': 4,
          };
        } else if (path == '/rest/v1/trips') {
          final select = request.uri.queryParameters['select'] ?? '';
          selectParams.add(select);
          if (select.contains('current_fare_fils')) {
            response = {
              'pickup': {
                'latitude': 31.9539,
                'longitude': 35.9106,
                'label': 'Abdali Mall',
              },
              'destination': {
                'latitude': 31.9700,
                'longitude': 35.8900,
                'label': 'University of Jordan',
              },
              'driver_arrived_at': null,
              'version': 1,
              'current_fare_fils': fareValue,
            };
          } else {
            response = {
              'id': f.tripId,
              'driver_id': f.driverId,
              'rider_id': f.otherId,
              'booking_request_id': f.bookingId,
              'fare_quote_id': f.quoteId,
              'vehicle_id': f.vehicleId,
              'status': 'accepted',
              'version': 1,
              'payment_method': 'cash',
              'trip_stops': <Object?>[],
            };
          }
        } else if (path == '/rest/v1/trip_stops') {
          response = <Object?>[];
        } else if (path == '/rest/v1/rpc/driver_active_trip_rider_contact') {
          response = null;
        } else {
          request.response.statusCode = 404;
          response = {'code': 'unexpected', 'message': 'Unexpected path $path'};
        }
        if (response != null) request.response.write(jsonEncode(response));
        await request.response.close();
      });
      HttpOverrides.global = auth.LocalHttp(server.port);
      final provenance = SupabaseInitializationProvenance();
      await provenance.initialize(auth.environment);
      final client = Supabase.instance.client;
      client.auth.stopAutoRefresh();
      final service = AuthService(client);
      await service.signIn(
        email: 'driver@unit-test.invalid',
        password: 'local-only',
      );
      final access =
          provenance.driverAccess(DriverBackendRegistry([auth.backend()]))!;
      final port =
          SupabaseCanonicalDriverPort.create(access: access, auth: service);
      final driverRepo = CanonicalDriverRepository(port, clock: () => f.now);
      try {
        final observed = await driverRepo.readTrip(f.tripId);
        expect(observed.outcome, CanonicalDriverOutcome.observed);
        final trip = observed.trip!;
        final details = await port.readJourney(trip);
        expect(details, isNotNull);
        expect(details!.currentFareFils, 3750);
        expect(
          selectParams.any((s) => s.split(',').contains('current_fare_fils')),
          isTrue,
        );

        fareValue = 'not-an-int';
        final nullDetails = await port.readJourney(trip);
        expect(nullDetails, isNotNull);
        expect(nullDetails!.currentFareFils, isNull);
      } finally {
        driverRepo.dispose();
        await port.dispose();
        await Supabase.instance.dispose();
        await server.close(force: true);
        HttpOverrides.global = previous;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.llfbandit.app_links/events'),
          null,
        );
      }
    });
  });
}
