import 'dart:async';
import 'dart:developer' as developer;

import '../domain/driver_trip_transition_policy.dart';

import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/repositories/driver_eligibility_repository.dart';
import 'package:ridex/features/driver_flow/domain/driver_flow_contract.dart';
import 'canonical_driver_offer_discovery_port.dart';

/// Borrowed, authenticated access. IDs locate rows; they never grant access.
/// Implementations must use the same normal-user client for eligibility, reads
/// and commands. A missing delivery adapter must not invent offer observations.
abstract interface class CanonicalDriverPort
    implements DriverEligibilityTransport {
  Object? get sessionIdentity;
  Future<Map<String, Object?>?> readAvailability();
  Future<Map<String, Object?>?> readOffer(String offerId);
  Future<Map<String, Object?>?> readBooking(String bookingId);
  Future<Map<String, Object?>?> readTrip(String tripId);
  Future<Map<String, Object?>?> readTripForBooking(String bookingId);
  Future<Object?> acceptOffer(String offerId, int version, String key);
  Future<Object?> declineOffer(String offerId, int version, String key);
  Future<Object?> reachTripStop(
      String tripId, int sequence, int version, String key);
}

abstract interface class DriverHomePort
    implements CanonicalDriverPort, CanonicalDriverOfferDiscoveryPort {
  Future<DriverOfferDetails?> readOfferDetails(CanonicalDriverOffer offer);
  Future<void> setAvailability(DriverFlowAvailability expected, bool online);
  Future<void> dispose();
}

final class DriverOfferDetails {
  const DriverOfferDetails({
    required this.pickup,
    required this.destination,
    required this.pickupPoint,
    required this.destinationPoint,
    required this.fareFils,
  });

  final String pickup;
  final String destination;
  final LocationPoint pickupPoint;
  final LocationPoint destinationPoint;
  final int fareFils;
}

final class CanonicalTripStop {
  const CanonicalTripStop(
      {required this.sequence,
      required this.label,
      required this.reached,
      required this.point});
  final int sequence;
  final String? label;
  final bool reached;
  final LocationPoint point;
}

enum CanonicalDriverOutcome {
  observed,
  accepted,
  declined,
  rejected,
  expired,
  stale,
  unauthorized,
  unavailable,
  unknown,
  unsupported,
}

/// Raised only before RPC handoff, after the durable reservation and an
/// exact authenticated deadline check. Transport failures cannot imply this.
final class OfferExpiredBeforeDispatch implements Exception {
  const OfferExpiredBeforeDispatch();
}

enum CanonicalOfferDecision { accept, decline }

/// Never log locators, route data, RPC payloads, keys or error text.
enum OfferTiming {
  created,
  discovered,
  displayed,
  accept,
  response,
  responseLost
}

void recordOfferTiming(OfferTiming event, DateTime instant) {
  developer.log('${event.name} ${instant.toUtc().toIso8601String()}',
      name: 'RideX.offer');
}

final class OfferContext {
  OfferContext._(
    this.pickup,
    this.destination,
    this.stops,
    this.fare,
    this.pickupPoint,
    this.destinationPoint,
    this.fareFils,
  );
  final String? pickup, destination, fare;
  final List<String> stops;
  final LocationPoint? pickupPoint, destinationPoint;
  final int? fareFils;

