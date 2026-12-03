import 'engagement_notification_contract.dart';
import 'engagement_notification_pagination.dart';

class FakeEngagementNotificationRepository
    implements PagedEngagementNotificationRepository {
  FakeEngagementNotificationRepository({
    List<EngagementNotification>? seed,
  }) : _notifications = [...?seed];

  final List<EngagementNotification> _notifications;

  EngagementFailure? nextFailure;

  void _checkFailure() {
    final failure = nextFailure;
    nextFailure = null;

    if (failure != null) {
      throw EngagementException(failure);
    }
  }

  List<EngagementNotification> _forRole(EngagementRole role) {
    final result = _notifications
        .where((notification) => notification.role == role)
        .toList();

    result.sort((a, b) {
      final byDate = b.createdAt.compareTo(a.createdAt);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

    return result;
  }

  @override
  Future<List<EngagementNotification>> listNotifications(
    EngagementRole role,
  ) async {
    _checkFailure();
    return List.unmodifiable(_forRole(role));
  }

  @override
  Future<EngagementNotificationPage> listPage({
    required EngagementRole role,
    String? cursor,
    int pageSize = 10,
  }) async {
    _checkFailure();

    if (pageSize < 1 || pageSize > 50) {
      throw const EngagementException(
        EngagementFailure.unavailable,
      );
    }

    final offset = cursor == null ? 0 : int.tryParse(cursor);

    if (offset == null ||
        offset < 0 ||
        (cursor != null && offset.toString() != cursor)) {
      throw const EngagementException(
        EngagementFailure.unavailable,
      );
    }

    final all = _forRole(role);

    if (offset > all.length) {
      throw const EngagementException(
        EngagementFailure.unavailable,
      );
    }

    final end = offset + pageSize > all.length ? all.length : offset + pageSize;

    final items = List<EngagementNotification>.unmodifiable(
      all.sublist(offset, end),
    );

    return EngagementNotificationPage(
      items: items,
      nextCursor: end < all.length ? '$end' : null,
    );
  }

  @override
  Future<EngagementNotification> getNotification(
    EngagementRole role,
    String id,
  ) async {
    _checkFailure();

    for (final notification in _notifications) {
      if (notification.role == role && notification.id == id) {
        return notification;
      }
    }

    throw const EngagementException(
      EngagementFailure.notFound,
    );
  }

  @override
  Future<void> markRead(
    EngagementRole role,
    String id,
  ) async {
    _checkFailure();

    final index = _notifications.indexWhere(
      (notification) => notification.role == role && notification.id == id,
    );

    if (index == -1) {
      throw const EngagementException(
        EngagementFailure.notFound,
      );
    }

    _notifications[index] = _notifications[index].copyWith(isRead: true);
  }

  @override
  Future<void> markAllRead(
    EngagementRole role,
  ) async {
    _checkFailure();

    for (var i = 0; i < _notifications.length; i++) {
      if (_notifications[i].role == role) {
        _notifications[i] = _notifications[i].copyWith(isRead: true);
      }
    }
  }
}
