import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Read-only Driver history adapter using the existing participant RLS
/// contracts on `trips` and `trip_stops` (migrations 008:857-864).
/// Uses minimal owned Trip projections and the authorized Cash receipt RPC.
final class SupabaseDriverTripHistoryRepository
    implements DriverTripHistoryReader, DriverCashRecordsReader {
  SupabaseDriverTripHistoryRepository({
    required this.client,
    required this.driverId,
    required this.readSession,
    required this.isCurrent,
  }) : _sdkSession = client.auth.currentSession;

  static const _tripColumns =
      'id,driver_id,version,status,created_at,updated_at,pickup,destination';
  static const _tripDetailsColumns =
      '$_tripColumns,payment_method,currency,current_fare_fils';
  static const _maxPageSize = 50;
  static const _timeout = Duration(seconds: 15);

  final SupabaseClient client;
  final String driverId;
  final SessionState Function() readSession;
  final bool Function() isCurrent;
  final Session? _sdkSession;
  DateTime? _profileVerifiedAt;
  String? _profileVerifiedDriverId;
  static const _profileVerifyTtl = Duration(seconds: 30);

  bool get _authorized {
    final session = readSession();
    final sdkSession = client.auth.currentSession;
    return _sdkSession != null &&
        sdkSession != null &&
        !sdkSession.isExpired &&
        isCanonicalTripId(driverId) &&
        _sdkSession.user.id.toLowerCase() == driverId.toLowerCase() &&
        sdkSession.user.id.toLowerCase() == driverId.toLowerCase() &&
        isCurrent() &&
        session.status == SessionStatus.authenticated &&
        session.role == RideRole.driver &&
        session.user?.id == driverId &&
        session.user?.isBlocked == false &&
        session.user?.driverApprovalStatus == DriverApprovalStatus.approved;
  }

  Future<T> _read<T>(
    Future<T> Function() action, {
    bool preserveP0002 = false,
  }) async {
    if (!_authorized) {
      _fail(DriverTripHistoryFailure.staleSession);
    }
    try {
      final value = await action().timeout(_timeout);
      if (!_authorized) _fail(DriverTripHistoryFailure.staleSession);
      return value;
    } on DriverTripHistoryException {
      rethrow;
    } on PostgrestException catch (error) {
      if (!_authorized) _fail(DriverTripHistoryFailure.staleSession);
      if (preserveP0002 && error.code?.toUpperCase() == 'P0002') rethrow;
      _fail(DriverTripHistoryFailure.unavailable);
    } on Object {
      if (!_authorized) _fail(DriverTripHistoryFailure.staleSession);
      _fail(DriverTripHistoryFailure.unavailable);
    }
  }

  Future<void> _verifyProfile({bool force = false}) async {
    if (!_authorized) {
      _profileVerifiedAt = null;
      _profileVerifiedDriverId = null;
      _fail(DriverTripHistoryFailure.staleSession);
    }
    final now = DateTime.now();
    if (!force &&
        _profileVerifiedDriverId == driverId &&
        _profileVerifiedAt != null &&
        now.difference(_profileVerifiedAt!) < _profileVerifyTtl) {
      return;
    }
    final user = await _read(() => client
        .from('users')
        .select('id,role,is_blocked')
        .eq('id', driverId)
        .maybeSingle());
    final profile = await _read(() => client
        .from('driver_profiles')
        .select('user_id,approval_status')
        .eq('user_id', driverId)
        .maybeSingle());
    if (user == null ||
        user['id'] != driverId ||
        user['role'] != 'driver' ||
        user['is_blocked'] != false ||
        profile == null ||
        profile['user_id'] != driverId ||
        profile['approval_status'] != 'approved') {
      _profileVerifiedAt = null;
      _profileVerifiedDriverId = null;
      _fail(DriverTripHistoryFailure.unauthorized);
    }
    _profileVerifiedDriverId = driverId;
    _profileVerifiedAt = DateTime.now();
  }

  @override
  Future<DriverTripHistoryPage> readPage({
    int limit = 20,
    DriverTripHistoryCursor? cursor,
  }) async {
    if (limit < 1 || limit > _maxPageSize) {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
    if (cursor != null &&
        (!cursor.createdAt.isUtc || !isCanonicalTripId(cursor.tripId))) {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
    await _verifyProfile();
    try {
      final response = await _read(
        () => _pageRequest(limit: limit, cursor: cursor),
      );
      if (response.length > limit + 1) {
        _fail(DriverTripHistoryFailure.invalidResponse);
      }
      final hasMore = response.length > limit;
      final rows = response
          .take(limit)
          .map((value) => _parseTrip(value))
          .toList(growable: false);
      _validateOrder(rows, cursor);
      final next = hasMore && rows.isNotEmpty
          ? DriverTripHistoryCursor(
              createdAt: rows.last.createdAt,
              tripId: rows.last.tripId,
            )
          : null;
      return DriverTripHistoryPage(trips: rows, nextCursor: next);
    } on DriverTripHistoryException {
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code?.toUpperCase() == 'P0002') {
        _fail(DriverTripHistoryFailure.unavailable);
      }
      if (!_authorized) _fail(DriverTripHistoryFailure.staleSession);
      _fail(DriverTripHistoryFailure.unavailable);
    } on Object {
      if (!_authorized) _fail(DriverTripHistoryFailure.staleSession);
      _fail(DriverTripHistoryFailure.unavailable);
    }
  }

  Future<List<Map<String, dynamic>>> _pageRequest({
    required int limit,
    required DriverTripHistoryCursor? cursor,
  }) async {
    dynamic query =
        client.from('trips').select(_tripColumns).eq('driver_id', driverId);
    if (cursor != null) {
      final timestamp = cursor.createdAt.toUtc().toIso8601String();
      // UUID and UTC timestamp are strictly validated/serialized above. The
      // compound cursor matches the deterministic DESC order exactly.
      query = query.or(
        'created_at.lt.$timestamp,and(created_at.eq.$timestamp,id.lt.${cursor.tripId})',
      );
    }
    final response = await query
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit + 1)
        .timeout(_timeout);
    if (!_authorized) _fail(DriverTripHistoryFailure.staleSession);
    if (response is! List) {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
    return response.map((value) {
      if (value is! Map) _fail(DriverTripHistoryFailure.invalidResponse);
      return Map<String, dynamic>.from(value);
    }).toList(growable: false);
  }

  @override
  Future<DriverTripHistoryTrip?> readExactTrip(String tripId) async {
    if (!isCanonicalTripId(tripId)) {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
    await _verifyProfile();
    try {
      final row = await _read(
          () => client
              .from('trips')
              .select(_tripDetailsColumns)
              .eq('id', tripId)
              .eq('driver_id', driverId)
              .maybeSingle(),
          preserveP0002: true);
      if (row == null) return null;
      final trip = _parseTrip(row);
      if (trip.tripId != tripId || trip.driverId != driverId) {
        _fail(DriverTripHistoryFailure.unauthorized);
      }
      final rawStops = await _read(
          () => client
              .from('trip_stops')
              // Never request rider_note or other passenger-authored content.
              .select('sequence,label,location')
              .eq('trip_id', tripId)
              .order('sequence', ascending: true),
          preserveP0002: true);
      if (rawStops.length > 3) {
        _fail(DriverTripHistoryFailure.invalidResponse);
      }
      final stops =
          rawStops.map((value) => _parseStop(value)).toList(growable: false);
      for (var index = 0; index < stops.length; index++) {
        if (stops[index].sequence != index + 1) {
          _fail(DriverTripHistoryFailure.invalidResponse);
        }
      }
      final confirmedRow = await _read(
          () => client
              .from('trips')
              .select(_tripDetailsColumns)
              .eq('id', tripId)
              .eq('driver_id', driverId)
              .maybeSingle(),
          preserveP0002: true);
      if (confirmedRow == null) return null;
      final confirmedTrip = _parseTrip(confirmedRow);
      if (confirmedTrip.tripId != trip.tripId ||
          confirmedTrip.driverId != driverId ||
          confirmedTrip.version != trip.version) {
        _fail(DriverTripHistoryFailure.unavailable);
      }
      return DriverTripHistoryTrip(
        tripId: trip.tripId,
        driverId: trip.driverId,
        version: trip.version,
        status: trip.status,
        createdAt: trip.createdAt,
        updatedAt: trip.updatedAt,
        pickup: trip.pickup,
        destination: trip.destination,
        stops: stops,
        cashFareFils: trip.cashFareFils,
      );
    } on DriverTripHistoryException {
      rethrow;
    } on PostgrestException catch (error) {
      // P0002 can hide both absence and access denial. Render neither as a
      // proven missing Trip; the UI uses one generic unavailable state.
      if (error.code?.toUpperCase() == 'P0002') return null;
      if (!_authorized) _fail(DriverTripHistoryFailure.staleSession);
      _fail(DriverTripHistoryFailure.unavailable);
    } on Object {
      if (!_authorized) _fail(DriverTripHistoryFailure.staleSession);
      _fail(DriverTripHistoryFailure.unavailable);
    }
  }

  @override
  Future<DriverCashReceipt?> readCashReceipt(String tripId) async {
    if (!isCanonicalTripId(tripId)) {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
    await _verifyProfile();
    final trip = await _read(() => client
        .from('trips')
        .select('id,driver_id,status,payment_method')
        .eq('id', tripId)
        .eq('driver_id', driverId)
        .maybeSingle());
    if (trip?['id'] != tripId ||
        trip?['driver_id'] != driverId ||
        trip?['status'] != 'completed' ||
        trip?['payment_method'] != 'cash') {
      return null;
    }

    try {
      final result = await _read(
        () => client.rpc('user_trip_receipt_summary',
            params: {'target_trip_id': tripId}),
        preserveP0002: true,
      );
      if (result is! List || result.length != 1) return null;
      final row = result.single;
      if (row is! Map ||
          row['id'] is! String ||
          !isCanonicalTripId(row['id'] as String) ||
          row['trip_id'] != tripId ||
          row['currency'] != 'JOD' ||
          row['payment_method'] != 'cash' ||
          row['amount_paid_fils'] is! int ||
          (row['amount_paid_fils'] as int) < 0 ||
          row['receipt_number'] is! String ||
          (row['receipt_number'] as String).trim().isEmpty) {
        _fail(DriverTripHistoryFailure.invalidResponse);
      }
      return DriverCashReceipt(
        tripId: tripId,
        number: (row['receipt_number'] as String).trim(),
        amountFils: row['amount_paid_fils'] as int,
        issuedAt: _timestamp(row['issued_at']),
      );
    } on PostgrestException catch (error) {
      if (error.code == 'P0002') return null;
      rethrow;
    }
  }

  @override
  Future<List<DriverCompletedCashTrip>> readCompletedCashPage(
    DriverEarningsWindow window, {
    String? afterTripId,
  }) async {
    if (afterTripId != null && !isCanonicalTripId(afterTripId)) {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
    await _verifyProfile();
    final upperBound = window.asOf.add(driverCashClockSkewTolerance);
    final rows = await _read(() async {
      var query = client
          .from('trips')
          .select('$_tripColumns,completed_at,payment_method')
          .eq('driver_id', driverId)
          .eq('status', 'completed')
          .eq('payment_method', 'cash')
          .gte('completed_at', window.start.toIso8601String())
          .lte('completed_at', upperBound.toIso8601String());
      if (afterTripId != null) query = query.gt('id', afterTripId);
      return await query.order('id', ascending: true).limit(driverCashPageSize);
    });
    var previous = afterTripId;
    final verified = <DriverCompletedCashTrip>[];
    for (final row in rows) {
      final trip = _parseTrip(row);
      final completed = _timestamp(row['completed_at']);
      if (trip.status != DriverTripLifecycleStatus.completed ||
          row['payment_method'] != 'cash' ||
          (previous != null && trip.tripId.compareTo(previous) <= 0)) {
        _fail(DriverTripHistoryFailure.invalidResponse);
      }
      previous = trip.tripId;
      if (completed.isBefore(window.start) || completed.isAfter(upperBound)) {
        continue;
      }
      verified.add(DriverCompletedCashTrip(trip, completed));
    }
    return verified;
  }

  DriverTripHistoryTrip _parseTrip(Object? value) {
    if (value is! Map) _fail(DriverTripHistoryFailure.invalidResponse);
    final row = Map<String, dynamic>.from(value);
    try {
      if (!isCanonicalTripId(row['id'] as String) ||
          row['driver_id'] != driverId ||
          row['version'] is! int ||
          (row['version'] as int) < 1) {
        _fail(DriverTripHistoryFailure.unauthorized);
      }
      final status = row['status'];
      if (status is! String) _fail(DriverTripHistoryFailure.invalidResponse);
      return DriverTripHistoryTrip(
        tripId: row['id'] as String,
        driverId: row['driver_id'] as String,
        version: row['version'] as int,
        status: DriverTripLifecycleStatus.fromBackendValue(status),
        cashFareFils: row['payment_method'] == 'cash' &&
                row['currency'] == 'JOD' &&
                row['current_fare_fils'] is int &&
                (row['current_fare_fils'] as int) >= 0
            ? row['current_fare_fils'] as int
            : null,
        createdAt: _timestamp(row['created_at']),
        updatedAt: _timestamp(row['updated_at']),
        pickup: _location(row['pickup']),
        destination: _location(row['destination']),
      );
    } on DriverTripHistoryException {
      rethrow;
    } on Object {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
  }

  DriverTripHistoryStop _parseStop(Object? value) {
    if (value is! Map) _fail(DriverTripHistoryFailure.invalidResponse);
    final row = Map<String, dynamic>.from(value);
    if (row['sequence'] is! int ||
        (row['sequence'] as int) < 1 ||
        (row['sequence'] as int) > 3) {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
    try {
      return DriverTripHistoryStop(
        sequence: row['sequence'] as int,
        location: _location(row['location'], labelOverride: row['label']),
      );
    } on DriverTripHistoryException {
      rethrow;
    } on Object {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
  }

  DriverHistoryLocation _location(
    Object? value, {
    Object? labelOverride,
  }) {
    if (value is! Map) _fail(DriverTripHistoryFailure.invalidResponse);
    final row = Map<String, dynamic>.from(value);
    final latitude = row['latitude'];
    final longitude = row['longitude'];
    final rawLabel = labelOverride ?? row['label'];
    String? label;
    if (latitude is! num ||
        longitude is! num ||
        !latitude.toDouble().isFinite ||
        !longitude.toDouble().isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
    if (rawLabel != null) {
      if (rawLabel is! String || rawLabel.trim().length > 200) {
        _fail(DriverTripHistoryFailure.invalidResponse);
      }
      final trimmed = rawLabel.trim();
      label = trimmed.isEmpty ? null : trimmed;
    }
    return DriverHistoryLocation(
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      label: label,
    );
  }

  DateTime _timestamp(Object? value) {
    if (value is! String) _fail(DriverTripHistoryFailure.invalidResponse);
    try {
      return DateTime.parse(value).toUtc();
    } on Object {
      _fail(DriverTripHistoryFailure.invalidResponse);
    }
  }

  void _validateOrder(
    List<DriverTripHistoryTrip> trips,
    DriverTripHistoryCursor? cursor,
  ) {
    DriverTripHistoryTrip? previous;
    for (final trip in trips) {
      if (trip.driverId != driverId ||
          (previous != null && !_isBefore(trip, previous)) ||
          (cursor != null && !_isBeforeCursor(trip, cursor))) {
        _fail(DriverTripHistoryFailure.invalidResponse);
      }
      previous = trip;
    }
  }

  bool _isBefore(DriverTripHistoryTrip current, DriverTripHistoryTrip other) =>
      current.createdAt.isBefore(other.createdAt) ||
      (current.createdAt.isAtSameMomentAs(other.createdAt) &&
          current.tripId.compareTo(other.tripId) < 0);

  bool _isBeforeCursor(
    DriverTripHistoryTrip current,
    DriverTripHistoryCursor cursor,
  ) =>
      current.createdAt.isBefore(cursor.createdAt) ||
      (current.createdAt.isAtSameMomentAs(cursor.createdAt) &&
          current.tripId.compareTo(cursor.tripId) < 0);

  Never _fail(DriverTripHistoryFailure failure) =>
      throw DriverTripHistoryException(failure);
}
