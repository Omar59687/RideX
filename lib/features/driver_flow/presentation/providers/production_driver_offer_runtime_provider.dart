import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/repositories/driver_eligibility_repository.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_offer_discovery_port.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/data/driver_offer_command_journal.dart';
import 'package:ridex/features/driver_flow/data/polling_canonical_driver_offer_delivery.dart';
import 'package:ridex/features/driver_flow/data/supabase_canonical_driver_port.dart';
import 'package:ridex/features/driver_flow/presentation/providers/canonical_driver_presentation_controller.dart';
import 'package:ridex/features/driver_flow/presentation/providers/controlled_driver_runtime.dart';

/// Session-scoped production composition seam. Tests can replace transport
/// inputs while exercising the same discovery, journal and presentation owner.
final class ProductionDriverOfferInputs {
  const ProductionDriverOfferInputs({
    required this.port,
    required this.discovery,
    required this.authEvents,
    required this.release,
  });
  final CanonicalDriverPort port;
  final CanonicalDriverOfferDiscoveryPort discovery;
  final Stream<void> authEvents;
  final Future<void> Function() release;
}

final productionDriverOfferInputsProvider =
    Provider.autoDispose<ProductionDriverOfferInputs?>((ref) {
  final session = ref.watch(sessionControllerProvider);
  final user = session.user;
  if (session.status != SessionStatus.authenticated ||
      user?.role != RideRole.driver ||
      user?.isBlocked != false ||
      user?.driverApprovalStatus != DriverApprovalStatus.approved) {
    return null;
  }
  final access = ref
      .watch(supabaseInitializationProvenanceProvider)
      .driverAccess(ref.watch(driverRestorationBackendsProvider));
  final auth = ref.watch(authServiceProvider);
  if (access == null ||
      auth == null ||
      access.client?.auth.currentUser?.id != user?.id) {
    return null;
  }
  try {
    final port = SupabaseCanonicalDriverPort.create(access: access, auth: auth);
    if (!port.currentOwner.isUsable ||
        port.currentOwner.driverId?.toLowerCase() != user?.id.toLowerCase()) {
      unawaited(port.dispose());
      return null;
    }
    return ProductionDriverOfferInputs(
      port: port,
      discovery: port,
      authEvents: auth.authStateChanges(),
      release: port.dispose,
    );
  } on Object {
    return null;
  }
});

final driverCanonicalOfferRuntimeProvider =
    Provider.autoDispose<ProductionDriverOfferRuntime?>((ref) {
  final session = ref.watch(sessionControllerProvider);
  final inputs = ref.watch(productionDriverOfferInputsProvider);
  if (inputs == null || !ProductionDriverOfferRuntime.accepts(session)) {
    return null;
  }
  final runtime = ProductionDriverOfferRuntime(
    inputs: inputs,
    session: session,
    journal: ref.watch(driverOfferCommandJournalProvider),
    sessionCurrent: () =>
        identical(ref.read(sessionControllerProvider), session),
    onTerminalTrip: () => scheduleMicrotask(
      () => ref.invalidate(productionDriverOfferInputsProvider),
    ),
  );
  ref.listen(
      sessionControllerProvider, (_, next) => runtime.observeSession(next));
  ref.onDispose(runtime.dispose);
  return runtime;
});

