import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/supabase_admin_trip_finance.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/services/supabase/supabase_initialization_provenance.dart';
import 'package:ridex/features/admin_trip_finance/admin_trip_finance_contract.dart';

final adminTripFinanceGatewayProvider =
    Provider.autoDispose<AdminTripFinanceGateway?>((ref) {
      final state = ref.watch(sessionControllerProvider);
      final client = ref.watch(supabaseClientProvider);
      final service = ref.watch(authServiceProvider);
      final provenance = ref.watch(supabaseInitializationProvenanceProvider);
      final snapshot = provenance.snapshot;
      final sdk = client?.auth.currentSession;
      if (state.status != SessionStatus.authenticated ||
          state.role != RideRole.admin ||
          state.user?.isBlocked != false ||
          client == null ||
          service == null ||
          sdk == null ||
          sdk.isExpired ||
          sdk.user.id != state.user?.id ||
          !service.driverLifecycle.isActive ||
          snapshot.state != SupabaseProvenanceState.trusted) {
        return null;
      }
      final epoch = service.driverLifecycle.epoch;
      var current = true;
      ref.onDispose(() => current = false);
      final subscription = service.authStateChanges().listen(
        (_) {
          if (current &&
              (!identical(client.auth.currentSession, sdk) ||
                  service.driverLifecycle.epoch != epoch)) {
            ref.invalidateSelf();
          }
        },
        onError: (Object _) {
          if (current) {
            ref.invalidateSelf();
          }
        },
      );
      ref.onDispose(subscription.cancel);
      return SupabaseAdminTripFinance(
        client,
        () =>
            current &&
            identical(ref.read(sessionControllerProvider), state) &&
            identical(ref.read(supabaseClientProvider), client) &&
            identical(client.auth.currentSession, sdk) &&
            !sdk.isExpired &&
            service.driverLifecycle.isActive &&
            service.driverLifecycle.epoch == epoch &&
            provenance.snapshot.state == SupabaseProvenanceState.trusted &&
            provenance.snapshot.endpoint == snapshot.endpoint,
      );
    });