  static OfferContext? fromBooking(
      CanonicalDriverOffer offer, Map<String, Object?>? row) {
    if (row == null ||
        row['id'] != offer.bookingId ||
        row['fare_quote_id'] != offer.quoteId ||
        row['payment_method'] != 'cash' ||
        row['status'] != 'searching') {
      return null;
    }
    String? label(Object? value) {
      if (value is Map) value = value['label'];
      if (value is! String || value.trim().isEmpty || value.length > 200) {
        return null;
      }
      return value.trim();
    }

    LocationPoint? point(Object? value) {
      if (value is! Map ||
          value['latitude'] is! num ||
          value['longitude'] is! num) {
        return null;
      }
      final latitude = (value['latitude'] as num).toDouble();
      final longitude = (value['longitude'] as num).toDouble();
      if (!latitude.isFinite ||
          !longitude.isFinite ||
          latitude < -90 ||
          latitude > 90 ||
          longitude < -180 ||
          longitude > 180) {
        return null;
      }
      return LocationPoint(latitude: latitude, longitude: longitude);
    }

    final ordered = <int, String>{};
    final stops = row['booking_stops'];
    if (stops is List && stops.length <= 3) {
      for (final stop in stops.whereType<Map>()) {
        final sequence = stop['sequence'];
        final text = label(stop['location']) ?? label(stop['label']);
        if (sequence is int && sequence >= 1 && sequence <= 3 && text != null) {
          ordered[sequence] = text;
        }
      }
    }
    final quote = row['quote'];
    String? fare;
    int? fareFils;
    if (quote is Map &&
        quote['id'] == offer.quoteId &&
        quote['booking_request_id'] == offer.bookingId &&
        quote['currency'] == 'JOD') {
      final fils = quote['fixed_fare_fils'];
      if (fils is int && fils >= 0) {
        fareFils = fils;
        fare = '${(fils / 1000).toStringAsFixed(3)} JOD';
      }
    }
    return OfferContext._(
        label(row['pickup']),
        label(row['destination']),
        List.unmodifiable([
          for (final index in ordered.keys.toList()..sort()) ordered[index]!
        ]),
        fare,
        point(row['pickup']),
        point(row['destination']),
        fareFils);
  }
}

final class CanonicalDriverOffer {
  CanonicalDriverOffer._(Map<String, Object?> row)
      : _serverLive = row['_serverLive'] as bool?,
        id = _id(row['id']),
        driverId = _id(row['driver_id']),
        bookingId = _id(row['booking_request_id']),
        quoteId = _id(row['fare_quote_id']),
        vehicleId = _id(row['vehicle_id']),
        version = _version(row['version']),
        status = _text(row['status']),
        offeredAt = row['offered_at'] == null ? null : _date(row['offered_at']),
        expiresAt = _date(row['expires_at']) {
    if (!{'offered', 'accepted', 'declined', 'expired', 'cancelled'}
        .contains(status)) {
      throw const FormatException('Invalid canonical offer.');
    }
  }
  final String id, driverId, bookingId, quoteId, vehicleId, status;
  final int version;
  final DateTime? offeredAt;
  final DateTime expiresAt;
  final bool? _serverLive;
  OfferContext? _context;
  OfferContext? get context => _context;
  bool expiredAt(DateTime now) =>
      status == 'expired' ||
      (status == 'offered' &&
          !(_serverLive ?? now.toUtc().isBefore(expiresAt)));

  bool _sameJourney(CanonicalDriverOffer other) =>
      id == other.id &&
      driverId == other.driverId &&
      bookingId == other.bookingId &&
      quoteId == other.quoteId &&
      vehicleId == other.vehicleId &&
      expiresAt == other.expiresAt;
}

final class CanonicalDriverTrip {
  CanonicalDriverTrip._(Map<String, Object?> row)
      : id = _id(row['id']),
        driverId = _id(row['driver_id']),
        riderId = _id(row['rider_id']),
        bookingId = _id(row['booking_request_id']),
        quoteId = _id(row['fare_quote_id']),
        vehicleId = _id(row['vehicle_id']),
        version = _version(row['version']),
        status =
            DriverTripLifecycleStatus.fromBackendValue(_text(row['status'])),
        stops = _tripStops(row['trip_stops']),
        pickupLabel = _locationText(row['pickup']),
        destinationLabel = _locationText(row['destination']),
        pickupPoint = _locationPoint(row['pickup']),
        destinationPoint = _locationPoint(row['destination']) {
    if (row['payment_method'] != 'cash') {
      throw const FormatException('Only canonical Cash reads are supported.');
    }
  }
  final String id, driverId, riderId, bookingId, quoteId, vehicleId;
  final int version;
  final DriverTripLifecycleStatus status;
  final List<CanonicalTripStop> stops;
  final String? pickupLabel, destinationLabel;
  final LocationPoint pickupPoint, destinationPoint;
}

