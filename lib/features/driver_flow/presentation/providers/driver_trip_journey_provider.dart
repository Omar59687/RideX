import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/diagnostics_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/google_route_repository.dart';
import '../../application/canonical_driver_progression.dart';
import '../../data/canonical_driver_repository.dart';
import '../../data/driver_trip_journey_port.dart';
import 'controlled_driver_runtime.dart';
import 'driver_home_runtime.dart';

String? driverJourneyPath(DriverTripLifecycleStatus status) => switch (status) {
      DriverTripLifecycleStatus.accepted ||
      DriverTripLifecycleStatus.driverArriving ||
      DriverTripLifecycleStatus.driverArrived =>
        '/driver/arrival',
      DriverTripLifecycleStatus.inProgress => '/driver/trip',
      _ => null,
    };

final driverTripJourneyProvider = ChangeNotifierProvider.autoDispose
    .family<DriverTripJourney?, bool>((ref, foreground) {
  if (!foreground) return null;
  final session = ref.watch(sessionControllerProvider);
  if (!ControlledDriverRuntime.accepts(session)) return null;
  final factory = ref.watch(driverHomePortFactoryProvider);
  final homePort = factory();
  if (homePort == null) return null;
  final owner = homePort.currentOwner;
  final identity = homePort.sessionIdentity;
  if (homePort is! DriverTripJourneyPort ||
      !owner.isUsable ||
      identity == null ||
      owner.driverId != session.user?.id.toLowerCase()) {
    unawaited(homePort.dispose());
    return null;
  }
  final port = homePort as DriverTripJourneyPort;
  var current = true;
  final repository = CanonicalDriverRepository(port);
  final progression = CanonicalDriverProgression(
    repository: repository,
    driverId: owner.driverId!,
    isCurrent: () =>
        current &&
        identical(ref.read(sessionControllerProvider), session) &&
        owner.sameOwner(port.currentOwner) &&
        identical(identity, port.sessionIdentity),
    dispatch: port.advanceCashTrip,
    readAssignedVehicle: port.readJourneyVehicle,
  );
  return DriverTripJourney(
    progression: progression,
    port: port,
    release: () {
      current = false;
      repository.dispose();
      unawaited(homePort.dispose());
    },
  );
});

typedef DriverJourneyRouteReader = Future<RouteResult?> Function(RouteRequest);

/// Use the authenticated route service directly. The general route repository
/// can resolve to mock routing when the application is unconfigured.
final driverJourneyRouteReaderProvider =
    Provider<DriverJourneyRouteReader>((ref) {
  final service = ref.watch(routeServiceProvider);
  if (service == null) return (_) async => null;
  final repository = GoogleRouteRepository(
    service,
    errorReporter: ref.watch(appErrorReporterProvider),
  );
  return repository.calculateRoute;
});

final class DriverTripJourney extends ChangeNotifier {
  DriverTripJourney({
    required this.progression,
    required this.port,
    required VoidCallback release,
  }) : _release = release {
    progression.addListener(_changed);
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(progression.refresh(silent: true));
    });
    // Avoid notifying Riverpod while it creates the route provider.
    scheduleMicrotask(() {
      if (!_disposed) unawaited(progression.refresh());
    });
  }

  final CanonicalDriverProgression progression;
  final DriverTripJourneyPort port;
  final VoidCallback _release;
  late final Timer _poll;
  bool _disposed = false;
  bool _checked = false;
  (String, int)? _detailKey;
  DriverJourneyDetails? _details;
  Object? _detailsRead;

  bool get checked => _checked;

  DriverJourneyDetails? get details {
    final trip = progression.trip;
    return trip != null && (trip.id, trip.version) == _detailKey
        ? _details
        : null;
  }

  void _changed() {
    if (_disposed) return;
    if (!progression.busy) _checked = true;
    final trip = progression.trip;
    if (trip != null && driverJourneyPath(trip.status) != null) {
      final key = (trip.id, trip.version);
      if (key != _detailKey) {
        _detailKey = key;
        _details = null;
        unawaited(_loadDetails(trip, key));
      } else if (_details == null &&
          _detailsRead == null &&
          !progression.busy) {
        unawaited(_loadDetails(trip, key));
      }
    } else {
      _detailKey = null;
      _details = null;
      _detailsRead = null;
    }
    notifyListeners();
  }

  Future<void> _loadDetails(CanonicalDriverTrip trip, (String, int) key) async {
    final read = _detailsRead = Object();
    try {
      final details = await port.readJourney(trip).timeout(
            const Duration(seconds: 8),
          );
      if (!_disposed &&
          progression.isCurrent() &&
          identical(read, _detailsRead)) {
        _details = details;
        notifyListeners();
      }
    } on Object {
      // Missing display projection leaves commands under canonical preflight.
    } finally {
      if (identical(read, _detailsRead)) _detailsRead = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _poll.cancel();
    progression.removeListener(_changed);
    _release();
    progression.dispose();
    super.dispose();
  }
}
