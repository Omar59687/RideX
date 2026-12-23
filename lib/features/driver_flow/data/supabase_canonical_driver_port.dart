import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/services/supabase/auth_service.dart';
import 'package:ridex/core/services/supabase/supabase_initialization_provenance.dart';
import 'canonical_driver_repository.dart';
import 'canonical_driver_offer_discovery_port.dart';
import 'driver_trip_journey_port.dart';
import '../domain/driver_flow_contract.dart';

/// Unmounted normal-user SDK adapter. Reuses application provenance, approved
/// backend identity and AuthService's single-client/epoch binding. Never creates
/// an SDK client, signs in, handles credentials or calls service-only matching.
final class SupabaseCanonicalDriverPort
    implements DriverHomePort, DriverTripJourneyPort {
  SupabaseCanonicalDriverPort._(
      this._access, this._binding, this._clientIdentity,
      {required bool ownsBinding})
      : _ownsBinding = ownsBinding;

  factory SupabaseCanonicalDriverPort.create({
    required VerifiedSupabaseDriverAccess access,
    required AuthService auth,
  }) {
    final client = access.client;
    if (client == null) throw StateError('Driver access is unavailable.');
    return SupabaseCanonicalDriverPort._(
      access,
      auth.driverBinding(access),
      client,
      ownsBinding: true,
    );
  }

  factory SupabaseCanonicalDriverPort.borrow({
    required VerifiedSupabaseDriverAccess access,
    required SupabaseDriverAuthorityBinding binding,
  }) {
    final client = access.client;
    if (client == null || !binding.belongsTo(access)) {
      throw StateError('Driver access is unavailable.');
    }
    return SupabaseCanonicalDriverPort._(
      access,
      binding,
      client,
      ownsBinding: false,
    );
  }

  final VerifiedSupabaseDriverAccess _access;
  final SupabaseDriverAuthorityBinding _binding;
  final Object _clientIdentity;
  final bool _ownsBinding;
  bool _disposed = false;

  @override
  DriverAuthorityOwner get currentOwner => _binding.currentOwner;

  @override
  Object? get sessionIdentity =>
      _disposed ? null : _access.client?.auth.currentSession;

  @override
  Future<void> dispose() async {
    _disposed = true;
    if (_ownsBinding) await _binding.dispose();
  }

  void _check(DriverAuthorityOwner owner, Object? session) {
    if (_disposed ||
        !owner.isUsable ||
        session == null ||
        !identical(_access.client, _clientIdentity) ||
        !currentOwner.isUsable ||
        !owner.sameOwner(currentOwner) ||
        !identical(sessionIdentity, session)) {
      throw StateError('Driver authority is unavailable.');
    }
  }

  @override
  Future<Map<String, Object?>?> readUser(String driverId) =>
      _binding.readUser(driverId);
  @override
  Future<Map<String, Object?>?> readDriverProfile(String driverId) =>
      _binding.readDriverProfile(driverId);

  @override
  Future<Map<String, Object?>?> readAvailability() => _read(
        'driver_availability',
        'driver_id,state,vehicle_id,reserved_booking_request_id,active_trip_id,version',
      );

  static const _offerColumns =
      'id,driver_id,booking_request_id,fare_quote_id,vehicle_id,status,version,expires_at,offered_at,created_at';
  static const _tripColumns =
      'id,driver_id,rider_id,booking_request_id,fare_quote_id,vehicle_id,status,version,payment_method,pickup,destination,trip_stops(sequence,location,label,reached_at,reached_by)';

  @override
  Future<List<Map<String, Object?>>> readOfferedRows(DateTime after) async {
    final owner = currentOwner;
    final session = sessionIdentity;
    _check(owner, session);
    try {
      final rows = await _access.client!
          .from('driver_match_offers')
          .select(_offerColumns)
          .eq('driver_id', owner.driverId!)
          .eq('status', 'offered')
          .gt('expires_at', 'now')
          .order('expires_at', ascending: true)
          .order('id', ascending: true)
          .limit(CanonicalDriverOfferDiscoveryPort.rowLimit);
      _check(owner, session);
      // PostgreSQL resolves 'now' in the authenticated SELECT. Device wall
      // time is neither an expiry authority nor a reason to extend a lease.
      return [
        for (final row in rows) {...row, '_serverLive': true}
      ];
    } on Object {
      throw StateError('Canonical Driver discovery is unavailable.');
    }
  }

  @override
  Future<Map<String, Object?>?> readOffer(String offerId) async {
    final owner = currentOwner;
    final session = sessionIdentity;
    _check(owner, session);
    final row =
        await _read('driver_match_offers', _offerColumns, 'id', offerId, true);
    if (row != null) return {...row, '_serverLive': row['status'] == 'offered'};
    // A filtered read alone proves nothing. Verify the exact owned row again
    // to distinguish a passed deadline from lost access or a racing commit.
    _check(owner, session);
    final late =
        await _read('driver_match_offers', _offerColumns, 'id', offerId);
    _check(owner, session);
    return late == null ? null : {...late, '_serverLive': false};
  }

  @override
  Future<Map<String, Object?>?> readBooking(String bookingId) async {
    const base = 'id,fare_quote_id,status,payment_method';
    final owner = currentOwner;
    final session = sessionIdentity;
    try {
      return await _read(
          'booking_requests',
          '$base,pickup,destination,booking_stops(sequence,location,label),'
              'quote:fare_quotes!booking_requests_current_fare_quote_fk(id,booking_request_id,currency,fixed_fare_fils)',
          'id',
          bookingId);
    } on StateError {
      // Deployments without embedded relationships can still verify Cash.
      _check(owner, session);
      return _read('booking_requests', base, 'id', bookingId);
    }
  }

  @override
  Future<Map<String, Object?>?> readTrip(String tripId) =>
      _read('trips', _tripColumns, 'id', tripId);
  @override
  Future<Map<String, Object?>?> readTripForBooking(String bookingId) =>
      _read('trips', _tripColumns, 'booking_request_id', bookingId);

  @override
  Future<DriverOfferDetails?> readOfferDetails(
      CanonicalDriverOffer offer) async {
    if (offer.driverId != currentOwner.driverId) return null;
    final booking = await readBooking(offer.bookingId);
    final context = OfferContext.fromBooking(offer, booking);
    if (context?.pickup == null ||
        context?.destination == null ||
        context?.pickupPoint == null ||
        context?.destinationPoint == null ||
        context?.fareFils == null) {
      return null;
    }
    return DriverOfferDetails(
      pickup: context!.pickup!,
      destination: context.destination!,
      pickupPoint: context.pickupPoint!,
      destinationPoint: context.destinationPoint!,
      fareFils: context.fareFils!,
    );
  }

  @override
  Future<void> setAvailability(
    DriverFlowAvailability expected,
    bool online,
  ) async {
    final owner = currentOwner;
    final session = sessionIdentity;
    _check(owner, session);
    if (expected.state == DriverAvailabilityState.reserved ||
        expected.state == DriverAvailabilityState.onTrip ||
        (online && expected.vehicleId == null)) {
      throw StateError('Availability cannot be changed in this state.');
    }
    try {
      await _access.client!.rpc('driver_set_availability', params: {
        'requested_state': online ? 'available' : 'offline',
        'requested_vehicle_id': online ? expected.vehicleId : null,
        'expected_version': expected.version,
      }).timeout(const Duration(seconds: 12));
      _check(owner, session);
    } on Object {
      _check(owner, session);
      throw StateError('Availability update is unconfirmed.');
    }
  }

  @override
  Future<DriverJourneyDetails?> readJourney(CanonicalDriverTrip trip) async {
    if (trip.driverId != currentOwner.driverId) return null;
    final row = await readTrip(trip.id);
    if (row == null || row['version'] != trip.version) return null;
    return DriverJourneyDetails(
      pickup:
          DriverJourneyPlace(trip.pickupLabel ?? 'Pickup', trip.pickupPoint),
      destination: DriverJourneyPlace(
        trip.destinationLabel ?? 'Destination',
        trip.destinationPoint,
      ),
      stops: trip.stops
          .map((stop) => DriverJourneyPlace(
                stop.label ?? 'Stop ${stop.sequence}',
                stop.point,
              ))
          .toList(growable: false),
    );
  }

  @override
  Future<Map<String, Object?>?> readJourneyVehicle(String vehicleId) async {
    if (vehicleId.isEmpty || vehicleId.length > 128) return null;
    final row = await _read(
        'vehicles', 'id,make,model,color,vehicle_type_code', 'id', vehicleId);
    return row == null ? null : Map<String, Object?>.from(row);
  }

  Future<Map<String, Object?>?> _read(
    String table,
    String columns, [
    String? column,
    String? id,
    bool liveOrTerminal = false,
  ]) async {
    final owner = currentOwner;
    final session = sessionIdentity;
    _check(owner, session);
    final client = _access.client!;
    var query = client.from(table).select(columns);
    // Bookings have no driver_id column. Participant RLS authorizes the exact
    // locator; the repository verifies its relationship to the owned offer.
    if (table != 'booking_requests') {
      query = query.eq('driver_id', owner.driverId!);
    }
    if (liveOrTerminal) {
      query = query.or('status.neq.offered,expires_at.gt.now');
    }
    if (column != null) query = query.eq(column, id!);
    try {
      final row = await query.maybeSingle();
      _check(owner, session);
      return row;
    } on Object {
      // No raw backend error, token or row is retained in public state.
      throw StateError('Canonical Driver read is unavailable.');
    }
  }

  @override
  Future<Object?> acceptOffer(String offerId, int version, String key) =>
      _command('driver_transition_trip', {
        'target_id': offerId,
        'requested_status': 'accepted',
        'expected_version': version,
        'idempotency_key': key,
      });

  @override
  Future<Object?> declineOffer(String offerId, int version, String key) =>
      _command('driver_decline_match_offer', {
        'target_offer_id': offerId,
        'expected_offer_version': version,
        'idempotency_key': key,
      });

  /// Only intermediate Cash Trip actions are exposed here. Completion keeps
  /// using the separate coordinator and its durable command journal.
  @override
  Future<void> advanceCashTrip(CanonicalDriverTrip trip,
      DriverTripLifecycleStatus next, String key) async {
    if (trip.driverId != currentOwner.driverId ||
        (next != DriverTripLifecycleStatus.driverArriving &&
            next != DriverTripLifecycleStatus.driverArrived &&
            next != DriverTripLifecycleStatus.inProgress)) {
      throw StateError('Unsupported Driver trip action.');
    }
    await _command('driver_transition_trip', {
      'target_id': trip.id,
      'requested_status': next.backendValue,
      'expected_version': trip.version,
      'idempotency_key': key,
    });
  }

  @override
  Future<Object?> reachTripStop(
          String tripId, int sequence, int version, String key) =>
      _command('driver_reach_trip_stop', {
        'target_trip_id': tripId,
        'target_sequence': sequence,
        'expected_version': version,
        'idempotency_key': key,
      });

  Future<Object?> _command(String name, Map<String, Object?> params) async {
    final owner = currentOwner;
    final session = sessionIdentity;
    _check(owner, session);
    try {
      final response = await _access.client!.rpc(name, params: params);
      _check(owner, session);
      return response;
    } on Object {
      // Any ambiguous write is reconciled by authenticated canonical reads.
      // No automatic SDK RPC retry or command-response assignment projection.
      throw StateError('Canonical Driver command outcome is unresolved.');
    }
  }
}
