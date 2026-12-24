import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_account.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/services/supabase/profile_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final class SupabaseDriverAccountRepository implements DriverAccountRepository {
  SupabaseDriverAccountRepository(this._client, this._id, this._isCurrent)
      : _profile = ProfileService(_client);
  final SupabaseClient _client;
  final String _id;
  final bool Function() _isCurrent;
  final ProfileService _profile;

  void _requireCurrent() {
    if (!_isCurrent()) throw StateError('Driver account authority changed');
  }

  Future<T> _request<T>(Future<T> Function() run) async {
    _requireCurrent();
    final result = await run().timeout(const Duration(seconds: 15));
    _requireCurrent();
    return result;
  }

  Future<AppUser> _approvedProfile() async {
    final profile = await _request(() => _profile.fetchAppUser(_id));
    if (profile.id != _id || !profile.isDriverApproved || profile.isBlocked) {
      throw StateError('Driver account access unavailable');
    }
    return profile;
  }

  @override
  Future<DriverAccount> read() async {
    await _approvedProfile();
    final vehicles = <DriverAccountVehicle>[];
    const pageSize = 50;
    String? cursor;
    while (true) {
      final page = await _request(() async {
        var query = _client.from('vehicles')
            .select('id,driver_id,make,model,color,registration_plate,vehicle_type_code,seat_capacity,model_year,is_active,version')
            .eq('driver_id', _id);
        final after = cursor;
        if (after != null) query = query.gt('id', after);
        return await query.order('id').limit(pageSize);
      });
      for (final row in page) {
        final id = row['id'] as String;
        final previous = cursor;
        if (row['driver_id'] != _id || (previous != null && id.compareTo(previous) <= 0)) {
          throw StateError('Vehicle ownership could not be verified');
        }
        cursor = id;
        vehicles.add(DriverAccountVehicle(
          id: id, ownerId: _id, make: row['make'] as String,
          model: row['model'] as String, color: row['color'] as String,
          plate: row['registration_plate'] as String,
          category: row['vehicle_type_code'] as String,
          seats: row['seat_capacity'] as int, year: row['model_year'] as int?,
          active: row['is_active'] as bool, version: row['version'] as int,
        ));
      }
      if (page.length < pageSize) break;
    }
    final availability = await _request(() => _client.from('driver_availability')
        .select('driver_id,state,vehicle_id').eq('driver_id', _id).maybeSingle());
    if (availability != null && availability['driver_id'] != _id) {
      throw StateError('Driver availability could not be verified');
    }
    final profile = await _approvedProfile();
    return DriverAccount(profile, vehicles,
      availability: availability == null ? null
          : DriverAvailabilityStateX.fromDatabase(availability['state'] as String),
      selectedVehicleId: availability?['vehicle_id'] as String?,
    );
  }

  @override
  Future<DriverAccount> saveName(String expected, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.runes.length > 100) {
      throw ArgumentError('Invalid display name');
    }
    await _approvedProfile();
    final updated = await _request(() => _client.from('users')
        .update({'display_name': trimmed})
        .eq('id', _id).eq('role', 'driver').eq('display_name', expected)
        .select('id,display_name').maybeSingle());
    if (updated?['id'] != _id || updated?['display_name'] != trimmed) {
      throw StateError('Display name update was not confirmed');
    }
    final account = await read();
    if (account.user.name != trimmed) throw StateError('Profile changed');
    return account;
  }

  @override
  Future<DriverAccount> activateVehicle(DriverAccountVehicle vehicle) async {
    if (vehicle.ownerId != _id || vehicle.active) {
      throw ArgumentError('Invalid vehicle selection');
    }
    await _approvedProfile();
    await _request(() => _client.rpc('driver_set_vehicle_active', params: {
      'target_vehicle_id': vehicle.id,
      'expected_version': vehicle.version,
      'active': true,
    }));
    final account = await read();
    if (account.currentVehicle?.id != vehicle.id) {
      throw StateError('Vehicle selection was not confirmed');
    }
    return account;
  }
}