String? _locationLabel(Object? value) {
  if (value is Map) {
    final label = value['label'];
    if (label is String && label.trim().isNotEmpty) return label.trim();
  }
  return null;
}

String? _locationText(Object? value) {
  final label = _locationLabel(value);
  if (label != null) return label;
  if (value is Map && value['latitude'] is num && value['longitude'] is num) {
    return '${(value['latitude'] as num).toStringAsFixed(5)}, '
        '${(value['longitude'] as num).toStringAsFixed(5)}';
  }
  return null;
}

LocationPoint _locationPoint(Object? value) {
  if (value is! Map ||
      value['latitude'] is! num ||
      value['longitude'] is! num) {
    throw const FormatException('Invalid canonical Trip location.');
  }
  return LocationPoint(
    latitude: (value['latitude'] as num).toDouble(),
    longitude: (value['longitude'] as num).toDouble(),
  );
}

List<CanonicalTripStop> _tripStops(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List || raw.length > 3) {
    throw const FormatException('Invalid Trip stops.');
  }
  final rows = raw.whereType<Map>().toList()
    ..sort((a, b) =>
        (a['sequence'] as int? ?? 0).compareTo(b['sequence'] as int? ?? 0));
  if (rows.length != raw.length) {
    throw const FormatException('Invalid Trip stops.');
  }
  final result = <CanonicalTripStop>[];
  for (var index = 0; index < rows.length; index++) {
    final row = rows[index];
    if (row['sequence'] != index + 1) {
      throw const FormatException('Trip stops are not contiguous.');
    }
    final reachedAt = row['reached_at'];
    final reachedBy = row['reached_by'];
    if ((reachedAt == null) != (reachedBy == null)) {
      throw const FormatException('Invalid stop confirmation.');
    }
    final label = row['label'] ?? _locationText(row['location']);
    result.add(CanonicalTripStop(
      sequence: index + 1,
      label: label is String ? label : null,
      reached: reachedAt != null,
      point: _locationPoint(row['location']),
    ));
  }
  return List.unmodifiable(result);
}

/// Revocable point-in-time read, not a UI authorization lease. A future host
/// must listen to shared auth invalidation and dispose all copied display data.
final class CanonicalDriverResult {
  CanonicalDriverResult._(this._outcome, this._current,
      {DriverFlowAvailability? availability,
      CanonicalDriverOffer? offer,
      CanonicalDriverTrip? trip})
      : _availability = availability,
        _offer = offer,
        _trip = trip;
  final CanonicalDriverOutcome _outcome;
  final bool Function() _current;
  final DriverFlowAvailability? _availability;
  final CanonicalDriverOffer? _offer;
  final CanonicalDriverTrip? _trip;
  CanonicalDriverOutcome get outcome =>
      _current() ? _outcome : CanonicalDriverOutcome.unauthorized;
  DriverFlowAvailability? get availability => _current() ? _availability : null;
  CanonicalDriverOffer? get offer => _current() ? _offer : null;
  CanonicalDriverTrip? get trip => _current() ? _trip : null;
}

/// Inactive preparation seam. Not a DriverFlowRepository: simulated B01-B06
/// results cannot become canonical authority. No runtime provider constructs it.
/// Writes require explicit reviewed composition; the default is read-only.
final class CanonicalDriverRepository {
  CanonicalDriverRepository(this._port,
      {this.offerCommandsEnabled = false,
      DateTime Function()? clock,
      this.readTimeout = const Duration(seconds: 10),
      this.commandTimeout = const Duration(seconds: 15)})
      : _owner = _port.currentOwner,
        _session = _port.sessionIdentity,
        _clock = clock ?? DateTime.now;

  final CanonicalDriverPort _port;
  final DriverAuthorityOwner _owner;
  final Object? _session;
  final DateTime Function() _clock;
  final bool offerCommandsEnabled;
  final Duration readTimeout, commandTimeout;
  bool _disposed = false;
  bool _revoked = false;
  _OfferAttempt? _attempt;
  final Map<String, CanonicalDriverOffer> _offers = {};
  final Map<String, CanonicalDriverTrip> _trips = {};
  final Set<String> _staleOffers = {};
  final Set<String> _closedOffers = {};

