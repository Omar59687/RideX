import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/app/bootstrap.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_flow/presentation/providers/controlled_driver_runtime.dart';
import 'package:ridex/features/driver_flow/presentation/providers/driver_completion_interaction_provider.dart';
import 'package:ridex/features/driver_flow/presentation/providers/staging_driver_trip_runtime.dart';

/// Owner-reviewed build inputs, never route/JWT/user metadata. Configuring these
/// is an operator action AFTER approval; source contains no approved deployment.
Future<void> main() async {
  const approved = bool.fromEnvironment('RIDEX_APPROVED_NONPRODUCTION');
  const approval = String.fromEnvironment('RIDEX_ACCEPTANCE_APPROVAL_REF');
  const driver = String.fromEnvironment('RIDEX_ACCEPTANCE_DRIVER_ID');
  const vehicle = String.fromEnvironment('RIDEX_ACCEPTANCE_VEHICLE_ID');
  const endpoint = String.fromEnvironment('RIDEX_ACCEPTANCE_SUPABASE_URL');
  const commands = bool.fromEnvironment('RIDEX_APPROVED_OFFER_COMMANDS');
  const canonicalOptIn =
      bool.fromEnvironment('RIDEX_ENABLE_TEST_DRIVER_CANONICAL');
  const completionOptIn = bool.fromEnvironment('RIDEX_ENABLE_TEST_DRIVER_CASH');
  const completionApproved =
      bool.fromEnvironment('RIDEX_APPROVED_CASH_COMPLETION');
  final overrides = <Override>[];
  CanonicalDriverTestTarget? approvedTarget;
  if (!kReleaseMode &&
      approved &&
      approval.trim().isNotEmpty &&
      endpoint == EnvConfig.supabaseUrl &&
      endpoint.isNotEmpty) {
    final target = CanonicalDriverTestTarget(
      backend: DriverBackendIdentity(
          endpoint: Uri.parse(endpoint), namespace: 'cash-acceptance'),
      driverId: driver,
      vehicleId: vehicle,
    );
    approvedTarget = target;
    overrides
        .add(approvedCanonicalDriverTargetProvider.overrideWithValue(target));
    overrides.add(
        controlledDriverCommandsEnabledProvider.overrideWithValue(commands));
  }
  overrides.addAll(stagingCashCompletionOverrides(
    target: approvedTarget,
    debug: kDebugMode,
    requested: canonicalOptIn && completionOptIn,
    approved: completionApproved,
  ));
  await bootstrap(overrides: overrides);
}

/// This replaces the normal completion configuration for the acceptance
/// entrypoint only. The target has already passed the nonproduction approval
/// and app endpoint checks above. Completion requires its own approval.
@visibleForTesting
List<Override> stagingCashCompletionOverrides({
  required CanonicalDriverTestTarget? target,
  required bool debug,
  required bool requested,
  required bool approved,
}) {
  final stagingEndpoint = Uri.parse('https://jhomdckzclgsxzubwpfq.supabase.co');
  final allowedTarget = debug &&
          requested &&
          approved &&
          target?.backend.endpoint == stagingEndpoint
      ? target
      : null;
  return [
    stagingDriverTripTargetProvider.overrideWithValue(allowedTarget),
    driverCompletionInteractionGateProvider.overrideWith(
      (ref) => ref.watch(stagingDriverTripRuntimeProvider)?.completion,
    ),
    driverCashRuntimeEnabledProvider.overrideWith((ref) {
      if (allowedTarget == null) return false;
      final session = ref.watch(sessionControllerProvider);
      final driver = session.user;
      return session.status == SessionStatus.authenticated &&
          driver != null &&
          driver.id == allowedTarget.driverId &&
          driver.isDriverApproved &&
          !driver.isBlocked;
    }),
    approvedDriverCompletionBackendsProvider.overrideWith((ref) {
      if (allowedTarget == null ||
          !ref.watch(driverCashRuntimeEnabledProvider)) {
        return DriverBackendRegistry([]);
      }
      return DriverBackendRegistry([
        DriverBackendIdentity(
          endpoint: stagingEndpoint,
          namespace: 'ridex-p8-staging-jhomdckzclgsxzubwpfq-v1',
        ),
      ]);
    }),
  ];
}
