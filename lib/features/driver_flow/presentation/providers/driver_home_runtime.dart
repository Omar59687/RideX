import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import '../../data/canonical_driver_repository.dart';
import '../../data/driver_offer_command_journal.dart';
import '../../data/polling_canonical_driver_offer_delivery.dart';
import '../../data/supabase_canonical_driver_port.dart';
import '../../domain/driver_flow_contract.dart';
import 'canonical_driver_presentation_controller.dart';
import 'controlled_driver_runtime.dart' show ControlledDriverRuntime;

final driverHeritageHomeEnabledProvider =
    Provider<bool>((ref) => EnvConfig.hasBackendConfig);

/// Deployment allowlist independent of the legacy acceptance and Cash gates.
final driverHomeBackendsProvider = Provider<DriverBackendRegistry>((ref) {
  const configuredEndpoint =
      String.fromEnvironment('RIDEX_DRIVER_HOME_APPROVED_ENDPOINT');
  final endpoint = configuredEndpoint.isNotEmpty
      ? configuredEndpoint
      : (EnvConfig.hasBackendConfig ? EnvConfig.supabaseUrl.trim() : '');
  if (endpoint.isNotEmpty) {
    try {
      final uri = Uri.parse(endpoint);
      if (uri.scheme.toLowerCase() == 'https' && uri.host.isNotEmpty) {
        return DriverBackendRegistry([
          DriverBackendIdentity(
            endpoint: uri,
            namespace: 'ridex-driver-home-v1',
          ),
        ]);
      }
    } on FormatException {
      // Invalid deployment configuration stays unavailable.
    } on ArgumentError {
      // Invalid deployment configuration stays unavailable.
    }
  }
  return DriverBackendRegistry(const []);
});

final driverHomePortFactoryProvider =
    Provider<DriverHomePort? Function()>((ref) {
  final session = ref.watch(sessionControllerProvider);
  if (!ControlledDriverRuntime.accepts(session)) return () => null;
  final backends = ref.watch(driverHomeBackendsProvider);
  final access = ref
      .watch(supabaseInitializationProvenanceProvider)
      .driverAccess(backends);
  final auth = ref.watch(authServiceProvider);
  return () {
    if (access == null || auth == null) return null;
    try {
      final port = SupabaseCanonicalDriverPort.create(
        access: access,
        auth: auth,
        offerJournal: DriverOfferCommandJournal(),
      );
      if (!port.currentOwner.isUsable ||
          port.currentOwner.driverId?.toLowerCase() !=
              session.user!.id.toLowerCase()) {
        unawaited(port.dispose());
        return null;
      }
      return port;
    } on StateError {
      return null;
    }
  };
});

final driverHomeRuntimeProvider = ChangeNotifierProvider.autoDispose
    .family<DriverHomeRuntime?, bool>((ref, foreground) {
  if (!foreground) return null;
  final session = ref.watch(sessionControllerProvider);
  if (!ControlledDriverRuntime.accepts(session)) return null;
  final port = ref.watch(driverHomePortFactoryProvider)();
  if (port == null) return null;
  return DriverHomeRuntime(port: port, session: session);
});