/// Existing Y03 discovery/controller with a production-authorized authenticated
/// owner. Every offer mutation is permanently reserved before its one RPC.
final class ProductionDriverOfferRuntime {
  ProductionDriverOfferRuntime({
    required ProductionDriverOfferInputs inputs,
    required SessionState session,
    required DriverOfferCommandJournal journal,
    required bool Function() sessionCurrent,
    required void Function() onTerminalTrip,
  })  : _inputs = inputs,
        _session = ValueNotifier(session) {
    _port = _JournaledDriverOfferPort(
      inputs: inputs,
      journal: journal,
      active: () => !_stopped && sessionCurrent(),
    );
    repository = CanonicalDriverRepository(_port, offerCommandsEnabled: true);
    delivery = PollingCanonicalDriverOfferDelivery(
      port: _port,
      session: _session,
      authorityInvalidations: _invalidations,
      enabled: true,
    );
    controller = CanonicalDriverPresentationController(
      repository: repository,
      session: _session,
      authorityInvalidations: _invalidations,
      delivery: delivery,
      enabled: true,
      offerActionsEnabled: true,
    );
    _controllerListener = () {
      final trip = controller.view.trip;
      if (!_stopped &&
          !_terminalNotified &&
          trip != null &&
          _terminalStatus(trip.status)) {
        _terminalNotified = true;
        onTerminalTrip();
      }
    };
    controller.addListener(_controllerListener);
    try {
      _auth = inputs.authEvents.listen((_) {
        if (!_port.currentOwner.isUsable) invalidate();
      },
          onError: (Object _, StackTrace __) => invalidate(),
          onDone: invalidate);
    } on Object {
      invalidate();
    }
  }

  static bool accepts(SessionState state) =>
      state.status == SessionStatus.authenticated &&
      state.role == RideRole.driver &&
      state.user?.isBlocked == false &&
      state.user?.driverApprovalStatus == DriverApprovalStatus.approved;

  final ProductionDriverOfferInputs _inputs;
  final ValueNotifier<SessionState> _session;
  final _invalidations = ValueNotifier<int>(0);
  late final _JournaledDriverOfferPort _port;
  late final CanonicalDriverRepository repository;
  late final PollingCanonicalDriverOfferDelivery delivery;
  late final CanonicalDriverPresentationController controller;
  late final void Function() _controllerListener;
  StreamSubscription<void>? _auth;
  bool _stopped = false, _disposed = false;
  bool _terminalNotified = false;

  void observeSession(SessionState next) {
    if (!_stopped && !identical(next, _session.value)) {
      _session.value = next;
      invalidate();
    }
  }

  void invalidate() {
    if (_stopped) return;
    _stopped = true;
    _invalidations.value++;
    delivery.dispose();
    unawaited(_auth?.cancel());
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    invalidate();
    controller.removeListener(_controllerListener);
    controller.dispose();
    repository.dispose();
    _session.dispose();
    _invalidations.dispose();
    unawaited(_inputs.release().catchError((Object _) {}));
  }
}

bool _terminalStatus(DriverTripLifecycleStatus status) => {
      DriverTripLifecycleStatus.completed,
      DriverTripLifecycleStatus.cancelledByRider,
      DriverTripLifecycleStatus.cancelledByDriver,
      DriverTripLifecycleStatus.cancelledByAdmin,
      DriverTripLifecycleStatus.failed,
    }.contains(status);