  // Only a definitive negative result permits a different offer. The original
  // identity remains retired for this owner, in addition to the durable journal.
  bool releaseResolvedOffer(String id) {
    final attempt = _attempt;
    if (!_current ||
        attempt?.offer.id != id ||
        attempt?.pending != null ||
        !const {
          CanonicalDriverOutcome.declined,
          CanonicalDriverOutcome.expired,
          CanonicalDriverOutcome.rejected
        }.contains(attempt?.result?.outcome)) {
      return false;
    }
    _closedOffers.add(id);
    _attempt = null;
    return true;
  }

  final Set<String> _staleTrips = {};

  bool get _current {
    try {
      return !_disposed &&
          !_revoked &&
          _owner.isUsable &&
          _session != null &&
          _port.currentOwner.isUsable &&
          _owner.sameOwner(_port.currentOwner) &&
          identical(_session, _port.sessionIdentity);
    } on Object {
      return false;
    }
  }

  void dispose() {
    _disposed = true;
    _offers.clear();
    _trips.clear();
  }

  CanonicalDriverResult _result(CanonicalDriverOutcome outcome,
          {DriverFlowAvailability? availability,
          CanonicalDriverOffer? offer,
          CanonicalDriverTrip? trip}) =>
      CanonicalDriverResult._(outcome, () => _current,
          availability: availability, offer: offer, trip: trip);

  Future<void> _authorize() async {
    _check();
    final eligibility = await DriverEligibilityRepository(_port)
        .validate()
        .timeout(readTimeout);
    _check();
    if (eligibility is! DriverEligible ||
        !_owner.sameOwner(eligibility.owner)) {
      if (eligibility is DriverIneligible &&
          eligibility.failure ==
              DriverEligibilityFailure.transportUnavailable) {
        throw const _Failure(CanonicalDriverOutcome.unavailable);
      }
      _revoked = true;
      throw const _Failure(CanonicalDriverOutcome.unauthorized);
    }
  }

  void _check() {
    if (!_current) {
      throw const _Failure(CanonicalDriverOutcome.unauthorized);
    }
  }

  Future<Map<String, Object?>?> _read(
      Future<Map<String, Object?>?> Function() action) async {
    _check();
    final row = await action().timeout(readTimeout);
    _check();
    return row;
  }

  Future<DriverFlowAvailability> _availability() async {
    final row = await _read(_port.readAvailability);
    if (row == null) throw const _Failure(CanonicalDriverOutcome.unavailable);
    if (_id(row['driver_id']) != _owner.driverId?.toLowerCase()) {
      throw const _Failure(CanonicalDriverOutcome.unauthorized);
    }
    final value = DriverFlowAvailability(
      state: DriverAvailabilityStateX.fromDatabase(_text(row['state'])),
      version: _version(row['version']),
      vehicleId: _nullableId(row['vehicle_id']),
      bookingId: _nullableId(row['reserved_booking_request_id']),
      tripId: _nullableId(row['active_trip_id']),
    );
    if (value.state == DriverAvailabilityState.offline &&
        value.vehicleId != null) {
      throw const FormatException('Invalid offline availability.');
    }
    return value;
  }

  Future<CanonicalDriverOffer> _offer(String id) async {
    if (_staleOffers.contains(id)) {
      throw const _Failure(CanonicalDriverOutcome.stale);
    }
    final row = await _read(() => _port.readOffer(id));
    if (row == null) throw const _Failure(CanonicalDriverOutcome.unavailable);
    final value = CanonicalDriverOffer._(row);
    if (value.id != id || value.driverId != _owner.driverId?.toLowerCase()) {
      throw const _Failure(CanonicalDriverOutcome.unauthorized);
    }
    final prior = _offers[id];
    if (prior != null &&
        (!prior._sameJourney(value) ||
            value.version < prior.version ||
            (value.version == prior.version && value.status != prior.status))) {
      _staleOffers.add(id);
      throw const _Failure(CanonicalDriverOutcome.stale);
    }
    _offers[id] = value;
    return value;
  }

