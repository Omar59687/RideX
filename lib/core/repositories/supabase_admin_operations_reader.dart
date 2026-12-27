import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/features/admin_operations/admin_operations_contract.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final class SupabaseAdminOperationsReader implements AdminOperationsReader {
  const SupabaseAdminOperationsReader(this._client, this._current);
  final SupabaseClient _client;
  final bool Function() _current;

  @override
  bool get isCurrent => _current();

  @override
  Future<AdminOperationsSnapshot> read({required bool operations}) async {
    if (!isCurrent) throw const AdminOperationsDenied();
    try {
      final payload = await _client.rpc('admin_operations_snapshot', params: {
        'include_operations': operations
      }).timeout(const Duration(seconds: 8));
      if (!isCurrent) throw const AdminOperationsDenied();
      final row = payload as Map<String, dynamic>;
      final counts = row['counts'] as Map<String, dynamic>;
      final week = (row['week'] as List).map(_count).toList();
      if (week.isEmpty || week.length > 7) {
        throw const FormatException('Invalid week.');
      }
      return AdminOperationsSnapshot(
        observedAt: DateTime.parse(row['observed_at'] as String).toUtc(),
        weekStart: DateTime.parse('${row['week_start']}T00:00:00Z'),
        counts: {
          for (final key in AdminCount.values)
            if (counts[key.name] != null) key: _count(counts[key.name]),
        },
        week: week,
        drivers:
            operations ? _rows(row['drivers']).map(_driver).toList() : const [],
        trips: operations ? _rows(row['trips']).map(_trip).toList() : const [],
      );
    } on PostgrestException catch (error) {
      if (!isCurrent ||
          const {
            '42501',
            '28000',
            '28P01',
            '401',
            '403',
            'PGRST301',
            'PGRST302',
            'PGRST303'
          }.contains(error.code)) {
        throw const AdminOperationsDenied();
      }
      rethrow;
    }
  }

  static int _count(Object? value) {
    if (value is! int || value < 0) {
      throw const FormatException('Invalid count.');
    }
    return value;
  }

  static List<Map<String, dynamic>> _rows(Object? value) {
    if (value is! List || value.length > 50) {
      throw const FormatException('Invalid projection.');
    }
    return value.cast<Map<String, dynamic>>();
  }

  static String _id(Object? value) {
    if (value is! String || !isCanonicalTripId(value)) {
      throw const FormatException('Invalid identifier.');
    }
    return value;
  }

  static LocationPoint _point(Object? raw) {
    final point = raw as Map<String, dynamic>;
    return LocationPoint(
        latitude: (point['latitude'] as num).toDouble(),
        longitude: (point['longitude'] as num).toDouble());
  }

  static String? _optionalText(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static int? _optionalCount(Object? value) {
    if (value is! int || value < 0) return null;
    return value;
  }

  static AdminDriverPosition _driver(Map<String, dynamic> row) {
    final state = DriverAvailabilityStateX.fromDatabase(row['state'] as String);
    final gps = AdminGps.values.byName(row['gps'] as String);
    if (gps == AdminGps.fresh && state == DriverAvailabilityState.offline) {
      throw const FormatException('Offline driver position.');
    }
    return AdminDriverPosition(
      _id(row['id']),
      state,
      gps,
      gps == AdminGps.fresh ? _point(row['position']) : null,
      positionUntil: gps == AdminGps.fresh
          ? DateTime.parse(row['position_until'] as String).toUtc()
          : null,
      displayName: _optionalText(row['display_name']),
      vehicleMake: _optionalText(row['vehicle_make']),
      vehicleModel: _optionalText(row['vehicle_model']),
      vehicleColor: _optionalText(row['vehicle_color']),
      vehiclePlate: _optionalText(row['vehicle_plate']),
    );
  }

  static AdminActiveTrip _trip(Map<String, dynamic> row) {
    final status =
        DriverTripLifecycleStatus.fromBackendValue(row['status'] as String);
    if (!const {
      DriverTripLifecycleStatus.accepted,
      DriverTripLifecycleStatus.driverArriving,
      DriverTripLifecycleStatus.driverArrived,
      DriverTripLifecycleStatus.inProgress,
    }.contains(status)) {
      throw const FormatException('Inactive trip.');
    }
    return AdminActiveTrip(
      _id(row['id']),
      status,
      _point(row['pickup']),
      _point(row['destination']),
      riderName: _optionalText(row['rider_name']),
      driverName: _optionalText(row['driver_name']),
      pickupLabel: _optionalText(row['pickup_label']),
      destinationLabel: _optionalText(row['destination_label']),
      fareFils: _optionalCount(row['fare_fils']),
      currency: _optionalText(row['currency']),
    );
  }
}
