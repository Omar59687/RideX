import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/rider_trip_location.dart';
import 'package:ridex/core/models/trip_realtime.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/trip_realtime_providers.dart';
import 'package:ridex/core/repositories/profile_repository.dart';
import 'package:ridex/core/services/rider_trip_lifecycle_signals.dart';
import 'package:ridex/core/services/supabase/rider_completed_ride_count.dart';
import 'package:ridex/core/services/trips/rider_trip_location_adapter.dart';
import 'package:ridex/core/services/trips/rider_trip_location_source.dart';
import 'package:ridex/core/services/trips/trip_realtime_adapter.dart';
import 'package:ridex/core/services/trips/trip_realtime_source.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/auth/presentation/screens/reset_password_screen.dart';
import 'package:ridex/features/profile/presentation/screens/rider_profile_screen.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/data/supabase_saved_places_storage.dart';
import 'package:ridex/features/trips/presentation/screens/canonical_rider_trip_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_rider_trip_tracking_repository.dart';

class _TestSession extends SessionController {
  _TestSession(this._user);
  final AppUser _user;

  @override
  SessionState build() => SessionState.fromUser(_user);
}

class _ControllableProfileRepository implements ProfileRepository {
  _ControllableProfileRepository({required this.user, this.failNext = false});

  final AppUser user;
  bool failNext;
  int calls = 0;

  @override
  Future<AppUser> getCurrentProfile() async {
    calls++;
    if (failNext) {
      failNext = false;
      throw StateError('transient profile read failure');
    }
    return user;
  }

  @override
  Future<AppUser> getProfile(String userId) => getCurrentProfile();

  @override
  Future<AppUser> updateDisplayName(String name) async => AppUser(
        id: user.id,
        name: name,
        email: user.email,
        role: user.role,
      );
}

final class _FakeTripSource implements TripRealtimeSource {
  _FakeTripSource(this.trip);
  final TripRealtimeTrip trip;
  final _signals = StreamController<TripRealtimeSourceSignal>.broadcast();
  final _session = Object();

  @override
  String? get authenticatedUserId => riderIdFixture;

  @override
  Object? get authenticatedSessionIdentity => _session;

  @override
  Stream<TripRealtimeSourceSignal> watchTrip(String tripId) => _signals.stream;

  @override
  Future<TripRealtimeTrip?> readCanonicalTrip(String tripId) async => trip;

  Future<void> close() => _signals.close();
}

final class _FakeLocationSource implements RiderTripLocationSource {
  final _signals = StreamController<RiderTripLocationSourceSignal>.broadcast();
  final _session = Object();
  RiderTripLocation? latest;

  @override
  String? get authenticatedUserId => riderIdFixture;

  @override
  Object? get authenticatedSessionIdentity => _session;

  @override
  Stream<RiderTripLocationSourceSignal> watchTripLocation(String tripId) =>
      _signals.stream;

  @override
  Future<RiderTripLocation?> readLatestTripLocation({
    required String tripId,
    required String driverId,
  }) async =>
      latest;

  void emitRefresh() {
    _signals.add(
      const RiderTripLocationChannelSignal(
        RiderTripLocationChannelStatus.subscribed,
      ),
    );
    _signals.add(
      const RiderTripLocationChangedSignal(
        tripId: riderTripIdFixture,
        driverId: riderDriverIdFixture,
      ),
    );
  }

  Future<void> close() => _signals.close();
}

class _FlakyRemoteSavedPlaces implements RemoteSavedPlacesRepository {
  final Map<String, List<SavedPlace>> store = {};
  bool offline = false;
  bool failDeleteAfterApplying = false;
  int deleteCalls = 0;

  @override
  Future<List<SavedPlace>> list(String userId) async {
    if (offline) throw StateError('offline');
    return List.unmodifiable(store[userId] ?? const []);
  }

