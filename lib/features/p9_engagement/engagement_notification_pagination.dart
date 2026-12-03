import 'engagement_notification_contract.dart';

class EngagementNotificationPage {
  const EngagementNotificationPage({
    required this.items,
    required this.nextCursor,
  });

  final List<EngagementNotification> items;
  final String? nextCursor;

  bool get hasMore => nextCursor != null;
}

abstract interface class PagedEngagementNotificationRepository
    implements EngagementNotificationRepository {
  Future<EngagementNotificationPage> listPage({
    required EngagementRole role,
    String? cursor,
    int pageSize = 10,
  });
}
