import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
import 'package:ridex/features/p9_engagement/fake_engagement_notification_repository.dart';

void main() {
  late FakeEngagementNotificationRepository repository;
  late EngagementNotificationController controller;
  late int countCalls;

  setUp(() {
    repository = FakeEngagementNotificationRepository(
      seed: [
        for (var i = 1; i <= 25; i++)
          EngagementNotification(
            id: 'notification-$i',
            role: EngagementRole.rider,
            title: 'Notification $i',
            body: 'Test message $i',
            createdAt: DateTime.utc(2026, 12, 3, 10, i),
          ),
      ],
    );

    countCalls = 0;

    controller = EngagementNotificationController(
      repository: repository,
      role: EngagementRole.rider,
      totalUnreadCountLoader: (role) async {
        countCalls++;
        final all = await repository.listNotifications(role);
        return all.where((notification) => !notification.isRead).length;
      },
    );
  });

  tearDown(() => controller.dispose());

  test('Exact total includes unloaded pages', () async {
    await controller.load();

    expect(controller.notifications, hasLength(10));
    expect(controller.unreadCount, 10);
    expect(controller.totalUnreadCount, 25);
    expect(controller.hasExactUnreadCount, isTrue);
    expect(countCalls, 1);
  });

  test('Mark Read refreshes exact total', () async {
    await controller.load();

    await controller.markRead('notification-25');

    expect(controller.unreadCount, 9);
    expect(controller.totalUnreadCount, 24);
    expect(countCalls, 2);
  });

  test('Mark All Read refreshes exact total', () async {
    await controller.load();

    await controller.markAllRead();

    expect(controller.totalUnreadCount, 0);
    expect(controller.unreadCount, 0);
    expect(countCalls, 2);
  });

  test('Load More does not falsely change exact total', () async {
    await controller.load();
    await controller.loadMore();

    expect(controller.notifications, hasLength(20));
    expect(controller.unreadCount, 20);
    expect(controller.totalUnreadCount, 25);
  });

  testWidgets('UI displays exact total instead of loaded count',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EngagementNotificationsScreen(
          controller: controller,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(controller.notifications, hasLength(10));

    expect(
      find.text('25 unread notifications'),
      findsOneWidget,
    );

    expect(
      find.text('10 unread notifications'),
      findsNothing,
    );
  });
}
