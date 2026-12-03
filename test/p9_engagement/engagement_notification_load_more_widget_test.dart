import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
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
            body: 'Message $i',
            createdAt: DateTime.utc(2026, 12, 3, 10, i),
          ),
      ],
    );

    controller = EngagementNotificationController(
      repository: repository,
      role: EngagementRole.rider,
    );
  });

  tearDown(() => controller.dispose());

  Future<void> openScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EngagementNotificationsScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Load More appends the next page', (tester) async {
    await openScreen(tester);

    expect(controller.notifications, hasLength(10));
    expect(find.byKey(const Key('p9-load-more-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('p9-load-more-button')));
    await tester.pumpAndSettle();

    expect(controller.notifications, hasLength(20));
    expect(controller.hasMore, isTrue);
  });

  testWidgets('Load More failure displays retry and recovers', (tester) async {
    await openScreen(tester);

    repository.nextFailure = EngagementFailure.unavailable;

    await tester.tap(find.byKey(const Key('p9-load-more-button')));
    await tester.pumpAndSettle();

    expect(controller.notifications, hasLength(10));
    expect(find.byKey(const Key('p9-load-more-error')), findsOneWidget);
    expect(find.text('Retry loading more'), findsOneWidget);

    await tester.tap(find.byKey(const Key('p9-load-more-button')));
    await tester.pumpAndSettle();

    expect(controller.notifications, hasLength(20));
    expect(find.byKey(const Key('p9-load-more-error')), findsNothing);
  });

  testWidgets('Load More disappears after the last page', (tester) async {
    await openScreen(tester);

    await tester.tap(find.byKey(const Key('p9-load-more-button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('p9-load-more-button')));
    await tester.pumpAndSettle();

    expect(controller.notifications, hasLength(25));
    expect(controller.hasMore, isFalse);
    expect(find.byKey(const Key('p9-load-more-button')), findsNothing);
  });
}
