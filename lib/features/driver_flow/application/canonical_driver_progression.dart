import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import '../data/canonical_driver_repository.dart';
import '../domain/driver_trip_transition_policy.dart';

/// A route-owned view of the assigned Cash trip and its intermediate commands.
/// Each action revalidates the displayed version before sending. An uncertain
/// command permits only a fresh read, which must prove a newer state to unlock.
final class CanonicalDriverProgression extends ChangeNotifier {
  CanonicalDriverProgression({
    required this.repository,
    required this.driverId,
    this.vehicleId,
    required this.isCurrent,
    required this.dispatch,
    this.readVehicle,
    this.readAssignedVehicle,
  });

  final CanonicalDriverRepository repository;
  final String driverId;
  final String? vehicleId;
  final bool Function() isCurrent;
  final Future<void> Function(
    CanonicalDriverTrip trip,
    DriverTripLifecycleStatus status,
    String key,
  ) dispatch;
  final Future<Map<String, Object?>?> Function()? readVehicle;
  final Future<Map<String, Object?>?> Function(String)? readAssignedVehicle;
  CanonicalDriverTrip? _trip;
  bool _submitting = false;
  bool _manualRefreshing = false;
  bool _silentRefreshing = false;
  bool _disposed = false;
  bool _unverified = false;
  int? _uncertainVersion;
  int _operationGeneration = 0;

  CanonicalDriverTrip? get trip =>
      !_disposed && isCurrent() && !_unverified ? _trip : null;
  bool get busy => _submitting || _manualRefreshing;
  bool get unverified => _unverified || _uncertainVersion != null;
  bool get canRefresh => !_disposed && !busy && isCurrent();

  DriverTripLifecycleStatus? get nextStatus => switch (trip?.status) {
        DriverTripLifecycleStatus.accepted =>
          DriverTripLifecycleStatus.driverArriving,
        DriverTripLifecycleStatus.driverArriving =>
          DriverTripLifecycleStatus.driverArrived,
        DriverTripLifecycleStatus.driverArrived =>
          DriverTripLifecycleStatus.inProgress,
        _ => null,
      };

  bool get canAdvance => canRefresh && !unverified && nextStatus != null;

  bool _matches(CanonicalDriverTrip? trip) =>
      trip != null &&
      trip.driverId == driverId &&
      (vehicleId == null || trip.vehicleId == vehicleId);

  bool _sameObservedTrip(CanonicalDriverTrip? a, CanonicalDriverTrip? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a.id != b.id ||
        a.version != b.version ||
        a.status != b.status ||
        a.stops.length != b.stops.length) {
      return false;
    }
    for (var i = 0; i < a.stops.length; i++) {
      final sa = a.stops[i];
      final sb = b.stops[i];
      if (sa.sequence != sb.sequence ||
          sa.label != sb.label ||
          sa.reached != sb.reached ||
          sa.reachedAt != sb.reachedAt ||
          sa.point.latitude != sb.point.latitude ||
          sa.point.longitude != sb.point.longitude) {
        return false;
      }
    }
    return true;
  }

  Future<void> refresh({bool silent = false}) async {
    if (_disposed ||
        _submitting ||
        _manualRefreshing ||
        _silentRefreshing ||
        !isCurrent()) {
      return;
    }
    final generation = ++_operationGeneration;
    if (silent) {
      _silentRefreshing = true;
      final previousTrip = _trip;
      final previousUnverified = _unverified;
      final previousUncertain = _uncertainVersion;
      try {
        await _read(generation: generation);
      } on Object {
        if (!_disposed && generation == _operationGeneration && isCurrent()) {
          _unverified = true;
        }
      } finally {
        if (generation == _operationGeneration) {
          _silentRefreshing = false;
          final changed = !_sameObservedTrip(previousTrip, _trip) ||
              previousUnverified != _unverified ||
              previousUncertain != _uncertainVersion;
          if (!_disposed && changed) notifyListeners();
        }
      }
      return;
    }

    _manualRefreshing = true;
    notifyListeners();
    try {
      await _read(generation: generation);
    } on Object {
      if (!_disposed && generation == _operationGeneration && isCurrent()) {
        _unverified = true;
      }
    } finally {
      if (generation == _operationGeneration) {
        _manualRefreshing = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  Future<void> _read({required int generation}) async {
    final result = await repository.restoreActiveTrip(pinned: _trip);
    if (_disposed || generation != _operationGeneration || !isCurrent()) {
      return;
    }
    final observed = result.trip;
    _unverified = result.outcome != CanonicalDriverOutcome.observed ||
        (observed != null && !_matches(observed));
    if (_unverified) return;
    _trip = observed;
    if (_uncertainVersion case final version?
        when observed != null && observed.version > version) {
      _uncertainVersion = null;
    }
  }

  Future<void> advance() async {
    final next = nextStatus;
    if (next != null) await _submit(next);
  }

  bool get canCancel {
    final displayed = trip;
    return displayed != null &&
        canRefresh &&
        !unverified &&
        DriverTripTransitionPolicy.allows(
          displayed.status,
          DriverTripLifecycleStatus.cancelledByDriver,
        );
  }

  Future<void> cancel() async {
    if (canCancel) await _submit(DriverTripLifecycleStatus.cancelledByDriver);
  }

  Future<void> _submit(DriverTripLifecycleStatus next) async {
    final displayed = trip;
    if (!canRefresh ||
        unverified ||
        displayed == null ||
        !DriverTripTransitionPolicy.allows(displayed.status, next)) {
      return;
    }
    final generation = ++_operationGeneration;
    _silentRefreshing = false;
    _submitting = true;
    notifyListeners();
    try {
      final check = await repository.inspectTransition(
        tripId: displayed.id,
        expectedVersion: displayed.version,
        requestedStatus: next,
      );
      if (_disposed || generation != _operationGeneration || !isCurrent()) {
        return;
      }
      if (check.outcome != CanonicalDriverOutcome.observed ||
          !_matches(check.trip)) {
        _unverified = true;
        return;
      }
      if (next != DriverTripLifecycleStatus.cancelledByDriver) {
        final vehicle = await (readAssignedVehicle?.call(displayed.vehicleId) ??
            readVehicle?.call());
        if (_disposed || generation != _operationGeneration || !isCurrent()) {
          return;
        }
        if (vehicle?['id'] != displayed.vehicleId ||
            vehicle?['driver_id'] != driverId ||
            vehicle?['is_active'] != true) {
          _unverified = true;
          return;
        }
      }

      final random = Random.secure();
      final key = 'driver-progress-${random.nextInt(1 << 32)}-'
          '${random.nextInt(1 << 32)}-${random.nextInt(1 << 32)}';
      _uncertainVersion = displayed.version;
      try {
        await dispatch(displayed, next, key)
            .timeout(const Duration(seconds: 12));
      } on Object {
        // Read the canonical outcome even if the write response was lost.
      }
      if (!_disposed && generation == _operationGeneration && isCurrent()) {
        await _read(generation: generation);
      }
    } on Object {
      if (!_disposed && generation == _operationGeneration && isCurrent()) {
        _unverified = true;
      }
    } finally {
      if (generation == _operationGeneration) {
        _submitting = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
