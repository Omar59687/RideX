import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/driver_application/data/become_driver_repository.dart';

final becomeDriverRepositoryProvider = Provider<BecomeDriverRepository?>((ref) {
  final session = ref.watch(sessionControllerProvider);
  final client = ref.watch(supabaseClientProvider);
  if (session.status != SessionStatus.authenticated ||
      session.role != RideRole.rider ||
      session.user?.isBlocked != false ||
      client == null) {
    return null;
  }
  return SupabaseBecomeDriverRepository(client);
});
