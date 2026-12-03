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
        for (var i = 1; i <= 25; i++)
          EngagementNotification(
            id: 'rider-$i',
            role: EngagementRole.rider,
            title: 'Notification $i',
            body: 'Test message $i',
            createdAt: DateTime.utc(2026, 12, 3, 10, i),
          ),
        EngagementNotification(
          id: 'driver-1',
          role: EngagementRole.driver,
          title: 'Driver only',
          body: 'Private driver notification',
          createdAt: DateTime.utc(2026, 12, 3, 12),
        ),
      ],
    );

    controller = EngagementNotificationController(
      repository: repository,
      role: EngagementRole.rider,
    );
  });

  tearDown(() => controller.dispose());

  test('Initial load returns first 10 notifications', () async {
    await controller.load();

    expect(controller.status, NotificationViewStatus.ready);
    expect(controller.notifications, hasLength(10));
    expect(controller.hasMore, isTrue);
    expect(controller.nextCursor, '10');
  });

  test('Load More appends pages without duplicates', () async {
    await controller.load();
    await controller.loadMore();

    expect(controller.notifications, hasLength(20));
    expect(controller.nextCursor, '20');

    await controller.loadMore();

    expect(controller.notifications, hasLength(25));
    expect(controller.hasMore, isFalse);

    final ids = controller.notifications.map((item) => item.id).toSet();
    expect(ids, hasLength(25));
    expect(ids.every((id) => id.startsWith('rider-')), isTrue);
  });

  test('Load More failure preserves loaded notifications', () async {
    await controller.load();

    repository.nextFailure = EngagementFailure.unavailable;
    await controller.loadMore();

    expect(controller.status, NotificationViewStatus.ready);
    expect(controller.notifications, hasLength(10));
    expect(controller.loadMoreFailed, isTrue);
    expect(controller.hasMore, isTrue);

    await controller.loadMore();

    expect(controller.loadMoreFailed, isFalse);
    expect(controller.notifications, hasLength(20));
  });

  test('Session expiry during Load More hides private data', () async {
    await controller.load();

    repository.nextFailure = EngagementFailure.sessionExpired;
    await controller.loadMore();

    expect(
      controller.status,
      NotificationViewStatus.sessionExpired,
    );
    expect(controller.notifications, isEmpty);
    expect(controller.hasMore, isFalse);
  });
}