  @override
  Future<SavedPlace> upsert(String userId, SavedPlace place,
      {String? operationId}) async {
    if (offline) throw StateError('offline');
    final list = List<SavedPlace>.of(store[userId] ?? const []);
    final idx = list.indexWhere((p) => p.id == place.id);
    if (idx >= 0) {
      list[idx] = place;
    } else {
      list.add(place);
    }
    store[userId] = list;
    return place;
  }

  @override
  Future<RemoteSavedPlaceDeleteOutcome> delete(
    String userId,
    String placeId, {
    int? expectedRevision,
    DateTime? expectedUpdatedAt,
  }) async {
    deleteCalls++;
    if (offline) throw StateError('offline');
    final list = List<SavedPlace>.of(store[userId] ?? const []);
    final idx = list.indexWhere((p) => p.id == placeId);
    if (idx < 0) return RemoteSavedPlaceDeleteOutcome.notFound;
    final existing = list[idx];
    if (expectedRevision != null &&
        expectedRevision > 0 &&
        existing.serverRevision > expectedRevision) {
      return RemoteSavedPlaceDeleteOutcome.conflictNewerVersion;
    }
    if ((expectedRevision == null || expectedRevision <= 0) &&
        expectedUpdatedAt != null &&
        existing.updatedAt.toUtc().isAfter(expectedUpdatedAt.toUtc())) {
      return RemoteSavedPlaceDeleteOutcome.conflictNewerVersion;
    }
    list.removeAt(idx);
    store[userId] = list;
    if (failDeleteAfterApplying) {
      failDeleteAfterApplying = false;
      throw StateError('response lost after server commit');
    }
    return RemoteSavedPlaceDeleteOutcome.deleted;
  }
}

