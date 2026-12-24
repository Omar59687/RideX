import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/trips/application/driver_cash_completion_controller.dart';
import 'package:ridex/features/trips/application/driver_completion_coordinator.dart';
import '../../application/driver_completion_interaction.dart';
import '../../data/canonical_driver_repository.dart';
import '../../data/supabase_canonical_driver_port.dart';

/// Supplies a session-owned gate using the SAME verified normal-user
/// client/source as `driverCashCompletionProvider` when backend configuration
/// is present. Stays `null` when `EnvConfig.hasBackendConfig` is `false` so
/// offline tests and unconfigured builds fail closed without mounting the
/// completion provider.
final driverCompletionInteractionGateProvider =
    Provider.autoDispose<DriverCompletionInteraction?>((ref) {
  if (!EnvConfig.hasBackendConfig ||
      !ref.watch(driverCashRuntimeEnabledProvider)) {
    return null;
  }
  final session = ref.watch(sessionControllerProvider);
  final controller = ref.watch(driverCashCompletionProvider.notifier);
  final source = controller?.recovery.source;
  final access = source?.verifiedAccess;
  final client = access?.client;
  final driverId = session.user?.id;
  if (controller == null ||
      source == null ||
      access == null ||
      client == null ||
      driverId == null) {
    return null;
  }
  final port = SupabaseCanonicalDriverPort.borrow(
    access: access,
    binding: controller.recovery.authority,
  );
  final repository = CanonicalDriverRepository(port);
  var active = true;
  bool sessionCurrent() =>
      active &&
      identical(ref.read(sessionControllerProvider), session) &&
      identical(access.client, client) &&
      source.isCurrent;
  final interaction = _ConfiguredDriverCompletionInteraction(
    driverId: driverId,
    port: port,
    repository: repository,
    loadContext: source.load,
    readVehicle: (vehicleId) async => await client
        .from('vehicles')
        .select('id,driver_id,is_active')
        .eq('id', vehicleId)
        .eq('driver_id', driverId)
        .maybeSingle(),
    sessionCurrent: sessionCurrent,
  );
  ref.onDispose(() {
    active = false;
    interaction.dispose();
    repository.dispose();
    unawaited(port.dispose());
  });
  return interaction;
});

/// Borrow the existing one-attempt coordinator/controller; never duplicate state.
final driverCompletionInteractionControllerProvider =
    Provider.autoDispose<DriverCashCompletionController?>((ref) {
  final interaction = ref.watch(driverCompletionInteractionGateProvider);
  if (interaction == null) return null;
  final controller = ref.watch(driverCashCompletionProvider.notifier);
  if (controller == null) return null;
  controller.bindInteraction(interaction);
  ref.onDispose(
      () => controller.invalidateInteraction(deferNotification: true));
  return controller;
});

final class _ConfiguredDriverCompletionInteraction extends ChangeNotifier
    implements DriverCompletionInteraction {
  _ConfiguredDriverCompletionInteraction({
    required this.driverId,
    required CanonicalDriverPort port,
    required CanonicalDriverRepository repository,
    required this.loadContext,
    required this.readVehicle,
    required this.sessionCurrent,
  })  : _port = port,
        _owner = port.currentOwner,
        _session = port.sessionIdentity,
        _repository = repository;

  final String driverId;
  final CanonicalDriverPort _port;
  final DriverAuthorityOwner _owner;
  final Object? _session;
  final CanonicalDriverRepository _repository;
  final Future<CanonicalDriverCompletionContext?> Function() loadContext;
  final Future<Map<String, Object?>?> Function(String vehicleId) readVehicle;
  final bool Function() sessionCurrent;
  bool _disposed = false;

  @override
  bool get isCurrent {
    try {
      return !_disposed &&
          sessionCurrent() &&
          isCanonicalTripId(driverId) &&
          _owner.isUsable &&
          _owner.sameOwner(_port.currentOwner) &&
          _session != null &&
          identical(_session, _port.sessionIdentity) &&
          driverId.toLowerCase() == _owner.driverId?.toLowerCase();
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> verify({DriverCompleteTripCommand? expected}) async {
    if (!isCurrent) return false;
    try {
      final context = await loadContext();
      if (!isCurrent ||
          context == null ||
          context.driverId.toLowerCase() != driverId.toLowerCase() ||
          (expected != null && !context.command.isExactReplayOf(expected))) {
        return false;
      }
      final result = await _repository.inspectTransition(
        tripId: context.command.tripId,
        expectedVersion: context.command.expectedTripVersion,
        requestedStatus: DriverTripLifecycleStatus.completed,
      );
      final vehicleId = result.trip?.vehicleId;
      if (!isCurrent ||
          result.outcome != CanonicalDriverOutcome.observed ||
          vehicleId == null ||
          !isCanonicalTripId(vehicleId)) {
        return false;
      }
      final vehicle = await readVehicle(vehicleId);
      return isCurrent &&
          vehicle?['id'] == vehicleId.toLowerCase() &&
          vehicle?['driver_id'] == driverId.toLowerCase() &&
          vehicle?['is_active'] == true;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> confirmCompleted(DriverCompleteTripCommand command) async {
    if (!isCurrent) return false;
    try {
      final result = await _repository.readTrip(command.tripId);
      final trip = result.trip;
      return isCurrent &&
          result.outcome == CanonicalDriverOutcome.observed &&
          trip != null &&
          trip.id == command.tripId.toLowerCase() &&
          trip.driverId == driverId.toLowerCase() &&
          trip.status == DriverTripLifecycleStatus.completed &&
          trip.version > command.expectedTripVersion;
    } on Object {
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
