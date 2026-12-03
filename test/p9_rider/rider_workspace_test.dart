import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_rider/fake_rider_profile_help_repository.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_contract.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_screen.dart';
import 'package:ridex/features/p9_rider/rider_workspace_controller.dart';

const alice = AppUser(
  id: 'alice',
  name: 'Alice Rider',
  email: 'alice@example.test',
  role: RideRole.rider,
);
const bob = AppUser(
  id: 'bob',
  name: 'Bob Rider',
  email: 'bob@example.test',
  role: RideRole.rider,
);

void main() {
  test('O01 validates edits and changes only the owning Rider fake', () async {
    final repo = FakeRiderProfileHelpRepository(riders: [alice, bob]);
    final controller = RiderWorkspaceController(repo)..switchSession('alice');
    await controller.load();
    expect(controller.phase, RiderWorkspacePhase.ready);
    expect(
        await controller.editProfile(const RiderProfileEdit(name: ' ')), false);
    expect(controller.actionError, 'Enter your name.');
    expect(
        await controller.editProfile(const RiderProfileEdit(name: 'Alice New')),
        true);
    expect(controller.profile!.name, 'Alice New');
    expect(controller.profile!.email, alice.email);
    expect((await repo.readProfile('bob') as RiderSuccess<AppUser>).value.name,
        'Bob Rider');
    controller.dispose();
  });

  test('O02 creates, lists, reads exact local detail and isolates Riders',
      () async {
    final repo = FakeRiderProfileHelpRepository(riders: [alice, bob]);
    final a = RiderWorkspaceController(repo)..switchSession('alice');
    await a.load();
    final emptyPage = await repo.readHelp('alice');
    expect(emptyPage, isA<RiderSuccess<RiderHelpPage>>());
    expect((emptyPage as RiderSuccess<RiderHelpPage>).value.items, isEmpty);
    expect(await a.createHelp(const RiderHelpDraft(subject: '', message: 'x')),
        false);
    expect(
        await a.createHelp(
            const RiderHelpDraft(subject: 'Pickup', message: 'Need help')),
        true);
    final id = a.requests.single.id;
    expect(a.requests.single.status, RiderHelpStatus.open);
    a.switchSession('bob');
    await a.load();
    expect(a.requests, isEmpty);
    await a.openHelp(id);
    expect(a.selectedRequest, isNull);
    expect(a.phase, RiderWorkspacePhase.ready);
    a.dispose();
  });

  test('O03 expires and clears all profile, list and selected detail',
      () async {
    final repo = FakeRiderProfileHelpRepository(riders: [alice]);
    final controller = RiderWorkspaceController(repo)..switchSession('alice');
    await controller.load();
    expect(
        await controller
            .createHelp(const RiderHelpDraft(subject: 'A', message: 'B')),
        true);
    repo.failures['alice'] = RiderFeatureFailure.expired;
    await controller.load();
    expect(controller.phase, RiderWorkspacePhase.expired);
    expect(controller.profile, isNull);
    expect(controller.requests, isEmpty);
    expect(controller.selectedRequest, isNull);
    controller.switchSession(null);
    expect(controller.phase, RiderWorkspacePhase.signedOut);
    controller.dispose();
  });

  test('O03 retry restores data after unavailable response', () async {
    final repo = FakeRiderProfileHelpRepository(riders: [alice]);
    repo.failures['alice'] = RiderFeatureFailure.unavailable;
    final controller = RiderWorkspaceController(repo)..switchSession('alice');
    await controller.load();
    expect(controller.phase, RiderWorkspacePhase.error);
    repo.failures.clear();
    await controller.load();
    expect(controller.phase, RiderWorkspacePhase.ready);
    controller.dispose();
  });

  test('blocked Rider cannot read or mutate the fake account', () async {
    const blocked = AppUser(
      id: 'blocked',
      name: 'Blocked',
      email: 'blocked@example.test',
      role: RideRole.rider,
      isBlocked: true,
    );
    final repo = FakeRiderProfileHelpRepository(riders: [blocked]);
    final controller = RiderWorkspaceController(repo)..switchSession('blocked');
    await controller.load();
    expect(controller.phase, RiderWorkspacePhase.expired);
    expect(controller.profile, isNull);
    expect(
      await controller.createHelp(
          const RiderHelpDraft(subject: 'Question', message: 'Help')),
      false,
    );
    expect(
        (await repo.readHelp('blocked') as RiderFailure<RiderHelpPage>)
            .reason,
        RiderFeatureFailure.unauthorized);
    controller.dispose();
  });

  test('late read from old session cannot display old Rider after switch',
      () async {
    final gate = Completer<RiderResult<AppUser>>();
    final repo = _DelayedProfileRepo(
        FakeRiderProfileHelpRepository(riders: [alice, bob]), gate);
    final controller = RiderWorkspaceController(repo)..switchSession('alice');
    controller.switchSession('bob');
    await controller.load();
    expect(controller.profile!.id, 'bob');
    gate.complete(const RiderSuccess(alice));
    await Future<void>.delayed(Duration.zero);
    expect(controller.profile!.id, 'bob');
    controller.dispose();
  });

  testWidgets('provider overrides show empty, edited profile and created help',
      (tester) async {
    final repository = FakeRiderProfileHelpRepository(riders: [alice]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        riderWorkspaceSessionProvider.overrideWithValue('alice'),
        riderProfileHelpRepositoryProvider.overrideWithValue(repository),
      ],
      child: const MaterialApp(home: RiderProfileHelpScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No help requests yet.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('p9-name')), 'Alice Updated');
    await tester.tap(find.text('Save name'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('p9-profile-name'))).data,
        'Alice Updated');
    await tester.scrollUntilVisible(
      find.byKey(const Key('p9-subject')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byKey(const Key('p9-subject')), 'Question');
    await tester.scrollUntilVisible(
      find.byKey(const Key('p9-message')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byKey(const Key('p9-message')), 'Please help.');
    await tester.scrollUntilVisible(
      find.text('Create local help request'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Create local help request'));
    await tester.pumpAndSettle();
    expect(find.text('Question'), findsWidgets);
    expect(find.textContaining('Local preview only — not sent to support'),
        findsOneWidget);
  });

  testWidgets('seeded request statuses and exact detail are visible to owner',
      (tester) async {
    final repo = FakeRiderProfileHelpRepository(riders: [
      alice,
      bob
    ], requests: [
      RiderHelpRequest(
        id: 'local-seed',
        riderId: 'alice',
        subject: 'Previous request',
        message: 'Resolved locally',
        status: RiderHelpStatus.resolved,
        createdAt: DateTime.utc(2026),
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        riderWorkspaceSessionProvider.overrideWithValue('alice'),
        riderProfileHelpRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(home: RiderProfileHelpScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('resolved\n'), findsOneWidget);
    await tester.tap(find.byKey(const Key('p9-help-local-seed')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Resolved locally'), findsOneWidget);
  });

  testWidgets('signed out and expired accounts never show Rider data',
      (tester) async {
    final repo = FakeRiderProfileHelpRepository(riders: [alice]);
    final session = StateProvider<String?>((ref) => 'alice');
    await tester.pumpWidget(ProviderScope(
      overrides: [
        riderWorkspaceSessionProvider.overrideWith((ref) => ref.watch(session)),
        riderProfileHelpRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(home: RiderProfileHelpScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Alice Rider'), findsOneWidget);
    final container = ProviderScope.containerOf(
        tester.element(find.byType(RiderProfileHelpScreen)));
    container.read(session.notifier).state = null;
    await tester.pumpAndSettle();
    expect(find.text('Alice Rider'), findsNothing);
    expect(find.textContaining('Sign in to view'), findsOneWidget);
    repo.failures['alice'] = RiderFeatureFailure.expired;
    container.read(session.notifier).state = 'alice';
    await tester.pumpAndSettle();
    expect(find.textContaining('session expired'), findsOneWidget);
    expect(find.text('Alice Rider'), findsNothing);
  });

  testWidgets('loading, error and retry show only authorized profile',
      (tester) async {
    final gate = Completer<RiderResult<AppUser>>();
    final fake = FakeRiderProfileHelpRepository(riders: [alice]);
    final repo = _DelayedProfileRepo(fake, gate);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        riderWorkspaceSessionProvider.overrideWithValue('alice'),
        riderProfileHelpRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(home: RiderProfileHelpScreen()),
    ));
    expect(find.byKey(const Key('p9-loading')), findsOneWidget);
    gate.complete(const RiderFailure(RiderFeatureFailure.unavailable));
    await tester.pumpAndSettle();
    expect(find.text('Profile and help are unavailable.'), findsOneWidget);
    fake.failures['alice'] = RiderFeatureFailure.expired;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining('session expired'), findsOneWidget);
  });

  test('Help draft enforces backend field bounds and optional UUIDs', () {
    const valid = RiderHelpDraft(
      category: RiderHelpCategory.payment,
      priority: RiderHelpPriority.high,
      subject: 'Refund question',
      message: 'Cash receipt question',
      tripId: '  ',
      paymentId: '018f2a4b-7c9d-4e1f-8a6b-0c2d4e6f8a10',
    );
    expect(valid.validationError, isNull);
    expect(valid.normalizedTripId, isNull);
    expect(valid.normalizedPaymentId, isNotNull);
    expect(
      RiderHelpDraft(
        subject: List.filled(161, 'x').join(),
        message: 'Message',
      ).subjectError,
      'Use at most 160 characters.',
    );
    expect(
      const RiderHelpDraft(subject: 'Question', message: 'CVV 123').messageError,
      'Remove card or security-code details.',
    );
    expect(
      const RiderHelpDraft(
        subject: 'Question',
        message: 'Message',
        tripId: 'not-a-uuid',
      ).referenceError,
      'Enter a valid Trip ID.',
    );
  });

  test('duplicate taps share one logical submission and one generated key',
      () async {
    final fake = FakeRiderProfileHelpRepository(riders: [alice]);
    final gate = Completer<RiderResult<RiderHelpRequest>>();
    final repo = _HelpAttemptRepository(
      fake,
      submitHelp: (_, __) => gate.future,
    );
    var generated = 0;
    final controller = RiderWorkspaceController(
      repo,
      idempotencyKeyFactory: () => 'stable-key-${++generated}',
    )..switchSession('alice');
    await controller.load();
    final first = controller.createHelp(
      const RiderHelpDraft(subject: 'Question', message: 'Please help'),
    );
    final duplicateTap = await controller.createHelp(
      const RiderHelpDraft(subject: 'Question', message: 'Please help'),
    );
    expect(duplicateTap, isFalse);
    expect(generated, 1);
    expect(repo.submittedDrafts, hasLength(1));
    gate.complete(await fake.createHelp('alice', repo.submittedDrafts.single));
    expect(await first, isTrue);
    expect(controller.submissionState, RiderHelpSubmissionState.idle);
    expect(controller.requests, hasLength(1));
    controller.dispose();
  });

  test('uncertain transport retries identical payload and idempotency key',
      () async {
    final fake = FakeRiderProfileHelpRepository(riders: [alice]);
    var calls = 0;
    final repo = _HelpAttemptRepository(fake, submitHelp: (riderId, draft) async {
      calls++;
      if (calls == 1) {
        await fake.createHelp(riderId, draft);
        throw StateError('response lost after backend write');
      }
      return fake.createHelp(riderId, draft);
    });
    var generated = 0;
    final controller = RiderWorkspaceController(
      repo,
      idempotencyKeyFactory: () => 'retry-key-${++generated}',
    )..switchSession('alice');
    await controller.load();
    final draft = const RiderHelpDraft(
      category: RiderHelpCategory.safety,
      priority: RiderHelpPriority.urgent,
      subject: 'Need help',
      message: 'Please contact me',
    );
    expect(await controller.createHelp(draft), isFalse);
    expect(controller.submissionState, RiderHelpSubmissionState.uncertain);
    expect(controller.requests, isEmpty);
    final firstAttempt = controller.pendingHelpAttempt!.draft;
    expect(firstAttempt.idempotencyKey, 'retry-key-1');
    expect(await controller.retryHelp(), isTrue);
    expect(generated, 1);
    expect(repo.submittedDrafts, hasLength(2));
    expect(repo.submittedDrafts[0].idempotencyKey,
        repo.submittedDrafts[1].idempotencyKey);
    expect(repo.submittedDrafts[0].category, draft.category);
    expect(repo.submittedDrafts[0].subject, repo.submittedDrafts[1].subject);
    expect(repo.submittedDrafts[0].message, repo.submittedDrafts[1].message);
    expect(repo.submittedDrafts[0].priority, repo.submittedDrafts[1].priority);
    expect(repo.submittedDrafts[0].tripId, repo.submittedDrafts[1].tripId);
    expect(repo.submittedDrafts[0].paymentId, repo.submittedDrafts[1].paymentId);
    expect(fake.createdCount, 1);
    expect(controller.requests.single.delivery, RiderHelpDelivery.localOnly);
    expect(
      await controller.createHelp(
        const RiderHelpDraft(subject: 'New question', message: 'New payload'),
      ),
      isTrue,
    );
    expect(generated, 2);
    expect(repo.submittedDrafts.last.idempotencyKey, 'retry-key-2');
    expect(fake.createdCount, 2);
    controller.dispose();
  });

  test('pending key is isolated by Rider session and survives account switch',
      () async {
    final fake = FakeRiderProfileHelpRepository(riders: [alice, bob]);
    var throwAfterWrite = true;
    final repo = _HelpAttemptRepository(fake, submitHelp: (riderId, draft) async {
      final result = await fake.createHelp(riderId, draft);
      if (throwAfterWrite) {
        throwAfterWrite = false;
        throw StateError('uncertain response');
      }
      return result;
    });
    var generated = 0;
    final controller = RiderWorkspaceController(
      repo,
      idempotencyKeyFactory: () => 'session-key-${++generated}',
    )..switchSession('alice');
    await controller.load();
    expect(
      await controller.createHelp(
        const RiderHelpDraft(subject: 'Question', message: 'Original payload'),
      ),
      isFalse,
    );
    final aliceKey = controller.pendingHelpAttempt!.draft.idempotencyKey;
    controller.switchSession('bob');
    await Future<void>.delayed(Duration.zero);
    expect(controller.pendingHelpAttempt, isNull);
    expect(controller.requests, isEmpty);
    controller.switchSession('alice');
    await Future<void>.delayed(Duration.zero);
    expect(controller.pendingHelpAttempt!.draft.idempotencyKey, aliceKey);
    expect(controller.requests, hasLength(1));
    expect(await controller.retryHelp(), isTrue);
    expect(generated, 1);
    expect(fake.createdCount, 1);
    controller.dispose();
  });

  test('cursor pages are ordered, exclusive, and deduplicated', () async {
    final at = DateTime.utc(2026, 12, 1);
    final seeded = List.generate(
      22,
      (index) => RiderHelpRequest(
        id: 'request-${(index + 1).toString().padLeft(2, '0')}',
        riderId: 'alice',
        subject: 'Request $index',
        message: 'Details $index',
        status: RiderHelpStatus.open,
        createdAt: at,
      ),
    );
    final controller = RiderWorkspaceController(
      FakeRiderProfileHelpRepository(riders: [alice], requests: seeded),
    )..switchSession('alice');
    await Future<void>.delayed(Duration.zero);
    expect(controller.requests, hasLength(20));
    expect(controller.canLoadMore, isTrue);
    expect(await controller.loadMoreHelp(), isTrue);
    expect(controller.requests, hasLength(22));
    expect(controller.requests.map((request) => request.id).toSet(), hasLength(22));
    expect(controller.canLoadMore, isFalse);
    controller.dispose();
  });

  test('failed next page preserves loaded rows and supports retry', () async {
    final at = DateTime.utc(2026, 12, 1);
    final seeded = List.generate(
      21,
      (index) => RiderHelpRequest(
        id: 'page-${(index + 1).toString().padLeft(2, '0')}',
        riderId: 'alice',
        subject: 'Request $index',
        message: 'Details $index',
        status: RiderHelpStatus.open,
        createdAt: at,
      ),
    );
    final fake = FakeRiderProfileHelpRepository(riders: [alice], requests: seeded);
    var failNext = true;
    final repo = _HelpAttemptRepository(fake, listHelp: (id, limit, cursor) async {
      if (cursor != null && failNext) {
        failNext = false;
        return const RiderFailure(RiderFeatureFailure.unavailable);
      }
      return fake.readHelp(id, limit: limit, cursor: cursor);
    });
    final controller = RiderWorkspaceController(repo)..switchSession('alice');
    await Future<void>.delayed(Duration.zero);
    final firstPage = controller.requests;
    expect(firstPage, hasLength(20));
    expect(await controller.loadMoreHelp(), isFalse);
    expect(controller.requests, firstPage);
    expect(controller.helpPageError, isNotNull);
    expect(await controller.loadMoreHelp(), isTrue);
    expect(controller.requests, hasLength(21));
    expect(controller.helpPageError, isNull);
    controller.dispose();
  });

  test('same key with changed payload returns conflict without replacing row',
      () async {
    final fake = FakeRiderProfileHelpRepository(riders: [alice]);
    const original = RiderHelpDraft(
      subject: 'Question',
      message: 'First payload',
      idempotencyKey: 'fixed-key',
    );
    final created = await fake.createHelp('alice', original);
    expect(created, isA<RiderSuccess<RiderHelpRequest>>());
    const changed = RiderHelpDraft(
      subject: 'Question',
      message: 'Different payload',
      idempotencyKey: 'fixed-key',
    );
    final conflict = await fake.createHelp('alice', changed);
    expect(conflict, isA<RiderFailure<RiderHelpRequest>>());
    expect((conflict as RiderFailure<RiderHelpRequest>).reason,
        RiderFeatureFailure.duplicate);
    expect(fake.createdCount, 1);
  });

  test('pagination resets on account change and drops stale page results',
      () async {
    final at = DateTime.utc(2026, 12, 1);
    final seeded = List.generate(
      22,
      (index) => RiderHelpRequest(
        id: 'stale-${(index + 1).toString().padLeft(2, '0')}',
        riderId: 'alice',
        subject: 'Request $index',
        message: 'Details $index',
        status: RiderHelpStatus.open,
        createdAt: at,
      ),
    );
    final fake = FakeRiderProfileHelpRepository(riders: [alice, bob], requests: seeded);
    final gate = Completer<RiderResult<RiderHelpPage>>();
    final repo = _HelpAttemptRepository(
      fake,
      listHelp: (id, limit, cursor) => cursor == null
          ? fake.readHelp(id, limit: limit)
          : gate.future,
    );
    final controller = RiderWorkspaceController(repo)..switchSession('alice');
    await Future<void>.delayed(Duration.zero);
    expect(controller.requests, hasLength(20));
    final cursor = RiderHelpCursor(
      createdAt: controller.requests.last.createdAt,
      id: controller.requests.last.id,
    );
    final pendingPage = controller.loadMoreHelp();
    controller.switchSession('bob');
    await Future<void>.delayed(Duration.zero);
    expect(controller.requests, isEmpty);
    expect(controller.canLoadMore, isFalse);
    gate.complete(await fake.readHelp('alice', limit: 20, cursor: cursor));
    expect(await pendingPage, isFalse);
    expect(controller.requests, isEmpty);
    controller.dispose();
  });
}

class _DelayedProfileRepo implements RiderProfileHelpRepository {
  _DelayedProfileRepo(this.delegate, this.gate);
  final RiderProfileHelpRepository delegate;
  final Completer<RiderResult<AppUser>> gate;
  bool _first = true;
  @override
  Future<RiderResult<AppUser>> readProfile(String riderId) {
    if (riderId == 'alice' && _first) {
      _first = false;
      return gate.future;
    }
    return delegate.readProfile(riderId);
  }

  @override
  Future<RiderResult<AppUser>> editProfile(
          String riderId, RiderProfileEdit edit) =>
      delegate.editProfile(riderId, edit);
  @override
  Future<RiderResult<RiderHelpPage>> readHelp(String riderId,
          {int limit = 20, RiderHelpCursor? cursor}) =>
      delegate.readHelp(riderId, limit: limit, cursor: cursor);
  @override
  Future<RiderResult<RiderHelpRequest>> readHelpDetail(
          String riderId, String requestId) =>
      delegate.readHelpDetail(riderId, requestId);
  @override
  Future<RiderResult<RiderHelpRequest>> createHelp(
          String riderId, RiderHelpDraft draft) =>
      delegate.createHelp(riderId, draft);
}

class _HelpAttemptRepository implements RiderProfileHelpRepository {
  _HelpAttemptRepository(
    this.delegate, {
    this.submitHelp,
    this.listHelp,
  });

  final RiderProfileHelpRepository delegate;
  final Future<RiderResult<RiderHelpRequest>> Function(
      String, RiderHelpDraft)? submitHelp;
  final Future<RiderResult<RiderHelpPage>> Function(
      String, int, RiderHelpCursor?)? listHelp;
  final submittedDrafts = <RiderHelpDraft>[];

  @override
  Future<RiderResult<AppUser>> readProfile(String riderId) =>
      delegate.readProfile(riderId);
  @override
  Future<RiderResult<AppUser>> editProfile(
          String riderId, RiderProfileEdit edit) =>
      delegate.editProfile(riderId, edit);
  @override
  Future<RiderResult<RiderHelpPage>> readHelp(String riderId,
      {int limit = 20, RiderHelpCursor? cursor}) {
    final override = listHelp;
    return override == null
        ? delegate.readHelp(riderId, limit: limit, cursor: cursor)
        : override(riderId, limit, cursor);
  }
  @override
  Future<RiderResult<RiderHelpRequest>> readHelpDetail(
          String riderId, String requestId) =>
      delegate.readHelpDetail(riderId, requestId);
  @override
  Future<RiderResult<RiderHelpRequest>> createHelp(
      String riderId, RiderHelpDraft draft) {
    submittedDrafts.add(draft);
    return submitHelp == null
        ? delegate.createHelp(riderId, draft)
        : submitHelp!(riderId, draft);
  }
}
