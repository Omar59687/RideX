import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/p9_engagement/fake_engagement_notification_repository.dart';

void main() {
  late FakeEngagementNotificationRepository repository;
  late EngagementNotificationController controller;

  setUp(() {
    repository = FakeEngagementNotificationRepository(
      seed: [
        EngagementNotification(
          id: 'rider-1',
          role: EngagementRole.rider,
          title: 'Driver assigned',
          body: 'Your driver is coming.',
          createdAt: DateTime.utc(2026, 12, 3, 10),
        ),
        EngagementNotification(
          id: 'rider-2',
          role: EngagementRole.rider,
          title: 'Trip completed',
          body: 'Your trip is complete.',
          createdAt: DateTime.utc(2026, 12, 3, 11),
        ),
        EngagementNotification(
          id: 'driver-1',
          role: EngagementRole.driver,
          title: 'New request',
          body: 'You have a new request.',
          createdAt: DateTime.utc(2026, 12, 3, 12),
        ),
      ],
    );

    controller = EngagementNotificationController(
      repository: repository,
      role: EngagementRole.rider,
    );
  });

  tearDown(() {
    controller.dispose();
  });

  test('Load retrieves only Rider notifications', () async {
    await controller.load();

    expect(controller.status, NotificationViewStatus.ready);
    expect(controller.notifications, hasLength(2));
    expect(controller.unreadCount, 2);
  });

  test('Mark read updates only one notification', () async {
    await controller.load();
    await controller.markRead('rider-1');

    expect(controller.unreadCount, 1);

    final notification = controller.notifications.firstWhere(
      (item) => item.id == 'rider-1',
    );

    expect(notification.isRead, isTrue);
  });

  test('Mark all read clears unread count', () async {
    await controller.load();
    await controller.markAllRead();

    expect(controller.unreadCount, 0);
    expect(
      controller.notifications.every((item) => item.isRead),
      isTrue,
    );
  });

  test('Session expiry clears visible notifications', () async {
    await controller.load();

    repository.nextFailure = EngagementFailure.sessionExpired;

    await controller.markRead('rider-1');

    expect(
      controller.status,
      NotificationViewStatus.sessionExpired,
    );
    expect(controller.notifications, isEmpty);
    expect(controller.unreadCount, 0);
  });

  test('Transient loading failure supports retry', () async {
    repository.nextFailure = EngagementFailure.unavailable;

    await controller.load();

    expect(controller.status, NotificationViewStatus.error);
    expect(controller.failure, EngagementFailure.unavailable);

    await controller.retry();

    expect(controller.status, NotificationViewStatus.ready);
    expect(controller.notifications, hasLength(2));
  });
}
