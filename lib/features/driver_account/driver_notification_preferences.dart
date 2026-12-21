import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';

String driverBadgePreferenceKey(String driverId) =>
    'driver.inbox_badge.v1.$driverId';

final driverInboxBadgePreferenceProvider =
    FutureProvider.autoDispose.family<bool, String>(
  (ref, id) async =>
      await ref
          .watch(appearancePreferencesProvider)
          .getBool(driverBadgePreferenceKey(id)) ??
      true,
);

final driverUnreadCountProvider = FutureProvider.autoDispose<int?>((ref) async {
  final session = ref.watch(sessionControllerProvider);
  final user = session.user;
  if (session.status != SessionStatus.authenticated ||
      user == null ||
      !user.isDriverApproved ||
      user.isBlocked) {
    return null;
  }
  final repository = ref.watch(p9EngagementNotificationRepositoryProvider);
  if (repository == null) return null;
  var alive = true;
  ref.onDispose(() => alive = false);
  final preference =
      await ref.watch(driverInboxBadgePreferenceProvider(user.id).future);
  if (!alive || !preference) return null;
  return repository.totalUnreadCount(EngagementRole.driver);
});

class DriverInboxIcon extends ConsumerWidget {
  const DriverInboxIcon({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(driverUnreadCountProvider);
    final icon = Icon(Icons.notifications_none, color: color);
    final value = unread.isLoading ? null : unread.valueOrNull;
    return value != null && value > 0 ? Badge(child: icon) : icon;
  }
}
