import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/supabase_driver_completion_source.dart';
import 'package:ridex/core/repositories/supabase_driver_cash_completion_composition.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/services/trips/application_completion_store.dart';
import 'package:ridex/core/services/trips/driver_completion_command_store.dart';
import 'package:ridex/core/services/trips/driver_completion_staging_gateway.dart';
import 'package:ridex/features/trips/application/driver_cash_completion_controller.dart';
import 'package:ridex/features/trips/application/driver_completion_coordinator.dart';
import 'package:ridex/features/trips/application/driver_cash_recovery_controller.dart';

/// Owner-approved graduation-project test backend identity.
/// The journal namespace is stable and unique to this Supabase deployment.
/// Financial completion remains disabled by default until separate hosted
/// fixture/operation authorization and canonical Driver UI acceptance.
/// Financial completion is enabled automatically when backend configuration
/// is present, and can be overridden explicitly via
/// `--dart-define=RIDEX_ENABLE_TEST_DRIVER_CASH=true|false`.
const bool _enableTestDriverCash =
    bool.hasEnvironment('RIDEX_ENABLE_TEST_DRIVER_CASH')
        ? bool.fromEnvironment('RIDEX_ENABLE_TEST_DRIVER_CASH')
        : EnvConfig.supabaseUrl != '' && EnvConfig.supabasePublishableKey != '';

/// Shared gate for the canonical Cash completion route and backend allowlist.
final driverCashRuntimeEnabledProvider =
    Provider<bool>((ref) => _enableTestDriverCash);

final approvedDriverCompletionBackendsProvider =
    Provider<DriverBackendRegistry>((ref) {
  if (!ref.watch(driverCashRuntimeEnabledProvider)) {
    return DriverBackendRegistry(const []);
  }
  final graduationEndpoint =
      Uri.parse('https://ykasivejjchupswqyxpm.supabase.co');
  final approved = <DriverBackendIdentity>[
    DriverBackendIdentity(
      endpoint: graduationEndpoint,
      namespace: 'ridex-grad-ykasivejjchupswqyxpm-v1',
    ),
  ];
  if (EnvConfig.hasBackendConfig) {
    try {
      final configured = Uri.parse(EnvConfig.supabaseUrl.trim());
      if (configured.scheme.toLowerCase() == 'https' &&
          configured.host.isNotEmpty &&
          configured != graduationEndpoint) {
        final slug = configured.host
            .split('.')
            .first
            .replaceAll(RegExp(r'[^A-Za-z0-9._:-]'), '');
        if (slug.isNotEmpty) {
          approved.add(
            DriverBackendIdentity(
              endpoint: configured,
              namespace: 'ridex-driver-cash-$slug-v1',
            ),
          );
        }
      }
    } on FormatException {
      // Invalid deployment configuration stays unavailable.
    } on ArgumentError {
      // Invalid deployment configuration stays unavailable.
    }
  }
  return DriverBackendRegistry(approved);
});

/// Read-only recovery allowlist derived dynamically from deployment
/// configuration (`EnvConfig.supabaseUrl`). Stays fail-closed when backend
/// configuration is absent or invalid. No mutation coordinator is composed from
/// this registry.
final driverRestorationBackendsProvider =
    Provider<DriverBackendRegistry>((ref) {
  if (!EnvConfig.hasBackendConfig) {
    return DriverBackendRegistry(const []);
  }
  try {
    final configured = Uri.parse(EnvConfig.supabaseUrl.trim());
    if (configured.scheme.toLowerCase() == 'https' &&
        configured.host.isNotEmpty) {
      final slug = configured.host
          .split('.')
          .first
          .replaceAll(RegExp(r'[^A-Za-z0-9._:-]'), '');
      if (slug.isNotEmpty) {
        return DriverBackendRegistry([
          DriverBackendIdentity(
            endpoint: configured,
            namespace: 'ridex-driver-cash-$slug-v1',
          ),
        ]);
      }
    }
  } on FormatException {
    // Invalid deployment configuration stays unavailable.
  } on ArgumentError {
    // Invalid deployment configuration stays unavailable.
  }
  return DriverBackendRegistry(const []);
});

/// Native app support directory; errors are handled by the staging gateway.
final driverCompletionStoreFactoryProvider =
    Provider<Future<DriverCompletionCommandStore> Function()>(
        (ref) => openApplicationCompletionStore);

