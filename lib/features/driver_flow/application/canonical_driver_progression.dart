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
  bool _busy = false;
  bool _disposed = false;
  bool _unverified = false;
  int? _uncertainVersion;

  CanonicalDriverTrip? get trip =>
      !_disposed && isCurrent() && !_unverified ? _trip : null;
  bool get busy => _busy;
  bool get unverified => _unverified || _uncertainVersion != null;
  bool get canRefresh => !_disposed && !_busy && isCurrent();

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

  Future<void> refresh() async {
    if (!canRefresh) return;
    _busy = true;
    notifyListeners();
    try {
      await _read();
    } on Object {
      _unverified = true;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _read() async {
    final result = await repository.restoreActiveTrip(pinned: _trip);
    if (_disposed || !isCurrent()) return;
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
    _busy = true;
    notifyListeners();
    try {
      final check = await repository.inspectTransition(
        tripId: displayed.id,
        expectedVersion: displayed.version,
        requestedStatus: next,
      );
      if (_disposed || !isCurrent()) return;
      if (check.outcome != CanonicalDriverOutcome.observed ||
          !_matches(check.trip)) {
        _unverified = true;
        return;
      }
      if (next != DriverTripLifecycleStatus.cancelledByDriver) {
        final vehicle = await (readAssignedVehicle?.call(displayed.vehicleId) ??
            readVehicle?.call());
        if (_disposed || !isCurrent()) return;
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
      if (!_disposed && isCurrent()) await _read();
    } on Object {
      _unverified = true;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