  CanonicalDriverTrip _trip(Map<String, Object?> row) {
    final value = CanonicalDriverTrip._(row);
    if (value.driverId != _owner.driverId?.toLowerCase()) {
      throw const _Failure(CanonicalDriverOutcome.unauthorized);
    }
    if (_staleTrips.contains(value.id)) {
      throw const _Failure(CanonicalDriverOutcome.stale);
    }
    final prior = _trips[value.id];
    if (prior != null &&
        (value.bookingId != prior.bookingId ||
            value.quoteId != prior.quoteId ||
            value.vehicleId != prior.vehicleId ||
            value.riderId != prior.riderId ||
            value.version < prior.version ||
            (value.version == prior.version && value.status != prior.status))) {
      _staleTrips.add(value.id);
      throw const _Failure(CanonicalDriverOutcome.stale);
    }
    _trips[value.id] = value;
    return value;
  }

  /// Exact offer ID must come from a separately approved delivery owner.
  Future<CanonicalDriverResult> observe({String? offerId}) async {
    try {
      if (offerId != null) _id(offerId);
      await _authorize();
      final availability = await _availability();
      final offer =
          offerId == null ? null : await _offer(offerId.toLowerCase());
      if (offer != null &&
          offer.status == 'offered' &&
          !offer.expiredAt(_clock()) &&
          availability.bookingId == offer.bookingId &&
          availability.vehicleId == offer.vehicleId) {
        try {
          final booking = await _read(() => _port.readBooking(offer.bookingId));
          offer._context = OfferContext.fromBooking(offer, booking);
        } on Object {
          _check(); // Context is optional, authority is not.
        }
      }
      await _authorize();
      return _result(CanonicalDriverOutcome.observed,
          availability: availability, offer: offer);
    } on Object catch (error) {
      return _failure(error);
    }
  }

  Future<CanonicalDriverResult> readTrip(String tripId,
      {int? expectedVersion}) async {
    try {
      final id = _id(tripId);
      await _authorize();
      final row = await _read(() => _port.readTrip(id));
      if (row == null) return _result(CanonicalDriverOutcome.unavailable);
      final trip = _trip(row);
      if (trip.id != id) return _result(CanonicalDriverOutcome.unauthorized);
      if (expectedVersion != null && trip.version != expectedVersion) {
        return _result(CanonicalDriverOutcome.stale);
      }
      await _authorize();
      return _result(CanonicalDriverOutcome.observed, trip: trip);
    } on Object catch (error) {
      return _failure(error);
    }
  }

  Future<CanonicalDriverResult> reachTripStop(
      CanonicalDriverTrip trip, int sequence, String key) async {
    try {
      _check();
      if (trip.driverId != _owner.driverId?.toLowerCase() ||
          sequence < 1 ||
          sequence > trip.stops.length ||
          trip.status != DriverTripLifecycleStatus.inProgress ||
          trip.stops.take(sequence - 1).any((stop) => !stop.reached) ||
          trip.stops[sequence - 1].reached) {
        return _result(CanonicalDriverOutcome.rejected);
      }
      await _authorize();
      await (_port
          .reachTripStop(trip.id, sequence, trip.version, key)
          .timeout(commandTimeout));
      _check();
    } on Object {
      // A response can be lost after commit. Reconcile this exact Trip once;
      // this method never replays the mutation.
    }
    return readTrip(trip.id);
  }

  /// Scope health hints to this exact SDK/authority lifetime; never a lease.
  bool matchesPresentationAuthority(
          DriverAuthorityOwner owner, Object session) =>
      _current && _owner.sameOwner(owner) && identical(_session, session);

