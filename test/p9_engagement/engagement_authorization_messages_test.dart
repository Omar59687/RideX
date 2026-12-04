import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
import 'package:ridex/features/p9_engagement/fake_engagement_notification_repository.dart';

void main() {
  Future<void> openWithFailure(
    WidgetTester tester,
    EngagementFailure failure,
  ) async {
    final repository = FakeEngagementNotificationRepository()
      ..nextFailure = failure;

    final controller = EngagementNotificationController(
      repository: repository,
      role: EngagementRole.rider,
    );

    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: EngagementNotificationsScreen(controller: controller),
      ),
    );

    await tester.pumpAndSettle();
  }

  testWidgets('Unauthorized shows Access Denied', (tester) async {
    await openWithFailure(
      tester,
      EngagementFailure.unauthorized,
    );

    expect(
      find.byKey(const Key('p9-notifications-unauthorized')),
      findsOneWidget,
    );

    expect(
      find.byKey(const Key('p9-session-expired')),
      findsNothing,
    );
  });

  testWidgets('Expired session shows separate message', (tester) async {
    await openWithFailure(
      tester,
      EngagementFailure.sessionExpired,
    );

    expect(
      find.byKey(const Key('p9-session-expired')),
      findsOneWidget,
    );

    expect(
      find.byKey(const Key('p9-notifications-unauthorized')),
      findsNothing,
    );
  });
}
