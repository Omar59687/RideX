import 'package:ridex/core/models/driver_availability.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class HomeAvailabilityRepository {
  Future<HomeAvailabilitySnapshot> read(String driverId);
  Future<void> set(String driverId, String vehicleId, bool online, int version);
}

class HomeAvailabilitySnapshot {
  const HomeAvailabilitySnapshot(
      {required this.state,
      required this.version,
      this.vehicleId,
      this.eligibleVehicleId});
  final DriverAvailabilityState state;
  final int version;
  final String? vehicleId;
  final String? eligibleVehicleId;
}

class SupabaseHomeAvailabilityRepository implements HomeAvailabilityRepository {
  SupabaseHomeAvailabilityRepository(SupabaseClient client)
      : this.transport(SupabaseHomeAvailabilityTransport(client));
  const SupabaseHomeAvailabilityRepository.transport(this.transport);
  final HomeAvailabilityTransport transport;

  @override
  Future<HomeAvailabilitySnapshot> read(String driverId) async {
    if (transport.currentUserId != driverId) {
      throw const HomeAvailabilityUnauthorized();
    }
    final profile = await transport.profile(driverId);
    if (transport.currentUserId != driverId) {
      throw const HomeAvailabilityUnauthorized();
    }
    if (profile['approval_status'] != 'approved') {
      throw const HomeAvailabilityUnauthorized();
    }
    final row = await transport.availability(driverId);
    final vehicles = await transport.activeVehicles(driverId);
    if (transport.currentUserId != driverId) {
      throw const HomeAvailabilityUnauthorized();
    }
    final current = row['vehicle_id'] as String?;
    final activeIds = vehicles.map((v) => v['id'] as String).toSet();
    final status =
        DriverAvailabilityStateX.fromDatabase(row['state'] as String);
    if (status == DriverAvailabilityState.offline
        ? current != null
        : current == null || current.isEmpty || !activeIds.contains(current)) {
      throw const FormatException('Invalid availability vehicle association');
    }
    return HomeAvailabilitySnapshot(
      state: status,
      version: row['version'] as int,
      vehicleId: current,
      eligibleVehicleId: current != null && activeIds.contains(current)
          ? current
          : activeIds.length == 1
              ? activeIds.single
              : null,
    );
  }

  @override
  Future<void> set(
    String driverId,
    String vehicleId,
    bool online,
    int version,
  ) async {
    if (transport.currentUserId != driverId) {
      throw const HomeAvailabilityUnauthorized();
    }
    await transport.setAvailability(
      {
        'requested_state': online ? 'available' : 'offline',
        'requested_vehicle_id': online ? vehicleId : null,
        'expected_version': version,
      },
    );
  }
}

abstract interface class HomeAvailabilityTransport {
  String? get currentUserId;
  Future<Map<String, dynamic>> profile(String driverId);
  Future<Map<String, dynamic>> availability(String driverId);
  Future<List<Map<String, dynamic>>> activeVehicles(String driverId);
  Future<void> setAvailability(Map<String, dynamic> params);
}

class SupabaseHomeAvailabilityTransport implements HomeAvailabilityTransport {
  const SupabaseHomeAvailabilityTransport(this.client);
  final SupabaseClient client;
  @override
  String? get currentUserId => client.auth.currentUser?.id;
  @override
  Future<Map<String, dynamic>> profile(String id) async =>
      Map<String, dynamic>.from(await client
          .from('driver_profiles')
          .select('approval_status')
          .eq('user_id', id)
          .single());
  @override
  Future<Map<String, dynamic>> availability(String id) async =>
      Map<String, dynamic>.from(await client
          .from('driver_availability')
          .select('state,version,vehicle_id')
          .eq('driver_id', id)
          .single());
  @override
  Future<List<Map<String, dynamic>>> activeVehicles(String id) async =>
      (await client
              .from('vehicles')
              .select('id')
              .eq('driver_id', id)
              .eq('is_active', true))
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
  @override
  Future<void> setAvailability(Map<String, dynamic> params) async {
    final owner = currentUserId;
    final result = await client.rpc('driver_set_availability', params: params);
    if (result is! Map ||
        result['driver_id'] != owner ||
        currentUserId != owner ||
        result['state'] != params['requested_state'] ||
        !result.containsKey('vehicle_id') ||
        result['vehicle_id'] != params['requested_vehicle_id'] ||
        result['version'] != (params['expected_version'] as int) + 1) {
      throw const FormatException('Unconfirmed availability response');
    }
  }
}

class HomeAvailabilityUnauthorized implements Exception {
  const HomeAvailabilityUnauthorized();
}
