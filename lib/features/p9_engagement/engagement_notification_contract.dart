enum EngagementRole { rider, driver }

class EngagementNotification {
  const EngagementNotification({
    required this.id,
    required this.role,
    required this.title,
    required this.body,
    required this.createdAt,
    this.isRead = false,
  });

  final String id;
  final EngagementRole role;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool isRead;

  EngagementNotification copyWith({bool? isRead}) {
    return EngagementNotification(
      id: id,
      role: role,
      title: title,
      body: body,
      createdAt: createdAt,
      isRead: isRead ?? this.isRead,
    );
  }
}

enum EngagementFailure { unauthorized, sessionExpired, unavailable, notFound }

class EngagementException implements Exception {
  const EngagementException(this.failure);

  final EngagementFailure failure;
}

abstract interface class EngagementNotificationRepository {
  Future<List<EngagementNotification>> listNotifications(EngagementRole role);

  Future<EngagementNotification> getNotification(
    EngagementRole role,
    String id,
  );

  Future<void> markRead(EngagementRole role, String id);

  Future<void> markAllRead(EngagementRole role);
}
