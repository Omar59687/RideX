import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/rider_history_summary_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Read-only production adapter for the reviewed A04 history RPC and exact
/// participant-RLS Trip query. All reads use the authenticated app client.
final class SupabaseRiderHistorySummaryRepository
    implements RiderHistorySummaryReader {
  SupabaseRiderHistorySummaryRepository({
    required this.client,
    required this.riderId,
    required this.readSession,
    required this.isCurrent,
  }) : _sdkSession = client.auth.currentSession;

  final SupabaseClient client;
  final String riderId;
  final SessionState Function() readSession;
  final bool Function() isCurrent;
  final Session? _sdkSession;
  static const _timeout = Duration(seconds: 15);

  bool get _authorized =>
      _sdkSession != null &&
      !_sdkSession.isExpired &&
      _sdkSession.user.id == riderId &&
      identical(client.auth.currentSession, _sdkSession) &&
      isCurrent() &&
      _isRider(readSession(), riderId);

  @override
  Future<RiderHistorySummaryPage> readPage({
    int limit = 20,
    RiderHistorySummaryCursor? cursor,
  }) async {
    if (limit < 1 ||
        limit > 50 ||
        !_authorized ||
        (cursor != null &&
            (!isCanonicalTripId(cursor.tripId) || !cursor.createdAt.isUtc))) {
      throw const FormatException('Rider history is unavailable.');
    }
    await _verifyProfile();
    final response = await client.rpc(
      'user_trip_history_v1',
      params: {
        'page_size': limit,
        'before_created_at': cursor?.createdAt.toUtc().toIso8601String(),
        'before_trip_id': cursor?.tripId,
      },
    ).timeout(_timeout);
    if (!_authorized) throw const RiderHistorySummarySessionChanged();
    await _verifyProfile();
    if (response is! List || response.length > limit) {
      throw const FormatException('Invalid Rider history page.');
    }
    final rows = response.map(_parseRow).toList(growable: false);
    RiderHistorySummary? previous;
    for (final row in rows) {
      if (previous != null && !_isBefore(row, previous)) {
        throw const FormatException('Rider history order is invalid.');
      }
      if (cursor != null &&
          !_isBefore(
              row,
              RiderHistorySummary(
                tripId: cursor.tripId,
                version: 1,
                status: DriverTripLifecycleStatus.accepted,
                createdAt: cursor.createdAt,
                paymentId: null,
                paymentVersion: null,
                paymentMethod: null,
              ))) {
        throw const FormatException('Rider history cursor was ignored.');
      }
      previous = row;
    }
    final next = rows.length == limit && rows.isNotEmpty
        ? RiderHistorySummaryCursor(
            createdAt: rows.last.createdAt,
            tripId: rows.last.tripId,
          )
        : null;
    final enriched = await _enrichPageFromParticipantTrips(rows);
    return RiderHistorySummaryPage(rows: enriched, nextCursor: next);
  }

  /// Best-effort participant-RLS enrichment for list rows using existing
  /// `trips_participant_select` RLS so real addresses and fares appear on
  /// Activity without modifying `user_trip_history_v1` or fabricating data.
  Future<List<RiderHistorySummary>> _enrichPageFromParticipantTrips(
    List<RiderHistorySummary> rows,
  ) async {
    if (rows.isEmpty || !_authorized) return rows;
    try {
      final tripIds = rows.map((r) => r.tripId).toList(growable: false);
      final dynamic tripRows = await client
          .from('trips')
          .select(
            'id,rider_id,pickup,destination,current_fare_fils,currency,completed_at,terminated_at',
          )
          .inFilter('id', tripIds)
          .eq('rider_id', riderId)
          .timeout(_timeout);
      if (!_authorized || tripRows is! List) return rows;
      final byId = <String, Map<String, Object?>>{};
      for (final raw in tripRows) {
        if (raw is! Map) continue;
        final map = Map<String, Object?>.from(raw);
        final id = map['id'];
        if (id is String && map['rider_id'] == riderId) {
          byId[id] = map;
        }
      }
      if (byId.isEmpty) return rows;
      return rows.map((row) {
        final extra = byId[row.tripId];
        if (extra == null) return row;
        return RiderHistorySummary(
          tripId: row.tripId,
          version: row.version,
          status: row.status,
          createdAt: row.createdAt,
          paymentId: row.paymentId,
          paymentVersion: row.paymentVersion,
          paymentMethod: row.paymentMethod,
          pickupLabel: _locationLabel(extra['pickup']) ?? row.pickupLabel,
          destinationLabel:
              _locationLabel(extra['destination']) ?? row.destinationLabel,
          pickupPoint: _locationPoint(extra['pickup']) ?? row.pickupPoint,
          destinationPoint:
              _locationPoint(extra['destination']) ?? row.destinationPoint,
          stopPoints: row.stopPoints,
          fareFils: _nonNegativeIntOrNull(extra['current_fare_fils']),
          currency: _nonEmptyStringOrNull(extra['currency']),
          completedAt: _optionalTimestamp(extra['completed_at']) ??
              _optionalTimestamp(extra['terminated_at']),
        );
      }).toList(growable: false);
    } on Object {
      return rows;
    }
  }

  @override
  Future<RiderHistorySummary?> readExactTrip(String tripId) async {
    if (!_authorized || !isCanonicalTripId(tripId)) {
      throw const RiderHistorySummarySessionChanged();
    }
    await _verifyProfile();
    final row = await client
        .from('trips')
        .select(
          'id,rider_id,version,status,created_at,payment_method,pickup,destination,'
          'route_distance_meters,route_duration_seconds,current_fare_fils,currency,'
          'completed_at,terminated_at,fare_quote_id',
        )
        .eq('id', tripId)
        .eq('rider_id', riderId)
        .maybeSingle()
        .timeout(_timeout);
    if (!_authorized) throw const RiderHistorySummarySessionChanged();
    await _verifyProfile();
    if (row == null) return null;
    if (row['id'] != tripId || row['rider_id'] != riderId) {
      throw const FormatException('Trip ownership mismatch.');
    }

    // Participant-RLS read of ordered intermediate stops (`public.trip_stops`).
    final stops = await _readTripStops(tripId);

    // Participant-RLS read of locked quote (`public.fare_quotes`) for vehicle
    // category and authoritative itemized fare breakdown.
    final fareQuoteId = row['fare_quote_id'];
    final quoteMeta = fareQuoteId is String && isCanonicalTripId(fareQuoteId)
        ? await _readQuoteMetadata(fareQuoteId)
        : null;
    if (!_authorized) throw const RiderHistorySummarySessionChanged();

    return RiderHistorySummary(
      tripId: tripId,
      version: _positiveInt(row['version']),
      status: _status(row['status']),
      createdAt: _timestamp(row['created_at']),
      paymentId: null,
      paymentVersion: null,
      paymentMethod: _method(row['payment_method']),
      pickupLabel: _locationLabel(row['pickup']),
      destinationLabel: _locationLabel(row['destination']),
      fareFils: _nonNegativeIntOrNull(row['current_fare_fils']),
      currency: _nonEmptyStringOrNull(row['currency']),
      routeDistanceMeters: _nonNegativeIntOrNull(row['route_distance_meters']),
      routeDurationSeconds:
          _nonNegativeIntOrNull(row['route_duration_seconds']),
      completedAt: _optionalTimestamp(row['completed_at']) ??
          _optionalTimestamp(row['terminated_at']),
      vehicleTypeCode: quoteMeta?.vehicleTypeCode,
      stopLabels: stops.labels,
      pickupPoint: _locationPoint(row['pickup']),
      destinationPoint: _locationPoint(row['destination']),
      stopPoints: stops.points,
      fareBreakdown: quoteMeta?.breakdown,
    );
  }

  Future<({List<String> labels, List<LocationPoint> points})> _readTripStops(
    String tripId,
  ) async {
    try {
      final dynamic rows = await client
          .from('trip_stops')
          .select('sequence,label,location')
          .eq('trip_id', tripId)
          .order('sequence', ascending: true)
          .timeout(_timeout);
      if (!_authorized || rows is! List) {
        return (
          labels: const <String>[],
          points: const <LocationPoint>[],
        );
      }
      final labels = <String>[];
      final points = <LocationPoint>[];
      for (var index = 0; index < rows.length; index++) {
        final raw = rows[index];
        if (raw is! Map) continue;
        final point = _locationPoint(raw['location']);
        if (point == null) continue;
        final label = _nonEmptyStringOrNull(raw['label']) ??
            _locationLabel(raw['location']) ??
            'Stop ${index + 1}';
        points.add(point);
        labels.add(label);
      }
      return (labels: labels, points: points);
    } on Object {
      return (
        labels: const <String>[],
        points: const <LocationPoint>[],
      );
    }
  }

  Future<({String? vehicleTypeCode, FareBreakdown? breakdown})?>
      _readQuoteMetadata(String fareQuoteId) async {
    try {
      final row = await client
          .from('fare_quotes')
          .select('id,rider_id,vehicle_type_code,breakdown')
          .eq('id', fareQuoteId)
          .eq('rider_id', riderId)
          .maybeSingle()
          .timeout(_timeout);
      if (!_authorized || row == null || row['rider_id'] != riderId) {
        return null;
      }
      final vehicleTypeCode = _nonEmptyStringOrNull(row['vehicle_type_code']);
      FareBreakdown? breakdown;
      final rawBreakdown = row['breakdown'];
      if (rawBreakdown is Map) {
        try {
          breakdown = FareBreakdown.fromJson(
            rawBreakdown.map((k, v) => MapEntry(k.toString(), v)),
          );
        } on Object {
          breakdown = null;
        }
      }
      return (vehicleTypeCode: vehicleTypeCode, breakdown: breakdown);
    } on Object {
      return null;
    }
  }

  Future<void> _verifyProfile() async {
    if (!_authorized) throw const RiderHistorySummarySessionChanged();
    final row = await client
        .from('users')
        .select('id,role,is_blocked')
        .eq('id', riderId)
        .maybeSingle()
        .timeout(_timeout);
    if (!_authorized ||
        row == null ||
        row['id'] != riderId ||
        row['role'] != 'rider' ||
        row['is_blocked'] != false) {
      throw const RiderHistorySummarySessionChanged();
    }
  }

  RiderHistorySummary _parseRow(Object? value) {
    if (value is! Map) throw const FormatException('Invalid history row.');
    final row = Map<String, Object?>.from(value);
    if (row['contract_version'] != 1) {
      throw const FormatException('Unsupported history contract.');
    }
    final tripId = _uuid(row['trip_id']);
    final paymentId =
        row['payment_id'] == null ? null : _uuid(row['payment_id']);
    final paymentVersion = row['payment_version'] == null
        ? null
        : _positiveInt(row['payment_version']);
    final paymentMethod = _method(row['payment_method']);
    if ((paymentId == null) != (paymentVersion == null) ||
        (paymentId == null) != (paymentMethod == null)) {
      throw const FormatException('Incomplete history Payment linkage.');
    }
    return RiderHistorySummary(
      tripId: tripId,
      version: _positiveInt(row['trip_version']),
      status: _status(row['trip_status']),
      createdAt: _timestamp(row['created_at']),
      paymentId: paymentId,
      paymentVersion: paymentVersion,
      paymentMethod: paymentMethod,
    );
  }
}