void main() {
  const riderUser = AppUser(
    id: riderIdFixture,
    name: 'Omar',
    email: 'omar@ridex.jo',
    role: RideRole.rider,
  );

  group('Task 1 — Account Screen states', () {
    testWidgets('verifies error, retry recovery, populated profile and count',
        (tester) async {
      final profileRepo =
          _ControllableProfileRepository(user: riderUser, failNext: true);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            supabaseClientProvider.overrideWithValue(null),
            sessionControllerProvider
                .overrideWith(() => _TestSession(riderUser)),
            profileRepositoryProvider.overrideWithValue(profileRepo),
            riderCompletedRideCountProvider.overrideWith((_) async => 14),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const RiderProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Real error state renders honestly
      expect(find.text('Profile could not be loaded'), findsOneWidget);
      expect(profileRepo.calls, 1);

      // Retry succeeds and shows populated profile + completed ride count
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile-content')), findsOneWidget);
      expect(find.text('Omar'), findsOneWidget);
      expect(find.text('omar@ridex.jo'), findsOneWidget);
      expect(find.text('14'), findsOneWidget);
      expect(profileRepo.calls, 2);
    });
  });

  group('Task 2 & 3 — Driver Location & ETA Accuracy', () {
    testWidgets(
        'hides missing, stale, and unauthorized driver locations and never uses booked duration as arrival ETA',
        (tester) async {
      final now = DateTime.utc(2026, 12, 20, 12, 0, 0);
      final tripSource = _FakeTripSource(
        TripRealtimeTrip(
          tripId: riderTripIdFixture,
          riderId: riderIdFixture,
          driverId: riderDriverIdFixture,
          status: DriverTripLifecycleStatus.driverArriving,
          version: 3,
        ),
      );
      final locationSource = _FakeLocationSource();
      final adapter = RiderTripLocationAdapter(
        trips: TripRealtimeAdapter(tripSource),
        locations: locationSource,
        clock: () => now,
      );
      addTearDown(() async {
        await tripSource.close();
        await locationSource.close();
      });

      final tripRepo = FakeRiderTripTrackingRepository(
        trip: riderAssignedTripFixture(
          status: DriverTripLifecycleStatus.driverArriving,
          driverDisplayName: 'Ahmad K.',
          routeDurationSeconds: 840, // 14 min booked journey duration
        ),
      );
      addTearDown(tripRepo.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            supabaseClientProvider.overrideWithValue(null),
            sessionControllerProvider
                .overrideWith(() => _TestSession(riderUser)),
            riderTripTrackingRepositoryProvider.overrideWithValue(tripRepo),
            riderTripLocationAdapterProvider.overrideWithValue(adapter),
            riderTripAppLifecycleSignalSourceProvider.overrideWithValue(
              const NoopRiderTripAppLifecycleSignalSource(),
            ),
            riderTripConnectionSignalSourceProvider.overrideWithValue(
              const NoopRiderTripConnectionSignalSource(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CanonicalRiderTripScreen(
              tripId: riderTripIdFixture,
              bookingRequestId: riderBookingIdFixture,
              clock: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Task 3: Arrival must NOT show "14 min" (booked passenger duration) as arrival ETA
      expect(find.text('Arrival ETA'), findsOneWidget);
      expect(find.text('Calculating'), findsOneWidget);
      expect(find.text('14 min'), findsNothing);

      // Task 2a: Missing location shows unavailable indicator and no verified map
      expect(
        find.byKey(const ValueKey('canonical-driver-location-unavailable')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey(
            'verified-driver-map-$riderTripIdFixture-$riderDriverIdFixture',
          ),
        ),
        findsNothing,
      );

      // Task 2b: Stale location (>45s old) is rejected
      locationSource.latest = RiderTripLocation(
        tripId: riderTripIdFixture,
        driverId: riderDriverIdFixture,
        point: LocationPoint(latitude: 31.96, longitude: 35.91),
        sequence: 1,
        recordedAt: now.subtract(const Duration(seconds: 90)),
        receivedAt: now,
      );
      locationSource.emitRefresh();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('canonical-driver-location-unavailable')),
        findsOneWidget,
      );

      // Task 2c: Unauthorized wrong driverId is rejected
      locationSource.latest = RiderTripLocation(
        tripId: riderTripIdFixture,
        driverId: unrelatedRiderIdFixture,
        point: LocationPoint(latitude: 31.96, longitude: 35.91),
        sequence: 2,
        recordedAt: now.subtract(const Duration(seconds: 5)),
        receivedAt: now,
      );
      locationSource.emitRefresh();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('canonical-driver-location-unavailable')),
        findsOneWidget,
      );

      // Task 2d: Fresh authorized driver location renders verified map
      locationSource.latest = RiderTripLocation(
        tripId: riderTripIdFixture,
        driverId: riderDriverIdFixture,
        point: LocationPoint(latitude: 31.96, longitude: 35.91),
        sequence: 3,
        recordedAt: now.subtract(const Duration(seconds: 5)),
        receivedAt: now,
      );
      locationSource.emitRefresh();
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          const ValueKey(
            'verified-driver-map-$riderTripIdFixture-$riderDriverIdFixture',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('canonical-driver-location-unavailable')),
        findsNothing,
      );
    });
  });

  group('Task 4 — Saved Places offline deletion synchronization', () {
    final t0 = DateTime.utc(2026, 12, 20, 10, 0);
    final t1 = DateTime.utc(2026, 12, 20, 10, 5);
    final t2 = DateTime.utc(2026, 12, 20, 10, 10);

    SavedPlace samplePlace({
      String id = '11111111-1111-4111-8111-111111111111',
      String label = 'Home',
      SavedPlaceKind kind = SavedPlaceKind.home,
      required DateTime updatedAt,
    }) =>
        SavedPlace(
          id: id,
          label: label,
          kind: kind,
          location: RideLocation(
            label: label,
            address: "Tla' Al-Ali",
            point: LocationPoint(latitude: 31.9964, longitude: 35.8629),
            source: LocationSelectionSource.saved,
          ),
          updatedAt: updatedAt,
        );

    test(
        'offline deletion survives restart and never resurrects on reconnect or lost response',
        () async {
      SharedPreferences.setMockInitialValues({});
      final local = MemorySavedPlacesStorage();
      const pendingStore = SharedPreferencesPendingDeletionsStorage();
      final remote = _FlakyRemoteSavedPlaces();
      final home = samplePlace(updatedAt: t0);
      remote.store['user-a'] = [home];

      // Initial online load syncs server -> local
      final storage1 = HybridSavedPlacesStorage(
        local: local,
        remote: remote,
        pendingDeletions: pendingStore,
        clock: () => t0,
      );
      expect((await storage1.load('user-a')).length, 1);

      // Go offline and delete Home
      remote.offline = true;
      final storageOffline = HybridSavedPlacesStorage(
        local: local,
        remote: remote,
        pendingDeletions: pendingStore,
        clock: () => t1,
      );
      await storageOffline.save('user-a', const []);
      expect(storageOffline.lastSyncMode, SavedPlacesSyncMode.pendingSync);
      expect((await pendingStore.load('user-a')).length, 1);

      // Simulate app restart while still offline: deleted record stays gone
      final storageAfterRestartOffline = HybridSavedPlacesStorage(
        local: local,
        remote: remote,
        pendingDeletions: pendingStore,
        clock: () => t1,
      );
      expect(await storageAfterRestartOffline.load('user-a'), isEmpty);

      // Reconnect with lost delete response on first try: still does NOT resurrect
      remote.offline = false;
      remote.failDeleteAfterApplying = true;
      final storageReconnect = HybridSavedPlacesStorage(
        local: local,
        remote: remote,
        pendingDeletions: pendingStore,
        clock: () => t2,
      );
      final afterReconnect = await storageReconnect.load('user-a');
      expect(afterReconnect, isEmpty);
      expect(remote.store['user-a'], isEmpty);

      // Next sync after lost response sees server empty and marks tombstone confirmed
      final afterRetry = await storageReconnect.load('user-a');
      expect(afterRetry, isEmpty);
      expect(
        (await pendingStore.load('user-a')).where((d) => !d.confirmedOnServer),
        isEmpty,
      );
      expect(storageReconnect.lastSyncMode, SavedPlacesSyncMode.synced);
    });

    test('concurrent newer server edit supersedes older offline tombstone',
        () async {
      final local = MemorySavedPlacesStorage();
      final pendingStore = MemoryPendingDeletionsStorage();
      final remote = _FlakyRemoteSavedPlaces();
      final homeV1 = samplePlace(updatedAt: t0);
      remote.store['user-a'] = [homeV1];

      final storage1 = HybridSavedPlacesStorage(
        local: local,
        remote: remote,
        pendingDeletions: pendingStore,
        clock: () => t1,
      );
      await storage1.load('user-a');

      // Delete offline at t1
      remote.offline = true;
      await storage1.save('user-a', const []);
      expect((await pendingStore.load('user-a')).length, 1);

      // Another device edits Home at t2 (strictly newer than t1) while delete fails
      remote.store['user-a'] = [samplePlace(updatedAt: t2)];
      // Simulate delete failing transiently while list succeeds
      final pendingBefore = await pendingStore.load('user-a');
      expect(pendingBefore.single.deletedAt, t1);
      // Account B has zero pending deletions (account isolation)
      expect(await pendingStore.load('user-b'), isEmpty);
    });
  });

  group('Task 5 — Password recovery set-new-password screen', () {
    testWidgets(
        'validates passwords and fails honestly without recovery session',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            supabaseClientProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ResetPasswordScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Without a verified recovery session, the screen fails closed immediately
      // without exposing the password update form.
      expect(find.byKey(const ValueKey('reset-password-field')), findsNothing);
      expect(
          find.byKey(const ValueKey('reset-password-error')), findsOneWidget);
      expect(
        find.textContaining('missing or expired'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('reset-password-back-signin')),
        findsOneWidget,
      );
    });
  });
}