/// Adds at-most-once durable reservation to the canonical Y03 port. Reads and
/// the eventual RPC stay on the same captured authenticated session.
final class _JournaledDriverOfferPort
    implements CanonicalDriverPort, CanonicalDriverOfferDiscoveryPort {
  _JournaledDriverOfferPort({
    required ProductionDriverOfferInputs inputs,
    required DriverOfferCommandJournal journal,
    required bool Function() active,
  })  : _inputs = inputs,
        _journal = journal,
        _active = active,
        _owner = inputs.port.currentOwner,
        _sdkSession = inputs.port.sessionIdentity;

  final ProductionDriverOfferInputs _inputs;
  final DriverOfferCommandJournal _journal;
  final bool Function() _active;
  final DriverAuthorityOwner _owner;
  final Object? _sdkSession;

  void _check() {
    final current = _inputs.port.currentOwner;
    if (!_active() ||
        !_owner.isUsable ||
        !current.isUsable ||
        !_owner.sameOwner(current) ||
        _sdkSession == null ||
        !identical(_sdkSession, _inputs.port.sessionIdentity) ||
        !_owner.sameOwner(_inputs.discovery.currentOwner) ||
        !identical(_sdkSession, _inputs.discovery.sessionIdentity)) {
      throw const DriverEligibilityReadException(
        DriverEligibilityFailure.sessionInvalidated,
      );
    }
  }

  Future<T> _read<T>(Future<T> Function() action) async {
    _check();
    final value = await action();
    _check();
    return value;
  }

  @override
  DriverAuthorityOwner get currentOwner {
    try {
      _check();
      return _inputs.port.currentOwner;
    } on Object {
      return DriverAuthorityOwner(
        driverId: null,
        backend: _owner.backend,
        epoch: -1,
        hasValidSession: false,
      );
    }
  }

  @override
  Object? get sessionIdentity =>
      _active() ? _inputs.port.sessionIdentity : null;
  @override
  Future<Map<String, Object?>?> readUser(String id) =>
      _read(() => _inputs.port.readUser(id));
  @override
  Future<Map<String, Object?>?> readDriverProfile(String id) =>
      _read(() => _inputs.port.readDriverProfile(id));
  @override
  Future<Map<String, Object?>?> readAvailability() =>
      _read(() => _inputs.port.readAvailability());
  @override
  Future<Map<String, Object?>?> readOffer(String id) =>
      _read(() => _inputs.port.readOffer(id));
  @override
  Future<Map<String, Object?>?> readBooking(String id) =>
      _read(() => _inputs.port.readBooking(id));
  @override
  Future<Map<String, Object?>?> readTrip(String id) =>
      _read(() => _inputs.port.readTrip(id));
  @override
  Future<Map<String, Object?>?> readTripForBooking(String id) =>
      _read(() => _inputs.port.readTripForBooking(id));
  @override
  Future<List<Map<String, Object?>>> readOfferedRows(DateTime after) async {
    final rows = await _read(() => _inputs.discovery.readOfferedRows(after));
    if (rows.any((row) => row['driver_id'] != _owner.driverId)) {
      throw const DriverEligibilityReadException(
        DriverEligibilityFailure.foreignIdentity,
      );
    }
    return rows;
  }

  @override
  Future<Object?> acceptOffer(String id, int version, String key) =>
      _dispatch(id, version, key, true);
  @override
  Future<Object?> declineOffer(String id, int version, String key) =>
      _dispatch(id, version, key, false);
  @override
  Future<Object?> reachTripStop(
          String id, int sequence, int version, String key) =>
      _read(() => _inputs.port.reachTripStop(id, sequence, version, key));

  Future<Object?> _dispatch(
      String id, int version, String key, bool accept) async {
    _check();
    final driverId = _owner.driverId!;
    await _journal.reserve(_owner.backend, driverId, id, version, key, accept);
    _check();
    final eligibility = await DriverEligibilityRepository(this).validate();
    _check();
    if (eligibility is! DriverEligible ||
        !_owner.sameOwner(eligibility.owner)) {
      throw StateError('Driver is no longer eligible for this offer.');
    }
    final offer = await readOffer(id);
    final availability = await readAvailability();
    final expiresAt = DateTime.tryParse(offer?['expires_at'] as String? ?? '');
    if (offer == null ||
        offer['id'] != id ||
        offer['driver_id'] != driverId ||
        offer['version'] != version ||
        offer['status'] != 'offered' ||
        offer['_serverLive'] != true ||
        expiresAt == null ||
        availability?['state'] != 'reserved' ||
        availability?['reserved_booking_request_id'] !=
            offer['booking_request_id'] ||
        availability?['vehicle_id'] != offer['vehicle_id']) {
      throw StateError('Original offer is no longer actionable.');
    }
    return accept
        ? _read(() => _inputs.port.acceptOffer(id, version, key))
        : _read(() => _inputs.port.declineOffer(id, version, key));
  }
}
