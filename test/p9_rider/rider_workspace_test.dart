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
        (await repo.readHelp('blocked') as RiderFailure<List<RiderHelpRequest>>)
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
    expect(find.text('No help requests in this session.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('p9-name')), 'Alice Updated');
    await tester.tap(find.text('Save name'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('p9-profile-name'))).data,
        'Alice Updated');
    await tester.enterText(find.byKey(const Key('p9-subject')), 'Question');
    await tester.enterText(find.byKey(const Key('p9-message')), 'Please help.');
    await tester.scrollUntilVisible(
      find.text('Create local help request'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Create local help request'));
    await tester.pumpAndSettle();
    expect(find.text('Question'), findsWidgets);
  });

  testWidgets('seeded request statuses and exact detail are visible to owner',
      (tester) async {
    final repo = FakeRiderProfileHelpRepository(riders: [
      alice,
      bob
    ], requests: [
      const RiderHelpRequest(
        id: 'local-seed',
        riderId: 'alice',
        subject: 'Previous request',
        message: 'Resolved locally',
        status: RiderHelpStatus.resolved,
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
    expect(find.text('resolved'), findsOneWidget);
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
  Future<RiderResult<List<RiderHelpRequest>>> readHelp(String riderId) =>
      delegate.readHelp(riderId);
  @override
  Future<RiderResult<RiderHelpRequest>> readHelpDetail(
          String riderId, String requestId) =>
      delegate.readHelpDetail(riderId, requestId);
  @override
  Future<RiderResult<RiderHelpRequest>> createHelp(
          String riderId, RiderHelpDraft draft) =>
      delegate.createHelp(riderId, draft);
}
