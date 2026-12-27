import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/features/p9_backend/supabase_notification_realtime.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/data/supabase_saved_places_storage.dart';

const _riderA = AppUser(
  id: 'rider-a',
  name: 'Omar',
  email: 'omar@ridex.jo',
  role: RideRole.rider,
);

const _riderB = AppUser(
  id: 'rider-b',
  name: 'Lina',
  email: 'lina@ridex.jo',
  role: RideRole.rider,
);

class _StubAuthRepo implements AuthRepository {
  _StubAuthRepo(this.current);
  AppUser? current;

  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();

  @override
  Future<AppUser> continueAsDemo() async => current ?? _riderA;

  @override
  Future<AppUser?> restoreSession() async => current;

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async =>
      current ?? _riderA;

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async =>
      current ?? _riderA;

  @override
  Future<void> signOut() async {
    current = null;
  }
}

class _FakeRemoteSavedPlacesRepo implements RemoteSavedPlacesRepository {
  _FakeRemoteSavedPlacesRepo({this.undeployed = false});

  bool undeployed;
  final Map<String, List<SavedPlace>> store = {};
  int upsertCalls = 0;
  int deleteCalls = 0;

  @override
  Future<List<SavedPlace>> list(String userId) async {
    if (undeployed) {
      throw const SavedPlacesBackendUnavailableException('PGRST202');
    }
    return List.of(store[userId] ?? const []);
  }

  @override
  Future<SavedPlace> upsert(String userId, SavedPlace place,
      {String? operationId}) async {
    if (undeployed) {
      throw const SavedPlacesBackendUnavailableException('PGRST202');
    }
    upsertCalls++;
    final list = store.putIfAbsent(userId, () => []);
    final idx = list.indexWhere(
      (p) =>
          p.id == place.id ||
          (p.isHome && place.isHome) ||
          (p.isWork && place.isWork),
    );
    if (idx >= 0) {
      list[idx] = place;
    } else {
      list.add(place);
    }
    return place;
  }

  @override
  Future<RemoteSavedPlaceDeleteOutcome> delete(
    String userId,
    String placeId, {
    int? expectedRevision,
    DateTime? expectedUpdatedAt,
  }) async {
    if (undeployed) {
      throw const SavedPlacesBackendUnavailableException('PGRST202');
    }
    deleteCalls++;
    final list = store[userId];
    if (list == null) return RemoteSavedPlaceDeleteOutcome.notFound;
    final before = list.length;
    list.removeWhere((p) => p.id == placeId);
    return list.length < before
        ? RemoteSavedPlaceDeleteOutcome.deleted
        : RemoteSavedPlaceDeleteOutcome.notFound;
  }
}

class _FakeRealtimeSub implements NotificationRealtimeSubscription {
  int startCount = 0;
  int disposeCount = 0;
  bool _active = false;
  void Function()? _callback;

  @override
  bool get isActive => _active;

  @override
  void start(void Function() onNotificationChanged) {
    if (_active) return;
    startCount++;
    _active = true;
    _callback = onNotificationChanged;
  }

  void emitChange() {
    if (_active) _callback?.call();
  }

  @override
  void dispose() {
    disposeCount++;
    _active = false;
    _callback = null;
  }
}

class _MutableNotifRepo implements EngagementNotificationRepository {
  _MutableNotifRepo(this.items);

  final List<EngagementNotification> items;
  EngagementFailure? nextFailure;

  int get exactUnread => items.where((e) => !e.isRead).length;

  @override
  Future<List<EngagementNotification>> listNotifications(
      EngagementRole role) async {
    if (nextFailure != null) {
      final f = nextFailure!;
      nextFailure = null;
      throw EngagementException(f);
    }
    return List.of(items);
  }

  @override
  Future<EngagementNotification> getNotification(
      EngagementRole role, String id) async {
    return items.firstWhere((e) => e.id == id);
  }

  @override
  Future<void> markRead(EngagementRole role, String id) async {
    final idx = items.indexWhere((e) => e.id == id);
    if (idx >= 0) items[idx] = items[idx].copyWith(isRead: true);
  }

  @override
  Future<void> markAllRead(EngagementRole role) async {
    for (var i = 0; i < items.length; i++) {
      items[i] = items[i].copyWith(isRead: true);
    }
  }
}

RideLocation _loc(String label, {double lat = 31.95, double lng = 35.91}) =>
    RideLocation(
      point: LocationPoint(latitude: lat, longitude: lng),
      label: label,
      address: '$label, Amman',
      source: LocationSelectionSource.search,
    );