/// Owns the foreground read model. Offer ownership, command reconciliation and
/// assignment verification remain with the existing canonical controller.
final class DriverHomeRuntime extends ChangeNotifier {
  DriverHomeRuntime({required this.port, required SessionState session}) {
    _session = ValueNotifier(session);
    repository = CanonicalDriverRepository(port, offerCommandsEnabled: true);
    _delivery = PollingCanonicalDriverOfferDelivery(
      port: port,
      session: _session,
      authorityInvalidations: _retirement,
      enabled: true,
    );
    presentation = CanonicalDriverPresentationController(
      repository: repository,
      session: _session,
      authorityInvalidations: _retirement,
      delivery: _delivery,
      enabled: true,
      offerActionsEnabled: true,
    )..addListener(_presentationChanged);
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(refresh());
    });
    unawaited(refresh());
  }

  final DriverHomePort port;
  final _retirement = ValueNotifier(0);
  late final ValueNotifier<SessionState> _session;
  late final CanonicalDriverRepository repository;
  late final PollingCanonicalDriverOfferDelivery _delivery;
  late final CanonicalDriverPresentationController presentation;
  late final Timer _poll;
  CanonicalDriverResult? _availability;
  CanonicalDriverResult? _restoration;
  CanonicalDriverOffer? _detailsOffer;
  DriverOfferDetails? _details;
  bool _disposed = false;
  bool _refreshing = false;
  bool changing = false;
  bool updateUnconfirmed = false;
  bool detailsLoading = false;

  DriverFlowAvailability? get availability => _availability?.availability;
  CanonicalDriverTrip? get assignedTrip =>
      presentation.view.trip ?? _restoration?.trip;

  bool get loading => _availability == null;
  DriverOfferDetails? get details {
    final offer = presentation.view.offer;
    return offer != null &&
            _sameOffer(offer, _detailsOffer) &&
            DateTime.now().toUtc().isBefore(offer.expiresAt)
        ? _details
        : null;
  }

  Future<void> refresh() async {
    if (_disposed || _refreshing || changing) return;
    _refreshing = true;
    try {
      final result = await repository.observe();
      final restored =
          result.availability?.state == DriverAvailabilityState.onTrip
              ? await repository.restoreActiveTrip()
              : null;
      if (!_disposed && !changing) {
        _availability = result;
        _restoration = restored;
        notifyListeners();
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<bool> setOnline(bool online) async {
    final expected = availability;
    if (_disposed || changing || expected == null) return false;
    changing = true;
    updateUnconfirmed = false;
    notifyListeners();
    try {
      try {
        await port.setAvailability(expected, online).timeout(
              const Duration(seconds: 12),
            );
      } on Object {
        // A timeout may have committed. Reread authority, never replay.
      }
      if (_disposed) return false;
      _availability = await repository.observe();
      final desired = online
          ? DriverAvailabilityState.available
          : DriverAvailabilityState.offline;
      final confirmed = availability?.state == desired;
      updateUnconfirmed = !confirmed;
      return !_disposed && confirmed;
    } finally {
      changing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> decide(CanonicalOfferDecision decision) async {
    final displayed = presentation.view;
    if (_disposed ||
        !displayed.canDecide ||
        (decision == CanonicalOfferDecision.accept && details == null)) {
      return;
    }
    await presentation.decide(displayed, decision);
    await refresh();
  }

  void retryDetails() {
    if (_disposed || detailsLoading) return;
    _detailsOffer = null;
    _presentationChanged();
  }

  void _presentationChanged() {
    if (_disposed) return;
    final offer = presentation.view.offer;
    if (presentation.view.canDecide &&
        offer != null &&
        !_sameOffer(offer, _detailsOffer)) {
      _detailsOffer = offer;
      _details = null;
      detailsLoading = true;
      unawaited(_loadDetails(offer));
    }
    notifyListeners();
  }

  Future<void> _loadDetails(CanonicalDriverOffer offer) async {
    DriverOfferDetails? details;
    try {
      details = await port.readOfferDetails(offer).timeout(
            const Duration(seconds: 8),
          );
    } on Object {
      // The offer is still handled by its canonical owner; details can retry.
    }
    if (_disposed || !identical(offer, _detailsOffer)) return;
    _details = details;
    detailsLoading = false;
    notifyListeners();
  }

  bool _sameOffer(CanonicalDriverOffer offer, CanonicalDriverOffer? other) =>
      offer.id == other?.id && offer.version == other?.version;

  @override
  void dispose() {
    _disposed = true;
    _poll.cancel();
    unawaited(port.dispose());
    presentation.removeListener(_presentationChanged);
    _retirement.value++;
    presentation.dispose();
    _delivery.dispose();
    repository.dispose();
    _session.dispose();
    _retirement.dispose();
    super.dispose();
  }
}
