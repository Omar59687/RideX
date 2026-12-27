import 'package:ridex/core/models/driver_location.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/providers/driver_tracking_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/data/driver_trip_journey_port.dart';
import 'package:ridex/features/driver_flow/data/supabase_canonical_driver_port.dart';
import 'package:ridex/features/driver_flow/domain/driver_flow_contract.dart';

import 'canonical_driver_presentation_harness.dart' show driverSession;
import 'fake_canonical_driver_port.dart' as fixture;
import 'fake_location.dart';

FakeLocationRepository journeyLocation() => FakeLocationRepository(
      inspectedState: const CurrentLocationState(
        status: CurrentLocationStatus.unavailable,
        permission: LocationPermissionStatus.granted,
      ),
    );

class JourneySession extends SessionController {
  @override
  SessionState build() => driverSession();

  void replace() => state = driverSession(id: fixture.otherId);
}

class JourneyTracking extends DriverTrackingController {
  JourneyTracking(this.initial);

  final DriverTrackingState initial;

  @override
  DriverTrackingState build() => initial;

  @override
  Future<void> start() async {}
}

DriverTrackingState journeyGps({Duration age = Duration.zero, String? tripId = fixture.tripId}) {
  final timestamp = DateTime.now().toUtc().subtract(age);
  return DriverTrackingState(
    status: DriverTrackingStatus.sharing,
    latestConfirmedAt: timestamp,
    latestConfirmedLocation: SavedDriverLocation(
      point: LocationPoint(latitude: 31.9477, longitude: 35.9251, accuracyMeters: 8),
      sequence: 5,
      recordedAt: timestamp,
      receivedAt: timestamp,
      tripId: tripId,
    ),
  );
}

class JourneyPort extends fixture.FakeCanonicalDriverPort
    implements DriverHomePort, DriverTripJourneyPort {
  final transitions = <(String, int, DriverTripLifecycleStatus, String)>[];
  Future<void> Function()? beforeTransition;

  void assign(DriverTripLifecycleStatus status) {
    accept();
    trip = {...trip!, 'status': status.backendValue};
  }

  @override
  Future<List<Map<String, Object?>>> readOfferedRows(DateTime after) async => [];

  @override
  Future<DriverOfferDetails?> readOfferDetails(CanonicalDriverOffer offer) async => null;

  @override
  Future<void> setAvailability(DriverFlowAvailability availability, bool online) async {
    throw StateError('Unexpected availability write during journey');
  }

  @override
  Future<void> dispose() async {}

  @override
  Future<DriverJourneyDetails?> readJourney(CanonicalDriverTrip trip) async =>
      DriverJourneyDetails(
        pickup: DriverJourneyPlace('Rainbow Street',
            LocationPoint(latitude: 31.9504, longitude: 35.9282)),
        destination: DriverJourneyPlace('Abdali Mall',
            LocationPoint(latitude: 31.9632, longitude: 35.9082)),
        stops: [
          DriverJourneyPlace('First Circle',
              LocationPoint(latitude: 31.9535, longitude: 35.9219)),
        ],
        passengerName: 'Omar A.',
        arrivedAt: DateTime.now().toUtc().subtract(const Duration(seconds: 84)),
      );

  @override
  Future<Map<String, Object?>?> readJourneyVehicle(String vehicleId) async => {
        'id': vehicleId,
        'driver_id': driver,
        'is_active': true,
      };

  @override
  Future<void> advanceCashTrip(
    CanonicalDriverTrip trip,
    DriverTripLifecycleStatus next,
    String key,
  ) async {
    transitions.add((trip.id, trip.version, next, key));
    await beforeTransition?.call();
    this.trip = {...this.trip!, 'status': next.backendValue, 'version': trip.version + 1};
    if (next == DriverTripLifecycleStatus.cancelledByDriver) {
      availability = {
        ...availability!,
        'state': 'offline',
        'vehicle_id': null,
        'active_trip_id': null,
        'version': 5,
      };
    }
  }
}
