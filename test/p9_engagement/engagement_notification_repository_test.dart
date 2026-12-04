import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/fake_engagement_notification_repository.dart';

void main() {
  late FakeEngagementNotificationRepository repository;

  setUp(() {
    repository = FakeEngagementNotificationRepository(
      seed: [
        EngagementNotification(
          id: 'rider-1',
          role: EngagementRole.rider,
          title: 'Driver assigned',
          body: 'Your driver is on the way.',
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
          title: 'New ride request',
          body: 'A new request is available.',
          createdAt: DateTime.utc(2026, 12, 3, 12),
        ),
      ],
    );
  });

  test('Rider receives only Rider notifications', () async {
    final result = await repository.listNotifications(EngagementRole.rider);

    expect(result, hasLength(2));
    expect(result.every((item) => item.role == EngagementRole.rider), isTrue);
  });

  test('Driver receives only Driver notifications', () async {
    final result = await repository.listNotifications(EngagementRole.driver);

    expect(result, hasLength(1));
    expect(result.first.id, 'driver-1');
  });

  test('Notifications are sorted newest first', () async {
    final result = await repository.listNotifications(EngagementRole.rider);

    expect(result.first.id, 'rider-2');
    expect(result.last.id, 'rider-1');
  });

  test('Get notification returns exact authorized item', () async {
    final result = await repository.getNotification(
      EngagementRole.rider,
      'rider-1',
    );

    expect(result.title, 'Driver assigned');
  });

  test('Rider cannot read Driver notification', () async {
    await expectLater(
      repository.getNotification(EngagementRole.rider, 'driver-1'),
      throwsA(
        isA<EngagementException>().having(
          (error) => error.failure,
          'failure',
          EngagementFailure.notFound,
        ),
      ),
    );
  });

  test('Mark read updates only the requested notification', () async {
    await repository.markRead(EngagementRole.rider, 'rider-1');

    final result = await repository.listNotifications(EngagementRole.rider);

    expect(result.firstWhere((item) => item.id == 'rider-1').isRead, isTrue);
    expect(result.firstWhere((item) => item.id == 'rider-2').isRead, isFalse);
  });

  test('Mark all read affects only the selected role', () async {
    await repository.markAllRead(EngagementRole.rider);

    final rider = await repository.listNotifications(EngagementRole.rider);
    final driver = await repository.listNotifications(EngagementRole.driver);

    expect(rider.every((item) => item.isRead), isTrue);
    expect(driver.first.isRead, isFalse);
  });

  test('Session expiry returns explicit failure', () async {
    repository.nextFailure = EngagementFailure.sessionExpired;

    await expectLater(
      repository.listNotifications(EngagementRole.rider),
      throwsA(
        isA<EngagementException>().having(
          (error) => error.failure,
          'failure',
          EngagementFailure.sessionExpired,
        ),
      ),
    );
  });

  test('Transient failure can be retried', () async {
    repository.nextFailure = EngagementFailure.unavailable;

    await expectLater(
      repository.listNotifications(EngagementRole.rider),
      throwsA(isA<EngagementException>()),
    );

    final result = await repository.listNotifications(EngagementRole.rider);

    expect(result, hasLength(2));
  });

  test('Empty repository returns an empty list', () async {
    final empty = FakeEngagementNotificationRepository();

    final result = await empty.listNotifications(EngagementRole.rider);

    expect(result, isEmpty);
  });
}