  /// C04 read-only restoration. Availability discovers assignment; a previously
  /// verified or journal ID is merely an exact reread locator, never authority.
  Future<CanonicalDriverResult> restoreActiveTrip({
    CanonicalDriverTrip? pinned,
    String? recoveryTripId,
  }) async {
    try {
      await _authorize();
      final before = await _availability();
      final id = pinned?.id ??
          before.tripId ??
          (recoveryTripId == null ? null : _id(recoveryTripId));
      if (id == null) {
        final after = await _availability();
        await _authorize();
        if (before.version != after.version ||
            before.state != after.state ||
            before.tripId != after.tripId ||
            before.vehicleId != after.vehicleId) {
          return _result(CanonicalDriverOutcome.stale);
        }
        return _result(CanonicalDriverOutcome.observed, availability: after);
      }
      final read = await readTrip(id);
      if (read.outcome != CanonicalDriverOutcome.observed) return read;
      final trip = read.trip!;
      final after = await _availability();
      await _authorize();
      if (pinned != null &&
          (trip.id != pinned.id ||
              trip.bookingId != pinned.bookingId ||
              trip.quoteId != pinned.quoteId ||
              trip.riderId != pinned.riderId ||
              trip.vehicleId != pinned.vehicleId ||
              trip.version < pinned.version ||
              (_restorationTerminal(pinned.status) &&
                  trip.status != pinned.status) ||
              (!_restorationTerminal(trip.status) &&
                  trip.status.index < pinned.status.index))) {
        _staleTrips.add(id);
        return _result(CanonicalDriverOutcome.stale);
      }
      if (_restorationTerminal(trip.status)) {
        return _result(CanonicalDriverOutcome.observed, trip: trip);
      }
      bool assigned(DriverFlowAvailability value) =>
          value.state == DriverAvailabilityState.onTrip &&
          value.tripId == trip.id &&
          value.vehicleId == trip.vehicleId &&
          value.bookingId == null;
      if (!assigned(before) ||
          !assigned(after) ||
          before.version != after.version) {
        return _result(CanonicalDriverOutcome.stale);
      }
      return _result(CanonicalDriverOutcome.observed,
          availability: after, trip: trip);
    } on Object catch (error) {
      return _failure(error);
    }
  }

  /// Read-only C01 preflight. An observed result is not a dispatch lease.
  /// Reuses authenticated reads; never stages, generates a key or invokes RPC.
  /// C02 must revalidate at dispatch through the existing completion owner.
  Future<CanonicalDriverResult> inspectTransition({
    required String tripId,
    required int expectedVersion,
    required DriverTripLifecycleStatus requestedStatus,
  }) async {
    try {
      final id = _id(tripId);
      if (expectedVersion < 1) {
        return _result(CanonicalDriverOutcome.stale);
      }
      await _authorize();
      final before = await _availability();
      final read = await readTrip(id, expectedVersion: expectedVersion);
      if (read.outcome != CanonicalDriverOutcome.observed) return read;
      final trip = read.trip!;
      final after = await _availability();
      await _authorize();
      bool matches(DriverFlowAvailability value) =>
          value.state == DriverAvailabilityState.onTrip &&
          value.tripId == id &&
          value.vehicleId == trip.vehicleId &&
          value.bookingId == null;
      if (!matches(before) ||
          !matches(after) ||
          before.version != after.version) {
        return _result(CanonicalDriverOutcome.stale);
      }
      if (!DriverTripTransitionPolicy.allows(trip.status, requestedStatus)) {
        return _result(CanonicalDriverOutcome.unsupported);
      }
      return _result(CanonicalDriverOutcome.observed, trip: trip);
    } on Object catch (error) {
      return _failure(error);
    }
  }

  /// No fabricated Realtime/offer delivery. One-shot observe/read remain usable.
  Stream<CanonicalDriverResult> watch() =>
      Stream.value(_result(CanonicalDriverOutcome.unavailable));

  /// No progression/completion/settlement/receipt/payment command surface.
  CanonicalDriverResult unsupportedCommand() =>
      _result(CanonicalDriverOutcome.unsupported);