String? _locationLabel(Object? value) {
  if (value is! Map) return null;
  final label = value['label'];
  if (label is! String || label.trim().isEmpty || label.length > 200) {
    return null;
  }
  return label.trim();
}

LocationPoint? _locationPoint(Object? value) {
  if (value is! Map) return null;
  final lat = value['latitude'] ?? value['lat'];
  final lng = value['longitude'] ?? value['lng'];
  if (lat is! num || lng is! num) return null;
  final latitude = lat.toDouble();
  final longitude = lng.toDouble();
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

bool _isRider(SessionState state, String riderId) =>
    state.status == SessionStatus.authenticated &&
    state.role == RideRole.rider &&
    state.user?.id == riderId &&
    state.user?.isBlocked == false;

String _uuid(Object? value) {
  if (value is! String || !isCanonicalTripId(value)) {
    throw const FormatException('Invalid history UUID.');
  }
  return value;
}

int _positiveInt(Object? value) {
  if (value is! int || value < 1 || value > 2147483647) {
    throw const FormatException('Invalid history version.');
  }
  return value;
}

DateTime _timestamp(Object? value) {
  if (value is! String) throw const FormatException('Invalid history time.');
  final parsed = DateTime.tryParse(value);
  if (parsed == null || !parsed.isUtc) {
    throw const FormatException('Invalid history time.');
  }
  return parsed;
}

DateTime? _optionalTimestamp(Object? value) {
  if (value is! String) return null;
  final parsed = DateTime.tryParse(value);
  return parsed?.toUtc();
}

int? _nonNegativeIntOrNull(Object? value) {
  if (value is! int || value < 0 || value > 2147483647) return null;
  return value;
}

String? _nonEmptyStringOrNull(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed.length > 200) return null;
  return trimmed;
}

DriverTripLifecycleStatus _status(Object? value) {
  if (value is! String) throw const FormatException('Invalid history status.');
  try {
    return DriverTripLifecycleStatus.fromBackendValue(value);
  } on ArgumentError {
    throw const FormatException('Invalid history status.');
  }
}

PaymentMethod? _method(Object? value) {
  if (value == null) return null;
  if (value is! String) throw const FormatException('Invalid payment method.');
  try {
    return PaymentMethod.fromBackendValue(value);
  } on ArgumentError {
    throw const FormatException('Invalid payment method.');
  }
}

bool _isBefore(RiderHistorySummary left, RiderHistorySummary right) =>
    left.createdAt.isBefore(right.createdAt) ||
    (left.createdAt.isAtSameMomentAs(right.createdAt) &&
        left.tripId.compareTo(right.tripId) < 0);
