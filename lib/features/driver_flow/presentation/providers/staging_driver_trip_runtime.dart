import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/providers/diagnostics_providers.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/driver_location/driver_tracking_connection.dart';
import 'package:ridex/core/services/driver_location/supabase_driver_tracking_connection.dart';
import 'package:ridex/features/trips/application/driver_cash_completion_controller.dart';
import '../../application/canonical_driver_progression.dart';
import '../../application/driver_completion_interaction.dart';
import '../../data/canonical_driver_repository.dart';
import '../../data/supabase_canonical_driver_port.dart';
import 'controlled_driver_runtime.dart';

/// Supplied by the approved debug acceptance entrypoint only.
final stagingDriverTripTargetProvider =
    Provider<CanonicalDriverTestTarget?>((ref) => null);

final stagingDriverTripRuntimeProvider =
    Provider.autoDispose<StagingDriverTripRuntime?>((ref) {
  final target = ref.watch(stagingDriverTripTargetProvider);
  if (!kDebugMode ||
      target == null ||
      !ref.watch(driverCashRuntimeEnabledProvider)) {
    return null;
  }
  final session = ref.watch(sessionControllerProvider);
  final controller = ref.watch(driverCashCompletionProvider.notifier);
  final source = controller?.recovery.source;
  final access = source?.verifiedAccess;
  final client = access?.client;
  if (controller == null ||
      source == null ||
      access == null ||
      client == null ||
      target.driverId != session.user?.id ||
      target.backend.endpoint != access.backend.endpoint) {
    return null;
  }
  final port = SupabaseCanonicalDriverPort.borrow(
    access: access,
    binding: controller.recovery.authority,
  );
  final connection = SupabaseDriverTrackingConnection(
    client,
    ref.read(appErrorReporterProvider),
    topic: 'ridex:staging-cash:${DateTime.now().microsecondsSinceEpoch}',
  );
  final connected = ValueNotifier(false);
  var ownerCurrent = true;
  String? expectedHandoffTripId;
  bool sessionCurrent() =>
      ownerCurrent &&
      identical(ref.read(sessionControllerProvider), session) &&
      identical(access.client, client) &&
      source.isCurrent;
  Future<Map<String, Object?>?> readVehicle() async => await client
      .from('vehicles')
      .select('id,driver_id,is_active')
      .eq('id', target.vehicleId)
      .eq('driver_id', target.driverId)
      .maybeSingle();
  final repository = CanonicalDriverRepository(port);
  final progression = CanonicalDriverProgression(
    repository: repository,
    driverId: target.driverId,
    vehicleId: target.vehicleId,
    isCurrent: () => connected.value && sessionCurrent(),
    dispatch: port.advanceCashTrip,
    readVehicle: readVehicle,
  );
  final completion = CanonicalDriverCompletionInteraction(
    configuration: DriverCompletionInteractionConfiguration(
      backend: access.backend,
      driverId: target.driverId,
      vehicleId: target.vehicleId,
      reviewedNonproduction: true,
      enabled: true,
    ),
    port: port,
    loadContext: () async {
      final displayed = progression.trip;
      if (displayed == null ||
          (expectedHandoffTripId != null && displayed.id != expectedHandoffTripId) ||
          displayed.status != DriverTripLifecycleStatus.inProgress ||
          progression.unverified) {
        return null;
      }
      final context = await source.load();
      return context?.command.tripId == displayed.id &&
              context?.command.expectedTripVersion == displayed.version
          ? context
          : null;
    },
    readVehicle: readVehicle,
    connected: connected,
    sessionCurrent: sessionCurrent,
  );
  final runtime = StagingDriverTripRuntime._(
    progression: progression,
    completion: completion,
    connected: connected,
    connection: connection,
    revokeAuthority: () => ownerCurrent = false,
    restrictTrip: (tripId) => expectedHandoffTripId ??= tripId,
    releaseReads: () {
      repository.dispose();
      unawaited(port.dispose());
    },
  );
  void refreshAfterCompletion() {
    if (controller.state ==
            DriverCashCompletionState.completedReceiptVerified ||
        controller.state ==
            DriverCashCompletionState.completedReceiptUnverified) {
      unawaited(progression.refresh());
    }
  }

  controller.addListener(refreshAfterCompletion);
  ref.onDispose(() => controller.removeListener(refreshAfterCompletion));
  ref.onDispose(runtime.dispose);
  unawaited(Future<void>.microtask(runtime.connect));
  return runtime;
});

/// A loss of connection or foreground authority retires this route owner.
/// The durable completion controller remains responsible for recovery.
final class StagingDriverTripRuntime {
  StagingDriverTripRuntime._({
    required this.progression,
    required this.completion,
    required this.connected,
    required DriverTrackingConnection connection,
    required VoidCallback revokeAuthority,
    required String Function(String) restrictTrip,
    required VoidCallback releaseReads,
  })  : _connection = connection,
        _revokeAuthority = revokeAuthority,
        _restrictTrip = restrictTrip,
        _releaseReads = releaseReads;

  final CanonicalDriverProgression progression;
  final CanonicalDriverCompletionInteraction completion;
  final ValueNotifier<bool> connected;
  final DriverTrackingConnection _connection;
  final VoidCallback _revokeAuthority;
  final String Function(String) _restrictTrip;

  bool restrictToTrip(String id) => !_retired && _restrictTrip(id) == id;
  final VoidCallback _releaseReads;
  StreamSubscription<DriverTrackingConnectionEvent>? _subscription;
  bool _retired = false;
  bool _disposed = false;

  Future<void> connect() async {
    if (_retired || _subscription != null) return;
    _subscription = _connection.events.listen((event) {
      if (_retired) return;
      if (event.status != DriverTrackingConnectionStatus.subscribed) {
        invalidate();
      } else if (!connected.value) {
        connected.value = true;
        unawaited(progression.refresh());
      }
    }, onError: (Object _) => invalidate(), onDone: invalidate);
    try {
      await _connection.connect();
    } on Object {
      invalidate();
    }
  }

  void invalidate({bool deferNotification = false}) {
    if (_retired) return;
    _retired = true;
    _revokeAuthority();
    if (deferNotification) {
      scheduleMicrotask(() {
        if (!_disposed) connected.value = false;
      });
    } else {
      connected.value = false;
    }
    unawaited(_subscription?.cancel());
    unawaited(_connection.disconnect());
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    invalidate(deferNotification: true);
    completion.dispose();
    progression.dispose();
    connected.dispose();
    _releaseReads();
    unawaited(_connection.dispose());
  }
}
