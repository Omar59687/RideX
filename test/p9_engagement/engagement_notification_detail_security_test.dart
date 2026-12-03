import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
import 'package:ridex/features/p9_engagement/fake_engagement_notification_repository.dart';

class DetailFailureRepository implements EngagementNotificationRepository {
  DetailFailureRepository(this.failure)
      : delegate = FakeEngagementNotificationRepository(
          seed: [
            EngagementNotification(
              id: 'rider-1',
              role: EngagementRole.rider,
              title: 'Private trip update',
              body: 'Sensitive trip details',
              createdAt: DateTime.utc(2026, 12, 3),
            ),
          ],
        );

  final EngagementFailure failure;
  final FakeEngagementNotificationRepository delegate;

  @override
  Future<List<EngagementNotification>> listNotifications(
    EngagementRole role,
  ) =>
      delegate.listNotifications(role);

  @override
  Future<EngagementNotification> getNotification(
    EngagementRole role,
    String id,
  ) async {
    throw EngagementException(failure);
  }

  @override
  Future<void> markRead(EngagementRole role, String id) =>
      delegate.markRead(role, id);

  @override
  Future<void> markAllRead(EngagementRole role) => delegate.markAllRead(role);
}

void main() {
  Future<EngagementNotificationController> openScreen(
    WidgetTester tester,
    EngagementFailure failure,
  ) async {
    final controller = EngagementNotificationController(
      repository: DetailFailureRepository(failure),
      role: EngagementRole.rider,
    );

    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: EngagementNotificationsScreen(controller: controller),
      ),
    );

    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('Expired session blocks notification detail', (tester) async {
    final controller = await openScreen(
      tester,
      EngagementFailure.sessionExpired,
    );

    await tester.tap(
      find.byKey(const Key('p9-notification-rider-1')),
    );
    await tester.pumpAndSettle();

    expect(controller.status, NotificationViewStatus.sessionExpired);
    expect(find.byKey(const Key('p9-session-expired')), findsOneWidget);
    expect(
      find.byKey(const Key('p9-notification-detail-rider-1')),
      findsNothing,
    );
    expect(find.text('Sensitive trip details'), findsNothing);
  });

  testWidgets('Unauthorized detail access clears private list', (tester) async {
    final controller = await openScreen(
      tester,
      EngagementFailure.unauthorized,
    );

    await tester.tap(
      find.byKey(const Key('p9-notification-rider-1')),
    );
    await tester.pumpAndSettle();

    expect(controller.status, NotificationViewStatus.sessionExpired);
    expect(controller.notifications, isEmpty);
    expect(find.text('Private trip update'), findsNothing);
    expect(
      find.byKey(const Key('p9-notification-detail-rider-1')),
      findsNothing,
    );
  });

  testWidgets('Detail lookup failure shows error without opening dialog',
      (tester) async {
    final controller = await openScreen(
      tester,
      EngagementFailure.unavailable,
    );

    await tester.tap(
      find.byKey(const Key('p9-notification-rider-1')),
    );
    await tester.pump();

    expect(controller.status, NotificationViewStatus.ready);
    expect(
      find.byKey(const Key('p9-notification-detail-rider-1')),
      findsNothing,
    );
    expect(
      find.text('Unable to open notification details.'),
      findsOneWidget,
    );
  });
}
