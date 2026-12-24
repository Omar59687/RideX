import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_offer_discovery_port.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/presentation/providers/canonical_driver_presentation_controller.dart';
import 'package:ridex/features/driver_flow/presentation/providers/production_driver_offer_runtime_provider.dart';
import 'package:ridex/features/driver_flow/presentation/screens/driver_canonical_offer_request_screen.dart';
import 'package:ridex/features/driver_home/presentation/providers/canonical_home_availability.dart';
import 'package:ridex/features/driver_home/presentation/screens/driver_home_screen.dart';

const _driver = 'b2000000-0000-0000-0000-000000000001';
const _vehicle = 'b2000000-0000-0000-0000-000000000002';
const _offer = 'b2000000-0000-0000-0000-000000000003';
const _booking = 'b2000000-0000-0000-0000-000000000004';
const _quote = 'b2000000-0000-0000-0000-000000000005';

class _Session extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
        id: _driver,
        name: 'Canonical Driver',
        email: 'driver@example.test',
        role: RideRole.driver,
        driverApprovalStatus: DriverApprovalStatus.approved,
      ));
}

final class _AvailabilityRepository implements HomeAvailabilityRepository {
  @override
  Future<HomeAvailabilitySnapshot> read(String driverId) async =>
      const HomeAvailabilitySnapshot(
        state: DriverAvailabilityState.available,
        version: 4,
        vehicleId: _vehicle,
        eligibleVehicleId: _vehicle,
      );

  @override
  Future<void> set(
      String driverId, String vehicleId, bool online, int version) async {}
}

final class _OfferPort
    implements CanonicalDriverPort, CanonicalDriverOfferDiscoveryPort {
  _OfferPort() : _session = Object();
  final Object _session;
  final backend = DriverBackendIdentity(
    endpoint: Uri.parse('https://offers.example.test'),
    namespace: 'ridex-test-offer-owner-v1',
  );
  final _signals = StreamController<void>.broadcast();
  late final DateTime offeredAt =
      DateTime.now().toUtc().subtract(const Duration(seconds: 1));
  late final DateTime expiry = offeredAt.add(const Duration(seconds: 15));

  @override
  DriverAuthorityOwner get currentOwner => DriverAuthorityOwner(
        driverId: _driver,
        backend: backend,
        epoch: 1,
        hasValidSession: true,
      );
  @override
  Object get sessionIdentity => _session;
  Stream<void> get authEvents => _signals.stream;

  Map<String, Object?> get _offerRow => {
        'id': _offer,
        'driver_id': _driver,
        'booking_request_id': _booking,
        'fare_quote_id': _quote,
        'vehicle_id': _vehicle,
        'status': 'offered',
        'version': 2,
        'offered_at': offeredAt.toIso8601String(),
        'created_at': offeredAt.toIso8601String(),
        'expires_at': expiry.toIso8601String(),
        '_serverLive': true,
      };

  @override
  Future<List<Map<String, Object?>>> readOfferedRows(DateTime after) async =>
      [_offerRow];
  @override
  Future<Map<String, Object?>?> readUser(String id) async => {
        'id': _driver,
        'role': 'driver',
        'is_blocked': false,
      };
  @override
  Future<Map<String, Object?>?> readDriverProfile(String id) async => {
        'user_id': _driver,
        'approval_status': 'approved',
      };
  @override
  Future<Map<String, Object?>?> readAvailability() async => {
        'driver_id': _driver,
        'state': 'reserved',
        'vehicle_id': _vehicle,
        'reserved_booking_request_id': _booking,
        'active_trip_id': null,
        'version': 5,
      };
  @override
  Future<Map<String, Object?>?> readOffer(String id) async => _offerRow;
  @override
  Future<Map<String, Object?>?> readBooking(String id) async => {
        'id': _booking,
        'fare_quote_id': _quote,
        'status': 'searching',
        'payment_method': 'cash',
        'pickup': {
          'latitude': 31.95,
          'longitude': 35.93,
          'label': 'Jabal Amman'
        },
        'destination': {
          'latitude': 31.96,
          'longitude': 35.94,
          'label': 'Abdali'
        },
        'booking_stops': <Object?>[],
        'quote': {
          'id': _quote,
          'booking_request_id': _booking,
          'currency': 'JOD',
          'fixed_fare_fils': 6250,
        },
      };
  @override
  Future<Map<String, Object?>?> readTrip(String id) async => null;
  @override
  Future<Map<String, Object?>?> readTripForBooking(String id) async => null;
  @override
  Future<Object?> acceptOffer(String id, int version, String key) async => null;
  @override
  Future<Object?> declineOffer(String id, int version, String key) async =>
      null;
  @override
  Future<Object?> reachTripStop(
          String id, int sequence, int version, String key) async =>
      null;
  void dispose() => _signals.close();
}

void main() {
  testWidgets(
      'authenticated Driver Home receives canonical offer and opens request',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final port = _OfferPort();
    addTearDown(port.dispose);
    final router = GoRouter(
      initialLocation: '/driver/home',
      routes: [
        GoRoute(
          path: '/driver/home',
          builder: (_, __) => const DriverHomeScreen(),
        ),
        GoRoute(
          path: '/driver/request',
          builder: (_, __) => const DriverCanonicalOfferRequestScreen(),
        ),
        GoRoute(
          path: '/driver/admin',
          builder: (_, __) => const Scaffold(body: Text('Workspace')),
        ),
        GoRoute(
          path: '/driver/notifications',
          builder: (_, __) => const Scaffold(body: Text('Notifications')),
        ),
        GoRoute(
          path: '/driver/ratings',
          builder: (_, __) => const Scaffold(body: Text('Ratings')),
        ),
        GoRoute(
          path: '/driver/application',
          builder: (_, __) => const Scaffold(body: Text('Application')),
        ),
        GoRoute(
          path: '/driver/profile',
          builder: (_, __) => const Scaffold(body: Text('Profile')),
        ),
        GoRoute(
          path: '/history',
          builder: (_, __) => const Scaffold(body: Text('History')),
        ),
        GoRoute(
          path: '/settings',
          builder: (_, __) => const Scaffold(body: Text('Settings')),
        ),
      ],
    );
    addTearDown(router.dispose);

    final container = ProviderContainer(overrides: [
      sessionControllerProvider.overrideWith(_Session.new),
      homeAvailabilityRepositoryProvider
          .overrideWith((ref) => _AvailabilityRepository()),
      productionDriverOfferInputsProvider.overrideWithValue(
        ProductionDriverOfferInputs(
          port: port,
          discovery: port,
          authEvents: port.authEvents,
          release: () async {},
        ),
      ),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ));
    for (var index = 0; index < 30; index++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (router.routeInformationProvider.value.uri.path == '/driver/request') {
        break;
      }
    }

    expect(router.routeInformationProvider.value.uri.path, '/driver/request');
    for (var index = 0; index < 5; index++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
        container
            .read(driverCanonicalOfferRuntimeProvider)
            ?.controller
            .view
            .phase,
        CanonicalDriverPresentationPhase.offer);
    expect(find.text('Driver request'), findsOneWidget);
    expect(find.text('Incoming offer'), findsOneWidget);
    expect(find.text('Jabal Amman'), findsOneWidget);
    expect(find.text('Abdali'), findsOneWidget);
    expect(find.text('6.250 JOD'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.byKey(
              const ValueKey('canonical-offer-accept'),
            ))
            .onPressed,
        isNotNull);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });
}
