import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
import 'package:ridex/features/p9_engagement/fake_engagement_notification_repository.dart';

void main() {
  testWidgets(
    'Mark All Read works when unread notifications are on later pages',
    (tester) async {
      final repository = FakeEngagementNotificationRepository(
        seed: [
          for (var i = 1; i <= 15; i++)
            EngagementNotification(
              id: 'notification-$i',
              role: EngagementRole.rider,
              title: 'Notification $i',
              body: 'Message $i',
              createdAt: DateTime.utc(2026, 12, 3, 10, i),
              isRead: i >= 6,
            ),
        ],
      );

      final controller = EngagementNotificationController(
        repository: repository,
        role: EngagementRole.rider,
        totalUnreadCountLoader: (role) async {
          final all = await repository.listNotifications(role);
          return all.where((item) => !item.isRead).length;
        },
      );

      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: EngagementNotificationsScreen(
            controller: controller,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // First page has 10 read notifications.
      expect(controller.notifications, hasLength(10));
      expect(controller.unreadCount, 0);

      // Five unread notifications exist on the second page.
      expect(controller.totalUnreadCount, 5);
      expect(find.text('5 unread notifications'), findsOneWidget);

      // Mark All Read must remain enabled.
      final button = tester.widget<TextButton>(
        find.byKey(const Key('p9-mark-all-read')),
      );

      expect(button.onPressed, isNotNull);

      await tester.tap(
        find.byKey(const Key('p9-mark-all-read')),
      );

      await tester.pumpAndSettle();

      expect(controller.totalUnreadCount, 0);
      expect(find.text('0 unread notifications'), findsOneWidget);

      final all = await repository.listNotifications(
        EngagementRole.rider,
      );

      expect(all.every((item) => item.isRead), isTrue);
    },
  );
}
