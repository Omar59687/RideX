/// Stable cursor for notifications ordered by (created_at DESC, id DESC).
final class NotificationCursor {
  const NotificationCursor({required this.createdAt, required this.id});

  final DateTime createdAt;
  final String id;
}

final class BackendNotification {
  const BackendNotification({
    required this.id,
    required this.typeCode,
    required this.title,
    required this.body,
    required this.safePayload,
    required this.createdAt,
    required this.readAt,
    required this.expiresAt,
  });

  final String id;
  final String typeCode;
  final String title;
  final String body;
  final Map<String, dynamic> safePayload;
  final DateTime createdAt;
  final DateTime? readAt;
  final DateTime? expiresAt;

  bool get isRead => readAt != null;
}

final class NotificationPage {
  NotificationPage(
      {required List<BackendNotification> items, required this.limit})
      : items = List.unmodifiable(items);

  final List<BackendNotification> items;
  final int limit;

  /// A full page may have a successor; requesting it can return an empty page.
  NotificationCursor? get nextCursor =>
      items.length == limit && items.isNotEmpty
          ? NotificationCursor(
              createdAt: items.last.createdAt,
              id: items.last.id,
            )
          : null;
}

enum NotificationFailure { expired, unauthorized, unavailable }

final class NotificationAdapterException implements Exception {
  const NotificationAdapterException(this.failure);

  final NotificationFailure failure;
}

/// Operations implemented by the concrete Yousuf adapter. Sanad can adapt
/// these results into his feature-local repository without changing its UI.
abstract interface class NotificationRepository {
  Future<NotificationPage> listNotifications(
    String userId, {
    int limit = 20,
    NotificationCursor? cursor,
  });

  Future<BackendNotification> getNotification(String userId, String id);
  Future<int> unreadCount(String userId);
  Future<BackendNotification> markRead(String userId, String id);
  Future<int> markAllRead(String userId);
}