  Future<CanonicalDriverResult> decideOffer(CanonicalDriverOffer observed,
      CanonicalOfferDecision decision, String idempotencyKey) {
    if (!_current) {
      return Future.value(_result(CanonicalDriverOutcome.unauthorized));
    }
    if (!offerCommandsEnabled) {
      return Future.value(_result(CanonicalDriverOutcome.unavailable));
    }
    if (idempotencyKey.trim() != idempotencyKey ||
        idempotencyKey.isEmpty ||
        idempotencyKey.length > 200) {
      return Future.value(_result(CanonicalDriverOutcome.unavailable));
    }
    if (_closedOffers.contains(observed.id)) {
      return Future.value(_result(CanonicalDriverOutcome.stale));
    }
    final existing = _attempt;
    if (existing != null) {
      if (existing.matches(observed, decision, idempotencyKey)) {
        return existing.pending ?? Future.value(existing.result!);
      }
      // UNKNOWN, stale, pending or completed attempts never authorize another
      // write through a new key. This preparation instance handles one intent.
      return Future.value(_result(CanonicalDriverOutcome.unknown));
    }
    final attempt = _OfferAttempt(observed, decision, idempotencyKey);
    _attempt = attempt;
    return attempt.pending = _decide(attempt).then((result) {
      attempt.result = result;
      attempt.pending = null;
      return result;
    });
  }

  Future<CanonicalDriverResult> _decide(_OfferAttempt attempt) async {
    try {
      await _authorize();
      final offer = await _offer(attempt.offer.id);
      if (offer._sameJourney(attempt.offer) && offer.expiredAt(_clock())) {
        return _result(CanonicalDriverOutcome.expired);
      }
      if (offer._sameJourney(attempt.offer) &&
          (offer.status == 'cancelled' || offer.status == 'declined')) {
        return _result(CanonicalDriverOutcome.rejected);
      }
      if (!offer._sameJourney(attempt.offer) ||
          offer.version != attempt.offer.version ||
          offer.status != 'offered') {
        return _result(CanonicalDriverOutcome.stale);
      }
      final availability = await _availability();
      if (availability.state != DriverAvailabilityState.reserved ||
          availability.bookingId != offer.bookingId ||
          availability.vehicleId != offer.vehicleId) {
        return _result(CanonicalDriverOutcome.stale);
      }
      final booking = await _read(() => _port.readBooking(offer.bookingId));
      if (booking == null) return _result(CanonicalDriverOutcome.unavailable);
      if (_id(booking['id']) != offer.bookingId ||
          _id(booking['fare_quote_id']) != offer.quoteId ||
          booking['status'] != 'searching') {
        return _result(CanonicalDriverOutcome.stale);
      }
      if (booking['payment_method'] != 'cash') {
        return _result(CanonicalDriverOutcome.unsupported);
      }
      await _authorize();
      if (offer.expiredAt(_clock())) {
        return _result(CanonicalDriverOutcome.expired);
      }
      _check();
      attempt.dispatched = true;
      final accepting = attempt.decision == CanonicalOfferDecision.accept;
      if (accepting) recordOfferTiming(OfferTiming.accept, _clock());
      try {
        // RPC response is an acknowledgement only, never assignment authority.
        await (attempt.decision == CanonicalOfferDecision.accept
                ? _port.acceptOffer(offer.id, offer.version, attempt.key)
                : _port.declineOffer(offer.id, offer.version, attempt.key))
            .timeout(commandTimeout);
        if (accepting) recordOfferTiming(OfferTiming.response, _clock());
      } on OfferExpiredBeforeDispatch {
        _check();
        attempt.dispatched = false;
        return _result(CanonicalDriverOutcome.expired);
      } on Object {
        if (accepting) recordOfferTiming(OfferTiming.responseLost, _clock());
        // Timeout/network/server conflict may race a committed write. No replay.
      }
      _check();
      return await _reconcile(attempt);
    } on Object catch (error) {
      return attempt.dispatched && _current
          ? _result(CanonicalDriverOutcome.unknown)
          : _failure(error);
    }
  }

