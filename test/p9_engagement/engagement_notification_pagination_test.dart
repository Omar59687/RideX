import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/fake_engagement_notification_repository.dart';

void main() {
  late FakeEngagementNotificationRepository repository;

  setUp(() {
    repository = FakeEngagementNotificationRepository(
      seed: [
        for (var i = 1; i <= 12; i++)
          EngagementNotification(
            id: 'rider-$i',
            role: EngagementRole.rider,
            title: 'Rider notification $i',
            body: 'Test notification',
            createdAt: DateTime.utc(2026, 12, 3, 10, i),
          ),
        EngagementNotification(
          id: 'driver-1',
          role: EngagementRole.driver,
          title: 'Driver notification',
          body: 'Driver only',
          createdAt: DateTime.utc(2026, 12, 3, 12),
        ),
      ],
    );
  });

  test('First page returns requested size and next cursor', () async {
    final page = await repository.listPage(
      role: EngagementRole.rider,
      pageSize: 5,
    );

    expect(page.items, hasLength(5));
    expect(page.items.first.id, 'rider-12');
    expect(page.nextCursor, '5');
    expect(page.hasMore, isTrue);
  });

  test('Second page continues without duplicates', () async {
    final first = await repository.listPage(
      role: EngagementRole.rider,
      pageSize: 5,
    );

    final second = await repository.listPage(
      role: EngagementRole.rider,
      cursor: first.nextCursor,
      pageSize: 5,
    );

    expect(second.items, hasLength(5));
    expect(second.items.first.id, 'rider-7');
    expect(second.nextCursor, '10');

    final firstIds = first.items.map((item) => item.id).toSet();
    final secondIds = second.items.map((item) => item.id).toSet();

    expect(firstIds.intersection(secondIds), isEmpty);
  });

  test('Last page has no next cursor', () async {
    final page = await repository.listPage(
      role: EngagementRole.rider,
      cursor: '10',
      pageSize: 5,
    );

    expect(page.items, hasLength(2));
    expect(page.nextCursor, isNull);
    expect(page.hasMore, isFalse);
  });

  test('Driver pagination never exposes Rider data', () async {
    final page = await repository.listPage(
      role: EngagementRole.driver,
      pageSize: 10,
    );

    expect(page.items, hasLength(1));
    expect(page.items.single.id, 'driver-1');
    expect(
      page.items.every((item) => item.role == EngagementRole.driver),
      isTrue,
    );
  });

  test('Invalid cursors and page sizes are rejected', () async {
    for (final cursor in ['abc', '-1', '999', '01']) {
      await expectLater(
        repository.listPage(
          role: EngagementRole.rider,
          cursor: cursor,
        ),
        throwsA(isA<EngagementException>()),
      );
    }

    for (final size in [0, -1, 51]) {
      await expectLater(
        repository.listPage(
          role: EngagementRole.rider,
          pageSize: size,
        ),
        throwsA(isA<EngagementException>()),
      );
    }
  });

  test('Pagination failure supports retry', () async {
    repository.nextFailure = EngagementFailure.unavailable;

    await expectLater(
      repository.listPage(role: EngagementRole.rider),
      throwsA(isA<EngagementException>()),
    );

    final page = await repository.listPage(
      role: EngagementRole.rider,
    );

    expect(page.items, hasLength(10));
    expect(page.hasMore, isTrue);
  });
}
