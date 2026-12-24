import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/driver_cash_completion_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_repository.dart';
import 'package:ridex/features/driver_flow/data/polling_canonical_driver_offer_delivery.dart';
import 'package:ridex/features/driver_flow/data/supabase_canonical_driver_port.dart';
import 'package:ridex/features/driver_flow/domain/driver_restoration_hints.dart';
import 'canonical_driver_presentation_controller.dart';

/// Authenticated, session-scoped production C04 owner. Backend provenance,
/// profile approval, availability and Trip ownership are rechecked by the
/// existing canonical repository. This owner is read-only and never enables
/// offer actions; the Cash journal is reconciled by the separate read-only
/// recovery provider.
final driverActiveTripRestorationProvider =
    ChangeNotifierProvider.autoDispose<CanonicalDriverPresentationController?>(
        (ref) {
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

  final SupabaseCanonicalDriverPort port;
  try {
    port = SupabaseCanonicalDriverPort.create(access: access, auth: auth);
  } on Object {
    return null;
  }
  if (!port.currentOwner.isUsable ||
      port.currentOwner.driverId?.toLowerCase() != user.id.toLowerCase()) {
    unawaited(port.dispose());
    return null;
  }
  final repository = CanonicalDriverRepository(port);
  final sessionOwner = ValueNotifier(session);
  final authorityRevision = ValueNotifier(0);
  final delivery = PollingCanonicalDriverOfferDelivery(
    port: port,
    session: sessionOwner,
    authorityInvalidations: authorityRevision,
    enabled: true,
  );
  final recovery = ref.watch(driverCashReadRecoveryProvider);
  final hints =
      recovery == null ? null : DriverCompletionRestorationHints(recovery);
  final controller = CanonicalDriverPresentationController(
    repository: repository,
    session: sessionOwner,
    authorityInvalidations: authorityRevision,
    delivery: delivery,
    enabled: true,
    offerActionsEnabled: false,
    restorationEnabled: true,
    recoveryHints: hints,
    retireCompletion: (_) => recovery?.observeAuthority(),
  );
  ref.listen(sessionControllerProvider, (_, next) {
    sessionOwner.value = next;
    authorityRevision.value++;
  });
  ref.onDispose(() {
    controller.dispose();
    hints?.dispose();
    sessionOwner.dispose();
    authorityRevision.dispose();
    unawaited(port.dispose());
  });
  return controller;
});