  /// Read-only recovery of the original attempt. Absence/RLS filtering, local time,
  /// another offer, or an RPC reply alone never proves a negative outcome.
  Future<CanonicalDriverResult> reconcile() async {
    final attempt = _attempt;
    if (attempt == null || !attempt.dispatched) {
      return _result(CanonicalDriverOutcome.unavailable);
    }
    if (attempt.pending != null) return attempt.pending!;
    try {
      final result = await _reconcile(attempt);
      attempt.result = result;
      return result;
    } on Object catch (error) {
      return _current
          ? _result(CanonicalDriverOutcome.unknown)
          : _failure(error);
    }
  }

  Future<CanonicalDriverResult> _reconcile(_OfferAttempt attempt) async {
    await _authorize();
    final offer = await _offer(attempt.offer.id);
    if (!offer._sameJourney(attempt.offer) ||
        offer.version <= attempt.offer.version) {
      return _result(CanonicalDriverOutcome.unknown);
    }
    if (offer.status == 'expired' ||
        offer.status == 'cancelled' ||
        (offer.status == 'declined' &&
            attempt.decision == CanonicalOfferDecision.accept)) {
      await _authorize();
      return _result(offer.status == 'expired'
          ? CanonicalDriverOutcome.expired
          : CanonicalDriverOutcome.rejected);
    }
    final pinned = attempt.tripId;
    final row = await _read(() => pinned == null
        ? _port.readTripForBooking(offer.bookingId)
        : _port.readTrip(pinned));
    if (offer.status == 'accepted' && row != null) {
      final trip = _trip(row);
      if ((pinned != null && trip.id != pinned) ||
          trip.bookingId != offer.bookingId ||
          trip.quoteId != offer.quoteId ||
          trip.vehicleId != offer.vehicleId) {
        return _result(CanonicalDriverOutcome.unknown);
      }
      attempt.tripId = trip.id;
      await _authorize();
      return _result(CanonicalDriverOutcome.accepted, offer: offer, trip: trip);
    }
    if (attempt.decision == CanonicalOfferDecision.decline &&
        offer.status == 'declined' &&
        row == null) {
      await _authorize();
      return _result(CanonicalDriverOutcome.declined, offer: offer);
    }
    return _result(CanonicalDriverOutcome.unknown);
  }

  CanonicalDriverResult _failure(Object error) => _result(
      error is _Failure ? error.outcome : CanonicalDriverOutcome.unavailable);
}

final class _OfferAttempt {
  _OfferAttempt(this.offer, this.decision, this.key);
  final CanonicalDriverOffer offer;
  final CanonicalOfferDecision decision;
  final String key;
  bool dispatched = false;
  String? tripId;
  Future<CanonicalDriverResult>? pending;
  CanonicalDriverResult? result;
  bool matches(CanonicalDriverOffer other, CanonicalOfferDecision action,
          String token) =>
      offer._sameJourney(other) &&
      offer.version == other.version &&
      action == decision &&
      token == key;
}

final class _Failure implements Exception {
  const _Failure(this.outcome);
  final CanonicalDriverOutcome outcome;
}

String _id(Object? value) {
  if (value is! String || !isCanonicalTripId(value)) {
    throw const FormatException('Canonical identity required.');
  }
  return value.toLowerCase();
}

String? _nullableId(Object? value) => value == null ? null : _id(value);
int _version(Object? value) {
  if (value is! int || value < 1) {
    throw const FormatException('Positive canonical version required.');
  }
  return value;
}

String _text(Object? value) {
  if (value is! String) {
    throw const FormatException('Canonical state required.');
  }
  return value;
}

DateTime _date(Object? value) {
  if (value is! String || !RegExp(r'(Z|[+-]\d{2}:\d{2})$').hasMatch(value)) {
    throw const FormatException('Canonical timestamp required.');
  }
  return DateTime.parse(value).toUtc();
}

bool _restorationTerminal(DriverTripLifecycleStatus status) => switch (status) {
      DriverTripLifecycleStatus.completed ||
      DriverTripLifecycleStatus.cancelledByRider ||
      DriverTripLifecycleStatus.cancelledByDriver ||
      DriverTripLifecycleStatus.cancelledByAdmin ||
      DriverTripLifecycleStatus.failed =>
        true,
      _ => false,
    };
