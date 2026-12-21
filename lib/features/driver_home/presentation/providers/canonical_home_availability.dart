import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/repositories/supabase_home_availability_repository.dart';

export 'package:ridex/core/repositories/supabase_home_availability_repository.dart';

enum HomeAvailabilityPhase {
  loading,
  ready,
  unauthorized,
  unavailable,
  pending,
  unknown,
  stale,
}

class HomeAvailability {
  const HomeAvailability(
    this.phase, {
    this.state,
    this.version,
    this.vehicleId,
    this.reason,
  });
  final HomeAvailabilityPhase phase;
  final DriverAvailabilityState? state;
  final int? version;
  final String? vehicleId;
  final String? reason;
}

final homeAvailabilityRepositoryProvider =
    Provider<HomeAvailabilityRepository?>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseHomeAvailabilityRepository(client);
});

final homeAvailabilityProvider =
    NotifierProvider<HomeAvailabilityController, HomeAvailability>(
  HomeAvailabilityController.new,
);

class HomeAvailabilityController extends Notifier<HomeAvailability> {
  int _generation = 0;
  String? _driverId;
  String? _vehicleId;
  HomeAvailabilityRepository? _repo;
  bool _mutationPending = false;

  @override
  HomeAvailability build() {
    final generation = ++_generation;
    final session = ref.watch(sessionControllerProvider);
    final user = session.user;
    _driverId = user?.id;
    _repo = ref.watch(homeAvailabilityRepositoryProvider);
    _mutationPending = false;
    _vehicleId = null;
    ref.onDispose(() {
      ++_generation;
    });
    if (user == null ||
        user.role != RideRole.driver ||
        user.isBlocked ||
        user.driverApprovalStatus != DriverApprovalStatus.approved ||
        _repo == null) {
      _driverId = null;
      return const HomeAvailability(
        HomeAvailabilityPhase.unauthorized,
        reason:
            'Approved Driver access and backend configuration are required.',
      );
    }
    Future.microtask(() async {
      if (generation == _generation) await refresh();
    });
    return const HomeAvailability(HomeAvailabilityPhase.loading);
  }

  Future<void> refresh() async {
    if (_mutationPending) return;
    await _read(++_generation);
  }

  Future<void> _read(int generation, {bool uncertain = false}) async {
    final id = _driverId;
    final repo = _repo;
    if (id == null || repo == null) return;
    try {
      final snapshot = await repo.read(id);
      if (generation != _generation || id != _driverId) return;
      if (snapshot.state != DriverAvailabilityState.offline &&
          (snapshot.vehicleId == null ||
              snapshot.vehicleId!.isEmpty ||
              snapshot.vehicleId != snapshot.eligibleVehicleId)) {
        throw const FormatException('Unverified vehicle');
      }
      _vehicleId = snapshot.eligibleVehicleId;
      state = HomeAvailability(
        uncertain ? HomeAvailabilityPhase.unknown : HomeAvailabilityPhase.ready,
        reason: uncertain
            ? 'Change outcome unknown. Current server status shown. Check availability before retrying.'
            : null,
        state: snapshot.state,
        version: snapshot.version,
        vehicleId: snapshot.eligibleVehicleId,
      );
    } on HomeAvailabilityUnauthorized {
      if (generation == _generation) {
        state = const HomeAvailability(
          HomeAvailabilityPhase.unauthorized,
          reason: 'Driver approval or session is no longer valid.',
        );
      }
    } on Object {
      if (generation == _generation) {
        state = const HomeAvailability(
          HomeAvailabilityPhase.unavailable,
          reason: 'Availability could not be verified. Retry status check.',
        );
      }
    }
  }

  Future<void> setOnline(bool online) async {
    final current = state;
    final id = _driverId;
    final repo = _repo;
    if (_mutationPending ||
        current.phase != HomeAvailabilityPhase.ready ||
        id == null ||
        repo == null ||
        current.version == null) {
      return;
    }
    if (current.state == DriverAvailabilityState.reserved ||
        current.state == DriverAvailabilityState.onTrip) {
      return;
    }
    final vehicle = _vehicleId;
    if (online && (vehicle == null || vehicle.isEmpty)) {
      state = const HomeAvailability(
        HomeAvailabilityPhase.unavailable,
        reason: 'An active owned vehicle is required to go online.',
      );
      return;
    }
    final generation = ++_generation;
    _mutationPending = true;
    state = HomeAvailability(
      HomeAvailabilityPhase.pending,
      state: current.state,
      version: current.version,
      vehicleId: current.vehicleId,
    );
    var uncertain = false;
    try {
      await repo.set(id, vehicle ?? '', online, current.version!);
    } on Object {
      // A matching later read cannot identify which command changed the row.
      uncertain = true;
    }
    if (generation != _generation) return;
    await _read(generation, uncertain: uncertain);
    if (generation == _generation) _mutationPending = false;
  }
}
