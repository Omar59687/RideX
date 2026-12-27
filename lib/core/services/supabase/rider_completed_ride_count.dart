import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';

final riderCompletedRideCountProvider =
    FutureProvider.autoDispose<int?>((ref) async {
  final rider = ref
      .watch(sessionControllerProvider.select((session) => session.user?.id));
  final client = ref.watch(supabaseClientProvider);
  if (rider == null || client == null || client.auth.currentUser?.id != rider) {
    return null;
  }
  final result = await client.rpc('rider_completed_ride_count');
  if (client.auth.currentUser?.id != rider) return null;
  if (result is! int || result < 0) {
    throw const FormatException('Invalid completed-ride count');
  }
  return result;
});