/// Canonical Cash journal reconciliation for startup/resume. It is read-only:
/// no completion coordinator, RPC dispatcher or receipt fabrication is exposed.
final driverCashReadRecoveryProvider =
    ChangeNotifierProvider.autoDispose<DriverCashRecoveryController?>((ref) {
  final session = ref.watch(sessionControllerProvider);
  final user = session.user;
  if (session.status != SessionStatus.authenticated ||
      session.role != RideRole.driver ||
      user == null ||
      user.isBlocked ||
      user.driverApprovalStatus != DriverApprovalStatus.approved) {
    return null;
  }
  final access = ref
      .watch(supabaseInitializationProvenanceProvider)
      .driverAccess(ref.watch(driverRestorationBackendsProvider));
  final auth = ref.watch(authServiceProvider);
  if (access == null ||
      auth == null ||
      access.client?.auth.currentUser?.id != user.id) {
    return null;
  }
  final authority = auth.driverBinding(access);
  if (!authority.currentOwner.isUsable ||
      authority.currentOwner.driverId?.toLowerCase() != user.id.toLowerCase()) {
    unawaited(authority.dispose());
    return null;
  }
  final source = SupabaseDriverCompletionSource(
    access: access,
    authority: authority,
  );
  final repository = SupabaseDriverCashCompletionComposition(
    access: access,
    authority: authority,
  );
  final recovery = DriverCashRecoveryController(
    source: source,
    authority: authority,
    repository: repository,
    openJournal: ref.watch(driverCompletionStoreFactoryProvider),
  );
  final authSubscription = auth.authStateChanges().listen((_) {
    recovery.observeAuthority();
  }, onError: (Object _) => recovery.observeAuthority());
  ref.onDispose(() {
    recovery.dispose();
    source.dispose();
    unawaited(authSubscription.cancel());
    unawaited(authority.dispose());
  });
  return recovery;
});

/// Session-scoped owner for the canonical Driver screen. Never consumed by the
/// existing MockTrip screen. Each mounted owner is permanently one-attempt;
/// journal create-or-load also prevents dispatch across separate instances.
final driverCashCompletionProvider =
    ChangeNotifierProvider.autoDispose<DriverCashCompletionController?>((ref) {
  final session = ref.watch(sessionControllerProvider);
  final user = session.user;
  if (session.status != SessionStatus.authenticated ||
      session.role != RideRole.driver ||
      user == null ||
      user.isBlocked ||
      user.driverApprovalStatus != DriverApprovalStatus.approved) {
    return null;
  }
  final access = ref
      .watch(supabaseInitializationProvenanceProvider)
      .driverAccess(ref.watch(approvedDriverCompletionBackendsProvider));
  if (access == null) return null;
  final auth = ref.watch(authServiceProvider);
  if (auth == null || access.client?.auth.currentUser?.id != user.id) {
    return null;
  }
  final binding = auth.driverBinding(access);
  final owner = binding.currentOwner;
  if (!owner.isUsable) {
    binding.dispose();
    return null;
  }
  final source =
      SupabaseDriverCompletionSource(access: access, authority: binding);
  final repository = SupabaseDriverCashCompletionComposition(
      access: access, authority: binding);
  final openStore = ref.watch(driverCompletionStoreFactoryProvider);
  final coordinator = DriverCompletionCoordinator(
    canonicalSource: source,
    stagingGateway: JournalDriverCompletionStagingGateway(
        backendNamespace: access.backend.namespace,
        driverId: owner.driverId!,
        openStore: openStore),
    repository: repository,
    sessionReader: source.readSession,
  );
  final recovery = DriverCashRecoveryController(
    source: source,
    authority: binding,
    repository: repository,
    openJournal: openStore,
  );
  final controller = DriverCashCompletionController(
    coordinator: coordinator,
    recovery: recovery,
    prepareContext: () async => await source.load() != null,
    isCurrent: () => source.isCurrent,
    failureState: () => switch (source.lastFailure) {
      DriverCashContextFailure.unavailable =>
        DriverCashCompletionState.networkFailure,
      DriverCashContextFailure.changed => DriverCashCompletionState.unresolved,
      _ => DriverCashCompletionState.authorizationLost,
    },
    release: () {
      source.dispose();
      binding.dispose();
    },
  );
  final subscription = auth.authStateChanges().listen(
      (_) => controller.observeAuthority(),
      onError: (Object _) => controller.observeAuthority());
  ref.onDispose(subscription.cancel);
  return controller;
});
