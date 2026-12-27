import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/location_point.dart';
import '../domain/driver_flow_contract.dart';
import 'driver_offer_command_journal.dart';
import 'driver_trip_journey_port.dart';
import '../domain/driver_trip_transition_policy.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/services/supabase/auth_service.dart';
import 'package:ridex/core/services/supabase/supabase_initialization_provenance.dart';
import 'canonical_driver_repository.dart';
import 'canonical_driver_offer_discovery_port.dart';

/// A minimal, authorized display projection of a currently offered Cash ride.
final class DriverOfferDetails {
  const DriverOfferDetails({
    required this.pickup,
    required this.destination,
    required this.pickupPoint,
    required this.destinationPoint,
    required this.fareFils,
    this.stops = const [],
  });

  final String pickup, destination;
  final LocationPoint pickupPoint, destinationPoint;
  final int fareFils;
  final List<DriverJourneyPlace> stops;
}

abstract interface class DriverHomePort
    implements CanonicalDriverPort, CanonicalDriverOfferDiscoveryPort {
  Future<DriverOfferDetails?> readOfferDetails(CanonicalDriverOffer offer);
  Future<void> setAvailability(
      DriverFlowAvailability availability, bool online);
  Future<void> dispose();
}

/// Normal-user SDK adapter. Reuses application provenance, approved
/// backend identity and AuthService's single-client/epoch binding. Never creates
/// an SDK client, signs in, handles credentials or calls service-only matching.
final class SupabaseCanonicalDriverPort
    implements
        DriverHomePort,
        DriverTripJourneyPort,
        CanonicalTripStopCommandPort {
  SupabaseCanonicalDriverPort._(
      this._access, this._binding, this._clientIdentity,
      {required bool ownsBinding, DriverOfferCommandJournal? offerJournal})
      : _ownsBinding = ownsBinding,
        _offerJournal = offerJournal;

  factory SupabaseCanonicalDriverPort.create({
    required VerifiedSupabaseDriverAccess access,
    required AuthService auth,
    DriverOfferCommandJournal? offerJournal,
  }) {
    final client = access.client;
    if (client == null) throw StateError('Driver access is unavailable.');
    return SupabaseCanonicalDriverPort._(
      access,
      auth.driverBinding(access),
      client,
      ownsBinding: true,
      offerJournal: offerJournal,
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
  final DriverOfferCommandJournal? _offerJournal;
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
      'id,driver_id,booking_request_id,fare_quote_id,vehicle_id,status,version,offered_at,expires_at';
  static const _tripColumns =
      'id,driver_id,rider_id,booking_request_id,fare_quote_id,vehicle_id,status,version,payment_method,trip_stops(sequence,location,label,reached_at,reached_by)';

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
  Future<Map<String, Object?>?> readBooking(String bookingId) => _read(
        'booking_requests',
        'id,fare_quote_id,status,payment_method',
        'id',
        bookingId,
      );
  @override
  Future<Map<String, Object?>?> readTrip(String tripId) =>
      _read('trips', _tripColumns, 'id', tripId);
  @override
  Future<Map<String, Object?>?> readTripForBooking(String bookingId) =>
      _read('trips', _tripColumns, 'booking_request_id', bookingId);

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
  Future<DriverOfferDetails?> readOfferDetails(
      CanonicalDriverOffer offer) async {
    final owner = currentOwner;
    final session = sessionIdentity;
    _check(owner, session);
    if (owner.driverId?.toLowerCase() != offer.driverId ||
        !DateTime.now().toUtc().isBefore(offer.expiresAt)) {
      return null;
    }
    final client = _access.client!;
    final booking = await client
        .from('booking_requests')
        .select(
            'id, fare_quote_id, status, payment_method, pickup, destination')
        .eq('id', offer.bookingId)
        .maybeSingle();
    _check(owner, session);
    if (booking == null ||
        booking['fare_quote_id'] != offer.quoteId ||
        booking['status'] != 'searching' ||
        booking['payment_method'] != 'cash') {
      return null;
    }
    final quote = await client
        .from('fare_quotes')
        .select('fixed_fare_fils, currency')
        .eq('id', offer.quoteId)
        .eq('booking_request_id', offer.bookingId)
        .eq('status', 'locked')
        .maybeSingle();
    _check(owner, session);
    final latest = await readOffer(offer.id);
    _check(owner, session);
    final fare = quote?['fixed_fare_fils'];
    if (latest?['status'] != 'offered' ||
        latest?['version'] != offer.version ||
        latest?['booking_request_id'] != offer.bookingId ||
        latest?['fare_quote_id'] != offer.quoteId ||
        latest?['vehicle_id'] != offer.vehicleId ||
        !DateTime.now().toUtc().isBefore(offer.expiresAt) ||
        quote?['currency'] != 'JOD' ||
        fare is! int ||
        fare < 0) {
      return null;
    }
    final pickup = booking['pickup'] as Map;
    final destination = booking['destination'] as Map;
    LocationPoint point(Map place) => LocationPoint(
          latitude: (place['latitude'] as num).toDouble(),
          longitude: (place['longitude'] as num).toDouble(),
        );
    String label(Map place) => (place['label'] as String).trim();
    if (label(pickup).isEmpty || label(destination).isEmpty) return null;
    List<DriverJourneyPlace> parsedStops = const [];
    try {
      final stopRows = await client
          .from('booking_stops')
          .select('sequence,location,label')
          .eq('booking_request_id', offer.bookingId)
          .order('sequence', ascending: true);
      parsedStops = [
        for (final row in stopRows)
          if (row['location'] is Map)
            DriverJourneyPlace(
              ((row['label'] ?? (row['location'] as Map)['label']) as String? ??
                      '')
                  .trim(),
              point(row['location'] as Map),
            ),
      ];
    } on Object {
      // Fall back safely to no stops without breaking offer display.
      parsedStops = const [];
    }
    _check(owner, session);
    return DriverOfferDetails(
      pickup: label(pickup),
      destination: label(destination),
      pickupPoint: point(pickup),
      destinationPoint: point(destination),
      fareFils: fare,
      stops: List.unmodifiable(parsedStops),
    );
  }

  @override
  Future<void> setAvailability(
      DriverFlowAvailability availability, bool online) async {
    final owner = currentOwner;
    final session = sessionIdentity;
    _check(owner, session);
    final expected = online
        ? DriverAvailabilityState.offline
        : DriverAvailabilityState.available;
    if (availability.state != expected) {
      throw StateError('Availability cannot be changed.');
    }
    String? vehicleId;
    if (online) {
      final vehicle = await _access.client!
          .from('vehicles')
          .select('id')
          .eq('driver_id', owner.driverId!)
          .eq('is_active', true)
          .maybeSingle();
      _check(owner, session);
      final id = vehicle?['id'];
      if (id is! String || !isCanonicalTripId(id)) {
        throw StateError('An active owned vehicle is required.');
      }
      vehicleId = id;
    }
    await _command('driver_set_availability', {
      'requested_state': online ? 'available' : 'offline',
      'requested_vehicle_id': vehicleId,
      'expected_version': availability.version,
    });
    _check(owner, session);
  }

  @override
  Future<Object?> acceptOffer(String offerId, int version, String key) =>
      _decideOffer(offerId, version, key, accept: true);

  @override
  Future<Object?> declineOffer(String offerId, int version, String key) =>
      _decideOffer(offerId, version, key, accept: false);

  Future<Object?> _decideOffer(String id, int version, String key,
      {required bool accept}) async {
    final owner = currentOwner;
    final session = sessionIdentity;
    _check(owner, session);
    final journal = _offerJournal;
    if (journal != null) {
      await journal
          .reserve(_access.backend, owner.driverId!, id, version, key, accept)
          .timeout(const Duration(seconds: 6));
      _check(owner, session);
      final latest = await readOffer(id).timeout(const Duration(seconds: 4));
      _check(owner, session);
      final expiry = DateTime.tryParse(latest?['expires_at'] as String? ?? '');
      if (latest == null ||
          latest['id'] != id ||
          latest['driver_id'] != owner.driverId ||
          expiry == null) {
        throw StateError('Original offer is no longer actionable.');
      }
      if (latest['status'] == 'expired' ||
          (latest['status'] == 'offered' &&
              !(latest['_serverLive'] as bool? ??
                  DateTime.now().toUtc().isBefore(expiry)))) {
        throw const OfferExpiredBeforeDispatch();
      }
      if (latest['status'] != 'offered' || latest['version'] != version) {
        throw StateError('Original offer changed.');
      }
    }
    return _command(
      accept ? 'driver_transition_trip' : 'driver_decline_match_offer',
      {
        (accept ? 'target_id' : 'target_offer_id'): id,
        if (accept) 'requested_status': 'accepted',
        (accept ? 'expected_version' : 'expected_offer_version'): version,
        'idempotency_key': key,
      },
    );
  }

  @override
  Future<Map<String, Object?>?> readJourneyVehicle(String vehicleId) =>
      _read('vehicles', 'id,driver_id,is_active', 'id', vehicleId);

  @override
  Future<DriverJourneyDetails?> readJourney(CanonicalDriverTrip trip) async {
    final owner = currentOwner;
    final session = sessionIdentity;
    _check(owner, session);
    if (trip.driverId != owner.driverId) return null;
    final client = _access.client!;
    final row = await client
        .from('trips')
        .select(
            'pickup,destination,driver_arrived_at,version,current_fare_fils')
        .eq('id', trip.id)
        .eq('driver_id', trip.driverId)
        .eq('version', trip.version)
        .maybeSingle();
    _check(owner, session);
    if (row == null) return null;
    final stops = await client
        .from('trip_stops')
        .select('location,label,sequence')
        .eq('trip_id', trip.id)
        .order('sequence');
    _check(owner, session);
    final latest = await readTrip(trip.id);
    _check(owner, session);
    if (latest?['version'] != trip.version ||
        latest?['status'] != trip.status.backendValue) {
      return null;
    }
    DriverJourneyPlace place(Object? value, [Object? explicitLabel]) {
      final location = value as Map<String, dynamic>;
      return DriverJourneyPlace(
        ((explicitLabel ?? location['label']) as String? ?? '').trim(),
        LocationPoint(
          latitude: (location['latitude'] as num).toDouble(),
          longitude: (location['longitude'] as num).toDouble(),
        ),
      );
    }

    String? nonEmpty(Object? value) {
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    String? passengerName;
    String? passengerPhone;
    String? passengerEmail;
    try {
      final contact = await client.rpc(
        'driver_active_trip_rider_contact',
        params: {'target_trip_id': trip.id},
      );
      _check(owner, session);
      final Map<Object?, Object?>? record = switch (contact) {
        final Map<Object?, Object?> map => map,
        final List<Object?> list when list.isNotEmpty && list.first is Map =>
          list.first as Map<Object?, Object?>,
        _ => null,
      };
      if (record != null) {
        passengerName = nonEmpty(record['display_name']) ??
            nonEmpty(record['full_name']) ??
            nonEmpty(record['name']) ??
            nonEmpty(record['passenger_name']) ??
            nonEmpty(record['rider_name']);
        passengerPhone = nonEmpty(record['phone']) ??
            nonEmpty(record['phone_number']) ??
            nonEmpty(record['passenger_phone']) ??
            nonEmpty(record['rider_phone']);
        passengerEmail = nonEmpty(record['email']) ??
            nonEmpty(record['passenger_email']) ??
            nonEmpty(record['rider_email']);
      }
    } on Object {
      // Degrade gracefully when the rider contact RPC is unavailable.
    }
    final arrival = row['driver_arrived_at'];
    return DriverJourneyDetails(
      pickup: place(row['pickup']),
      destination: place(row['destination']),
      arrivedAt: arrival is String ? DateTime.tryParse(arrival)?.toUtc() : null,
      currentFareFils: row['current_fare_fils'] is int
          ? row['current_fare_fils'] as int
          : null,
      stops: [for (final stop in stops) place(stop['location'], stop['label'])],
      passengerName: passengerName,
      passengerPhone: passengerPhone,
      passengerEmail: passengerEmail,
    );
  }

  /// Completion stays with the separate coordinator and durable journal.
  @override
  Future<void> advanceCashTrip(CanonicalDriverTrip trip,
      DriverTripLifecycleStatus next, String key) async {
    if (trip.driverId != currentOwner.driverId ||
        next == DriverTripLifecycleStatus.completed ||
        !DriverTripTransitionPolicy.allows(trip.status, next)) {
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
    String tripId,
    int sequence,
    int version,
    String key,
  ) =>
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
