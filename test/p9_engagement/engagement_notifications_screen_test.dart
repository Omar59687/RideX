import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
import 'package:ridex/features/p9_engagement/fake_engagement_notification_repository.dart';

void main() {
  FakeEngagementNotificationRepository makeRepository() {
    return FakeEngagementNotificationRepository(
      seed: [
        EngagementNotification(
          id: 'rider-1',
          role: EngagementRole.rider,
          title: 'Driver assigned',
          body: 'Your driver is on the way.',
          createdAt: DateTime.utc(2026, 12, 3, 10),
        ),
        EngagementNotification(
          id: 'driver-1',
          role: EngagementRole.driver,
          title: 'New ride request',
          body: 'A rider requested a trip.',
          createdAt: DateTime.utc(2026, 12, 3, 11),
        ),
      ],
    );
  }

  Future<EngagementNotificationController> openScreen(
    WidgetTester tester, {
    required EngagementRole role,
    required FakeEngagementNotificationRepository repository,
  }) async {
    final controller = EngagementNotificationController(
      repository: repository,
      role: role,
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
    return controller;
  }

  testWidgets('Rider sees only Rider notifications', (tester) async {
    await openScreen(
      tester,
      role: EngagementRole.rider,
      repository: makeRepository(),
    );

    expect(find.text('Rider Notifications'), findsOneWidget);
    expect(find.text('Driver assigned'), findsOneWidget);
    expect(find.text('New ride request'), findsNothing);
    expect(find.text('Unread total unavailable'), findsOneWidget);
  });

  testWidgets('Driver sees only Driver notifications', (tester) async {
    await openScreen(
      tester,
      role: EngagementRole.driver,
      repository: makeRepository(),
    );

    expect(find.text('Driver Notifications'), findsOneWidget);
    expect(find.text('New ride request'), findsOneWidget);
    expect(find.text('Driver assigned'), findsNothing);
  });

  testWidgets('Opening details and closing marks item read', (tester) async {
    final controller = await openScreen(
      tester,
      role: EngagementRole.rider,
      repository: makeRepository(),
    );

    await tester.tap(
      find.byKey(const Key('p9-notification-rider-1')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('p9-notification-detail-rider-1')),
      findsOneWidget,
    );

    expect(find.text('Your driver is on the way.'), findsWidgets);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(controller.unreadCount, 0);
    expect(find.text('Unread total unavailable'), findsOneWidget);
  });

  testWidgets('Mark all read updates unread count', (tester) async {
    final controller = await openScreen(
      tester,
      role: EngagementRole.rider,
      repository: makeRepository(),
    );

    await tester.tap(find.byKey(const Key('p9-mark-all-read')));
    await tester.pumpAndSettle();

    expect(controller.unreadCount, 0);
    expect(find.text('Unread total unavailable'), findsOneWidget);
  });

  testWidgets('Empty repository shows empty state', (tester) async {
    await openScreen(
      tester,
      role: EngagementRole.rider,
      repository: FakeEngagementNotificationRepository(),
    );

    expect(
      find.byKey(const Key('p9-notifications-empty')),
      findsOneWidget,
    );
  });

  testWidgets('Loading error allows retry', (tester) async {
    final repository = makeRepository();
    repository.nextFailure = EngagementFailure.unavailable;

    final controller = await openScreen(
      tester,
      role: EngagementRole.rider,
      repository: repository,
    );

    expect(controller.status, NotificationViewStatus.error);
    expect(
      find.byKey(const Key('p9-notifications-retry')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('p9-notifications-retry')));
    await tester.pumpAndSettle();

    expect(controller.status, NotificationViewStatus.ready);
    expect(find.text('Driver assigned'), findsOneWidget);
  });

  testWidgets('Expired session hides notifications', (tester) async {
    final repository = makeRepository();
    repository.nextFailure = EngagementFailure.sessionExpired;

    await openScreen(
      tester,
      role: EngagementRole.rider,
      repository: repository,
    );

    expect(
      find.byKey(const Key('p9-session-expired')),
      findsOneWidget,
    );

    expect(find.text('Driver assigned'), findsNothing);
  });
}