void main() {
  group('Saved Places — validation, limits, Home/Work uniqueness & hybrid sync',
      () {
    test('rejects invalid coordinates and out-of-bounds labels', () async {
      final storage = MemorySavedPlacesStorage();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_StubAuthRepo(_riderA)),
          savedPlacesStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      container.read(sessionControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      container.read(savedPlacesControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final ctrl = container.read(savedPlacesControllerProvider.notifier);

      // LocationPoint itself rejects invalid latitude > 90 & longitude < -180
      expect(
        () => LocationPoint(latitude: 95.0, longitude: 35.91),
        throwsArgumentError,
      );
      expect(
        () => LocationPoint(latitude: 31.95, longitude: -185.0),
        throwsArgumentError,
      );

      // Empty label rejected
      await ctrl.addOrUpdatePlace(
        label: '   ',
        kind: SavedPlaceKind.bookmark,
        location: _loc('Empty'),
      );
      expect(container.read(savedPlacesControllerProvider).places, isEmpty);
      expect(
        container.read(savedPlacesControllerProvider).error,
        contains('1 and 80'),
      );

      // Label > 80 chars rejected
      await ctrl.addOrUpdatePlace(
        label: 'A' * 81,
        kind: SavedPlaceKind.bookmark,
        location: _loc('Long'),
      );
      expect(container.read(savedPlacesControllerProvider).places, isEmpty);
    });

    test('enforces Home/Work uniqueness and max 12 places limit', () async {
      final storage = MemorySavedPlacesStorage();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_StubAuthRepo(_riderA)),
          savedPlacesStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      container.read(sessionControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      container.read(savedPlacesControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final ctrl = container.read(savedPlacesControllerProvider.notifier);

      // Save Home twice -> still only 1 Home
      await ctrl.addOrUpdatePlace(
        label: 'Home 1',
        kind: SavedPlaceKind.home,
        location: _loc('Home 1'),
      );
      await ctrl.addOrUpdatePlace(
        label: 'Home 2',
        kind: SavedPlaceKind.home,
        location: _loc('Home 2', lat: 31.96),
      );
      final afterHomes = container.read(savedPlacesControllerProvider).places;
      expect(afterHomes.where((p) => p.isHome).length, 1);
      expect(afterHomes.first.label, 'Home 2');

      // Fill up to 12 places total
      for (var i = 1; i <= 11; i++) {
        await ctrl.addOrUpdatePlace(
          label: 'Spot $i',
          kind: SavedPlaceKind.bookmark,
          location: _loc('Spot $i', lat: 31.90 + i * 0.01),
        );
      }
      expect(container.read(savedPlacesControllerProvider).places.length, 12);

      // 13th place rejected cleanly
      await ctrl.addOrUpdatePlace(
        label: 'Spot 13',
        kind: SavedPlaceKind.bookmark,
        location: _loc('Spot 13', lat: 32.05),
      );
      expect(container.read(savedPlacesControllerProvider).places.length, 12);
      expect(
        container.read(savedPlacesControllerProvider).error,
        contains('12'),
      );
    });

    test(
        'HybridSavedPlacesStorage preserves local places when undeployed and merges without loss or duplicates on first sync',
        () async {
      final t1 = DateTime.utc(2026, 12, 18, 10);
      final t2 = DateTime.utc(2026, 12, 19, 10);
      final local = MemorySavedPlacesStorage({
        _riderA.id: [
          SavedPlace(
            id: 'home',
            label: 'Home (Local Newer)',
            kind: SavedPlaceKind.home,
            location: _loc('Abdoun', lat: 31.9462, lng: 35.8871),
            updatedAt: t2,
          ),
          SavedPlace(
            id: 'local-gym',
            label: 'Gym',
            kind: SavedPlaceKind.bookmark,
            location: _loc('Gym', lat: 31.9700, lng: 35.8900),
            updatedAt: t2,
          ),
        ],
      });

      final remote = _FakeRemoteSavedPlacesRepo(undeployed: true);
      final hybrid = HybridSavedPlacesStorage(local: local, remote: remote);

      // 1. Before migration deploy -> falls back cleanly to localOnly without loss
      final beforeDeploy = await hybrid.load(_riderA.id);
      expect(hybrid.lastSyncMode, SavedPlacesSyncMode.localOnly);
      expect(beforeDeploy.length, 2);

      // 2. After migration deploy -> server has older Home + Work; local has newer Home + Gym
      remote.undeployed = false;
      remote.store[_riderA.id] = [
        SavedPlace(
          id: 'srv-home-uuid',
          label: 'Home (Old Server)',
          kind: SavedPlaceKind.home,
          location: _loc('Old', lat: 31.9400, lng: 35.8800),
          updatedAt: t1,
        ),
        SavedPlace(
          id: 'srv-work-uuid',
          label: 'Work',
          kind: SavedPlaceKind.work,
          location: _loc('Abdali', lat: 31.9631, lng: 35.9073),
          updatedAt: t1,
        ),
      ];

      final afterSync = await hybrid.load(_riderA.id);
      expect(hybrid.lastSyncMode, SavedPlacesSyncMode.pendingSync);
      // A saved Home without a server revision cannot overwrite the server Home.
      expect(afterSync.length, 3);
      expect(
          afterSync.where((p) => p.isHome).single.label, 'Home (Old Server)');
      expect(afterSync.where((p) => p.isWork).single.label, 'Work');
      expect(afterSync.any((p) => p.label == 'Gym'), isTrue);
      // Local-only Gym was uploaded to server
      expect(remote.store[_riderA.id]!.any((p) => p.label == 'Gym'), isTrue);

      // 3. Rider B sees zero places from Rider A
      final riderBPlaces = await hybrid.load(_riderB.id);
      expect(riderBPlaces, isEmpty);
    });
  });

  group('Notifications — foreground Realtime lifecycle & recovery', () {
    test(
        'subscribes once, refreshes unread count & items without duplicates, recovers from transient error, and disposes cleanly',
        () async {
      final now = DateTime.now();
      final repo = _MutableNotifRepo([
        EngagementNotification(
          id: 'n-1',
          role: EngagementRole.rider,
          title: 'Driver assigned',
          body: 'Tariq is on the way.',
          createdAt: now.subtract(const Duration(minutes: 5)),
          isRead: false,
        ),
      ]);
      final sub = _FakeRealtimeSub();
      final controller = EngagementNotificationController(
        repository: repo,
        role: EngagementRole.rider,
        totalUnreadCountLoader: (_) async => repo.exactUnread,
        realtimeSubscription: sub,
      );

      await controller.load();
      // Calling startRealtime again must not create duplicate subscriptions
      controller.startRealtime();
      expect(sub.startCount, 1);
      expect(controller.isRealtimeActive, isTrue);
      expect(controller.totalUnreadCount, 1);

      // Incoming notification arrives via Realtime signal
      repo.items.insert(
        0,
        EngagementNotification(
          id: 'n-2',
          role: EngagementRole.rider,
          title: 'Driver arrived',
          body: 'Tariq is outside.',
          createdAt: now,
          isRead: false,
        ),
      );
      sub.emitChange();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
          controller.notifications.map((e) => e.id).toList(), ['n-2', 'n-1']);
      expect(controller.totalUnreadCount, 2);

      // Transient connectivity error during silent refresh preserves ready UI
      repo.nextFailure = EngagementFailure.unavailable;
      sub.emitChange();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.status, NotificationViewStatus.ready);
      expect(controller.notifications.length, 2);

      // Recovery on next Realtime signal syncs read state from another device
      repo.items[0] = repo.items[0].copyWith(isRead: true);
      sub.emitChange();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.totalUnreadCount, 1);

      // Disposal tears down Realtime subscription cleanly (sign-out / account switch)
      controller.dispose();
      expect(sub.disposeCount, 1);
      expect(controller.isRealtimeActive, isFalse);
    });
  });

  group('SQL Migration Contract Checks (Local Files)', () {
    test(
        '20261219120000_p9_y06_rider_saved_places.sql contains required security & concurrency guards',
        () {
      final sql = File(
        'supabase/migrations/20261219120000_p9_y06_rider_saved_places.sql',
      ).readAsStringSync();

      expect(sql, contains('enable row level security'));
      expect(sql, contains('rider_saved_places_one_home_idx'));
      expect(sql, contains('rider_saved_places_one_work_idx'));
      expect(sql, contains('pg_advisory_xact_lock'));
      expect(sql, contains('private.is_valid_route_location'));
      expect(sql, contains('private.rider_saved_place_session_is_active'));
      expect(sql, contains('public.rider_list_saved_places()'));
      expect(sql, contains('public.rider_upsert_saved_place'));
      expect(sql, contains('public.rider_delete_saved_place'));
    });

    test(
        '20261219120500_p9_y07_notifications_realtime_publication.sql configures publication safely',
        () {
      final sql = File(
        'supabase/migrations/20261219120500_p9_y07_notifications_realtime_publication.sql',
      ).readAsStringSync();

      expect(sql,
          contains('alter table public.notifications replica identity full'));
      expect(
          sql,
          contains(
              'alter publication supabase_realtime add table public.notifications'));
    });
  });
}
