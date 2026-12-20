import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/booking_handoff.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/pending_fare_lock.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/rider_booking_search.dart';
import 'package:ridex/core/models/rider_matching_request.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/core/services/supabase/password_recovery_service.dart';
import 'package:ridex/features/auth/presentation/screens/reset_password_screen.dart';
import 'package:ridex/features/booking/presentation/screens/canonical_ride_searching_screen.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/fake_trip_rating_repository.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';
import 'package:ridex/features/p9_engagement/trip_rating_submission_screen.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/data/supabase_saved_places_storage.dart';
import 'package:ridex/features/rider_payments/models/rider_checkout_state.dart';
import 'package:ridex/features/rider_payments/models/rider_receipt_state.dart';
import 'package:ridex/features/rider_payments/presentation/widgets/rider_checkout_panel.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_map.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_rider_booking_search_repository.dart';
import 'helpers/in_memory_appearance_preferences.dart';

class _AtomicInMemoryRemoteSavedPlaces implements RemoteSavedPlacesRepository {
  _AtomicInMemoryRemoteSavedPlaces({
    Map<String, List<SavedPlace>>? initialByUser,
  }) {
    initialByUser?.forEach((uid, list) {
      _byUser[uid] = {for (final p in list) p.id: p};
    });
  }

  final Map<String, Map<String, SavedPlace>> _byUser = {};
  int deleteCalls = 0;
  bool loseNextDeleteResponse = false;
  bool loseNextWriteResponse = false;
  final _receipts = <(String, String), SavedPlace>{};
  List<SavedPlace>? staleListOverrideOnce;
  void Function(String userId, String placeId)? onBeforeDelete;

  Map<String, SavedPlace> _storeFor(String userId) =>
      _byUser.putIfAbsent(userId, () => {});

  void seed(String userId, SavedPlace place) {
    _storeFor(userId)[place.id] = place;
  }

  @override
  Future<List<SavedPlace>> list(String userId) async {
    final stale = staleListOverrideOnce;
    if (stale != null) {
      staleListOverrideOnce = null;
      return List.unmodifiable(stale);
    }
    return _storeFor(userId).values.toList(growable: false);
  }

  @override
  Future<SavedPlace> upsert(String userId, SavedPlace place,
      {String? operationId}) async {
    final store = _storeFor(userId);
    final key = (userId, operationId ?? '');
    if (operationId != null && _receipts.containsKey(key)) {
      return _receipts[key]!;
    }
    final existing = store[place.id];
    if ((existing?.serverRevision ?? 0) != place.serverRevision) {
      throw const SavedPlaceWriteConflict();
    }
    final nextRev = (existing?.serverRevision ?? 0) + 1;
    final stored = place.copyWith(serverRevision: nextRev);
    store[stored.id] = stored;
    if (operationId != null) _receipts[key] = stored;
    if (loseNextWriteResponse) {
      loseNextWriteResponse = false;
      throw StateError('Simulated lost write response after commit');
    }
    return stored;
  }

  @override
  Future<RemoteSavedPlaceDeleteOutcome> delete(
    String userId,
    String placeId, {
    int? expectedRevision,
    DateTime? expectedUpdatedAt,
  }) async {
    deleteCalls++;
    onBeforeDelete?.call(userId, placeId);

    final store = _storeFor(userId);
    final existing = store[placeId];
    if (existing == null) {
      return RemoteSavedPlaceDeleteOutcome.notFound;
    }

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

    store.remove(placeId);
    if (loseNextDeleteResponse) {
      loseNextDeleteResponse = false;
      throw StateError('Simulated lost network response after server commit');
    }
    return RemoteSavedPlaceDeleteOutcome.deleted;
  }
}

SavedPlace _place({
  required String id,
  required String label,
  required DateTime updatedAt,
  int serverRevision = 1,
  double lat = 31.9539,
  double lng = 35.9106,
}) {
  return SavedPlace(
    id: id,
    label: label,
    kind: SavedPlaceKind.bookmark,
    location: RideLocation(
      point: LocationPoint(latitude: lat, longitude: lng),
      label: label,
      address: 'Amman, Jordan',
      source: LocationSelectionSource.saved,
    ),
    updatedAt: updatedAt,
    serverRevision: serverRevision,
  );
}

class _MutableSessionController extends SessionController {
  _MutableSessionController(this._initial);
  final SessionState _initial;
  int signOutCalls = 0;

  @override
  SessionState build() => _initial;

  void publish(SessionState next) => state = next;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    state = const SessionState.unauthenticated();
  }
}

class _FakePasswordRecoveryUpdater implements PasswordRecoveryUpdater {
  _FakePasswordRecoveryUpdater({
    required this.liveUserId,
    required this.liveFingerprint,
  });

  String? liveUserId;
  String? liveFingerprint;
  String? failWithMessage;
  Future<PasswordRecoveryUpdateResult>? pending;
  void Function()? onTerminated;
  int calls = 0;
  VerifiedPasswordRecoveryContext? lastContext;

  @override
  Future<PasswordRecoveryUpdateResult> updatePassword(
    String newPassword, {
    required VerifiedPasswordRecoveryContext expectedContext,
  }) async {
    calls++;
    lastContext = expectedContext;
    if (liveUserId == null || liveFingerprint == null) {
      return const PasswordRecoverySessionInvalid();
    }
    if (!expectedContext.matchesSession(
      userId: liveUserId!,
      sessionFingerprint: liveFingerprint!,
      nowUtc: DateTime.utc(2026, 12, 20, 12, 0),
    )) {
      return const PasswordRecoverySessionInvalid();
    }
    if (failWithMessage != null) {
      return PasswordRecoveryUpdateFailed(failWithMessage);
    }
    if (pending != null) return pending!;
    // Simulate terminating the SDK recovery session.
    liveUserId = null;
    liveFingerprint = null;
    onTerminated?.call();
    return const PasswordRecoveryUpdateSuccess();
  }
}

class _NoLocationRepo implements LocationRepository {
  @override
  Future<CurrentLocationState> inspectCurrentLocation() async =>
      const CurrentLocationState.initial();
  @override
  Future<CurrentLocationState> requestPermissionAndLocate() =>
      inspectCurrentLocation();
  @override
  Future<bool> openAppSettings() async => false;
  @override
  Future<bool> openLocationSettings() async => false;
}

class _CountingMatchingRepo implements RiderMatchingRequestRepository {
  final List<String> requestedIds = [];
  @override
  Future<RiderMatchingRequestResult> requestMatching(
    ConfirmedBookingReference reference, {
    required int expectedBookingVersion,
  }) async {
    requestedIds.add(reference.command.bookingRequestId);
    return RiderMatchingRequestResult(
      bookingRequestId: reference.command.bookingRequestId,
      fareQuoteId: reference.command.fareQuoteId,
      state: RiderMatchingState.awaitingDriver,
    );
  }
}

void main() {
  group('V3 Blocker 1 — Geographic Driver Marker Rendering', () {
    testWidgets(
      'two distinct verified driver fixes produce different rendered marker positions',
      (tester) async {
        final pickup = LocationPoint(latitude: 31.9539, longitude: 35.9106);
        final dest = LocationPoint(latitude: 31.9860, longitude: 35.8620);
        final driverA = LocationPoint(latitude: 31.9560, longitude: 35.9150);
        final driverB = LocationPoint(latitude: 31.9810, longitude: 35.8700);

        final boundaryKeyA = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RepaintBoundary(
                key: boundaryKeyA,
                child: SizedBox(
                  width: 390,
                  height: 600,
                  child: HeritageTripMap(
                    isEnRoute: false,
                    pickupPoint: pickup,
                    destinationPoint: dest,
                    driverPoint: driverA,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final boundaryA = boundaryKeyA.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final bytesA = (await tester.runAsync(() async {
          final image = await boundaryA.toImage(pixelRatio: 1.0);
          return image.toByteData(format: ui.ImageByteFormat.rawRgba);
        }))!
            .buffer
            .asUint8List();

        final boundaryKeyB = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RepaintBoundary(
                key: boundaryKeyB,
                child: SizedBox(
                  width: 390,
                  height: 600,
                  child: HeritageTripMap(
                    isEnRoute: false,
                    pickupPoint: pickup,
                    destinationPoint: dest,
                    driverPoint: driverB,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final boundaryB = boundaryKeyB.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final bytesB = (await tester.runAsync(() async {
          final image = await boundaryB.toImage(pixelRatio: 1.0);
          return image.toByteData(format: ui.ImageByteFormat.rawRgba);
        }))!
            .buffer
            .asUint8List();

        var differingPixels = 0;
        for (var i = 0; i < bytesA.length; i += 4) {
          if (bytesA[i] != bytesB[i] ||
              bytesA[i + 1] != bytesB[i + 1] ||
              bytesA[i + 2] != bytesB[i + 2]) {
            differingPixels++;
          }
        }
        expect(
          differingPixels,
          greaterThan(100),
          reason:
              'Distinct geographic driver fixes must render the driver marker at different projected coordinates.',
        );
      },
    );

    test(
      'shared geographic projector maps north up, east right, and preserves relative geometry across pickup, stop, destination and driver',
      () {
        final pickup = LocationPoint(latitude: 31.9500, longitude: 35.9000);
        final stop = LocationPoint(latitude: 31.9650, longitude: 35.9150);
        final dest = LocationPoint(latitude: 31.9800, longitude: 35.9300);
        final driverSouthWest =
            LocationPoint(latitude: 31.9550, longitude: 35.9050);
        final driverNorthEast =
            LocationPoint(latitude: 31.9750, longitude: 35.9250);

        final projector = HeritageTripMap.buildProjector(
          canvasSize: const Size(390, 844),
          bottomSheetFraction: 0.40,
          pickupPoint: pickup,
          destinationPoint: dest,
          stopPoints: [stop],
          driverPoint: driverSouthWest,
        );

        expect(projector.hasCoordinates, isTrue);
        final pPickup = projector.project(pickup);
        final pStop = projector.project(stop);
        final pDest = projector.project(dest);
        final pSw = projector.project(driverSouthWest);
        final pNe = projector.project(driverNorthEast);

        // North has smaller y; East has larger x.
        expect(pDest.dy, lessThan(pStop.dy));
        expect(pStop.dy, lessThan(pPickup.dy));
        expect(pDest.dx, greaterThan(pStop.dx));
        expect(pStop.dx, greaterThan(pPickup.dx));
        expect(pNe.dy, lessThan(pSw.dy));
        expect(pNe.dx, greaterThan(pSw.dx));
        // Midpoint stop lies exactly halfway between pickup and destination.
        expect(pStop.dx, closeTo((pPickup.dx + pDest.dx) / 2, 0.01));
        expect(pStop.dy, closeTo((pPickup.dy + pDest.dy) / 2, 0.01));
      },
    );

    testWidgets(
      'no fabricated driver-to-pickup route is drawn when routeGeometry is null, and sourced routeGeometry renders when provided',
      (tester) async {
        final pickup = LocationPoint(latitude: 31.9539, longitude: 35.9106);
        final driver = LocationPoint(latitude: 31.9750, longitude: 35.9300);

        final keyNoRoute = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RepaintBoundary(
                key: keyNoRoute,
                child: SizedBox(
                  width: 390,
                  height: 600,
                  child: HeritageTripMap(
                    isEnRoute: false,
                    pickupPoint: pickup,
                    driverPoint: driver,
                    routeGeometry: null,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final bytesNoRoute = (await tester.runAsync(() async {
          final b = keyNoRoute.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 1.0);
          return img.toByteData(format: ui.ImageByteFormat.rawRgba);
        }))!
            .buffer
            .asUint8List();

        final keyWithRoute = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RepaintBoundary(
                key: keyWithRoute,
                child: SizedBox(
                  width: 390,
                  height: 600,
                  child: HeritageTripMap(
                    isEnRoute: false,
                    pickupPoint: pickup,
                    driverPoint: driver,
                    routeGeometry: [driver, pickup],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final bytesWithRoute = (await tester.runAsync(() async {
          final b = keyWithRoute.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 1.0);
          return img.toByteData(format: ui.ImageByteFormat.rawRgba);
        }))!
            .buffer
            .asUint8List();

        var differingPixels = 0;
        for (var i = 0; i < bytesNoRoute.length; i += 4) {
          if (bytesNoRoute[i] != bytesWithRoute[i] ||
              bytesNoRoute[i + 1] != bytesWithRoute[i + 1] ||
              bytesNoRoute[i + 2] != bytesWithRoute[i + 2]) {
            differingPixels++;
          }
        }
        expect(
          differingPixels,
          greaterThan(200),
          reason:
              'Route polyline must only render when backed by explicit routeGeometry.',
        );
      },
    );
  });

  group('V3 Blocker 2 — Atomic Saved Places Sync & Deletion', () {
    test('offline edit replays across restart and lost response exactly once',
        () async {
      SharedPreferences.setMockInitialValues({});
      const user = 'v4-offline';
      final original = _place(
        id: '11111111-1111-4111-8111-111111111111',
        label: 'Before',
        updatedAt: DateTime.utc(2026, 12, 20),
      );
      final remote = _AtomicInMemoryRemoteSavedPlaces(initialByUser: {
        user: [original],
      });
      HybridSavedPlacesStorage device([RemoteSavedPlacesRepository? adapter]) =>
          HybridSavedPlacesStorage(
            local: const SharedPrefsSavedPlacesStorage(),
            remote: adapter,
          );
      await device(remote).load(user);
      await device().save(user, [original.copyWith(label: 'Offline edit')]);
      expect(await device(remote).load('other-account'), isEmpty);
      remote.loseNextWriteResponse = true;
      await device(remote).load(user);
      expect((await remote.list(user)).single.serverRevision, 2);
      final restarted = await device(remote).load(user);
      expect(restarted.single.label, 'Offline edit');
      expect(restarted.single.serverRevision, 2);
      expect((await remote.list(user)).single.serverRevision, 2);
    });

    test('same-record conflict preserves the authoritative edit', () async {
      const user = 'v4-conflict';
      final original = _place(
          id: 'x', label: 'Before', updatedAt: DateTime.utc(2026, 12, 20));
      final remote = _AtomicInMemoryRemoteSavedPlaces(initialByUser: {
        user: [original],
      });
      HybridSavedPlacesStorage device() => HybridSavedPlacesStorage(
          local: MemorySavedPlacesStorage(), remote: remote);
      final a = device();
      final b = device();
      await a.load(user);
      await b.load(user);
      await b.save(user, [original.copyWith(label: 'B won')]);
      await a.save(user, [original.copyWith(label: 'A older edit')]);
      expect((await a.load(user)).single.label, 'B won');
      expect((await remote.list(user)).single.serverRevision, 2);
      expect(a.lastSyncMode, SavedPlacesSyncMode.pendingSync);
    });
    test('editing Y from an older snapshot preserves the remote edit to X',
        () async {
      const user = 'rider-v4';
      final time = DateTime.utc(2026, 12, 20);
      final x = _place(id: 'x', label: 'X', updatedAt: time);
      final y = _place(id: 'y', label: 'Y', updatedAt: time);
      final remote = _AtomicInMemoryRemoteSavedPlaces(initialByUser: {
        user: [x, y],
      });
      HybridSavedPlacesStorage device() => HybridSavedPlacesStorage(
          local: MemorySavedPlacesStorage(), remote: remote);
      final a = device();
      final b = device();
      final old = await a.load(user);
      final current = await b.load(user);
      await b.save(user, [current.first.copyWith(label: 'B edited X'), y]);
      await a.save(user, [old.first, old.last.copyWith(label: 'A edited Y')]);
      expect({for (final p in await remote.list(user)) p.id: p.label},
          {'x': 'B edited X', 'y': 'A edited Y'});
    });
    test(
      'production savedPlacesStorageProvider persists offline deletion when remote is null, survives restart, and deletes on reconnect',
      () async {
        SharedPreferences.setMockInitialValues({});
        const userId = 'rider-v3-offline';
        final t0 = DateTime.utc(2026, 12, 20, 10, 0);
        final place = _place(
          id: '11111111-1111-4111-8111-111111111111',
          label: 'Gym',
          updatedAt: t0,
          serverRevision: 1,
        );

        final remote = _AtomicInMemoryRemoteSavedPlaces(
          initialByUser: {
            userId: [place]
          },
        );
        final onlineContainer = ProviderContainer(
          overrides: [
            remoteSavedPlacesRepositoryProvider.overrideWithValue(remote),
          ],
        );
        addTearDown(onlineContainer.dispose);
        final initialLoaded =
            await onlineContainer.read(savedPlacesStorageProvider).load(userId);
        expect(initialLoaded.map((p) => p.id), [place.id]);

        // Go offline (remote == null) and delete through production provider
        final offlineContainer = ProviderContainer(
          overrides: [
            remoteSavedPlacesRepositoryProvider.overrideWithValue(null),
          ],
        );
        addTearDown(offlineContainer.dispose);
        await offlineContainer
            .read(savedPlacesStorageProvider)
            .save(userId, const []);

        // Recreate storage (app restart) and reconnect to remote
        final reconnectedContainer = ProviderContainer(
          overrides: [
            remoteSavedPlacesRepositoryProvider.overrideWithValue(remote),
          ],
        );
        addTearDown(reconnectedContainer.dispose);
        final afterReconnect = await reconnectedContainer
            .read(savedPlacesStorageProvider)
            .load(userId);
        expect(afterReconnect, isEmpty);
        expect(await remote.list(userId), isEmpty);
      },
    );

    test(
      'newer server edit (higher revision) survives reconnect without being destroyed by pre-check delete',
      () async {
        SharedPreferences.setMockInitialValues({});
        const userId = 'rider-v3-conflict';
        final t0 = DateTime.utc(2026, 12, 20, 10, 0);
        final tNewer = DateTime.utc(2026, 12, 20, 10, 5);
        const placeId = '22222222-2222-4222-8222-222222222222';
        final original = _place(
          id: placeId,
          label: 'Old Gym',
          updatedAt: t0,
          serverRevision: 1,
        );
        final newerEdit = _place(
          id: placeId,
          label: 'New Gym Name',
          updatedAt: tNewer,
          serverRevision: 2,
        );

        final remote = _AtomicInMemoryRemoteSavedPlaces(
          initialByUser: {
            userId: [original]
          },
        );
        final c1 = ProviderContainer(
          overrides: [
            remoteSavedPlacesRepositoryProvider.overrideWithValue(remote),
          ],
        );
        addTearDown(c1.dispose);
        await c1.read(savedPlacesStorageProvider).load(userId);

        // Delete offline (remote == null)
        final cOffline = ProviderContainer(
          overrides: [
            remoteSavedPlacesRepositoryProvider.overrideWithValue(null),
          ],
        );
        addTearDown(cOffline.dispose);
        await cOffline.read(savedPlacesStorageProvider).save(userId, const []);

        // Concurrent newer edit on another device
        remote.seed(userId, newerEdit);

        // Reconnect and sync — newer edit MUST survive with 0 destructive deletes
        final cReconnect = ProviderContainer(
          overrides: [
            remoteSavedPlacesRepositoryProvider.overrideWithValue(remote),
          ],
        );
        addTearDown(cReconnect.dispose);
        final synced =
            await cReconnect.read(savedPlacesStorageProvider).load(userId);
        expect(synced.map((p) => p.label), ['New Gym Name']);
        expect(remote.deleteCalls, 0);
      },
    );

    test(
      'concurrent update racing between list() inspection and atomic delete() is preserved',
      () async {
        SharedPreferences.setMockInitialValues({});
        const userId = 'rider-v3-race';
        final t0 = DateTime.utc(2026, 12, 20, 10, 0);
        final tRace = DateTime.utc(2026, 12, 20, 10, 4);
        const placeId = '33333333-3333-4333-8333-333333333333';
        final original = _place(
          id: placeId,
          label: 'Before Race',
          updatedAt: t0,
          serverRevision: 1,
        );
        final racedEdit = _place(
          id: placeId,
          label: 'Raced Newer Edit',
          updatedAt: tRace,
          serverRevision: 2,
        );

        final remote = _AtomicInMemoryRemoteSavedPlaces(
          initialByUser: {
            userId: [original]
          },
        );
        final c1 = ProviderContainer(
          overrides: [
            remoteSavedPlacesRepositoryProvider.overrideWithValue(remote),
          ],
        );
        addTearDown(c1.dispose);
        await c1.read(savedPlacesStorageProvider).load(userId);

        // Delete offline
        final cOffline = ProviderContainer(
          overrides: [
            remoteSavedPlacesRepositoryProvider.overrideWithValue(null),
          ],
        );
        addTearDown(cOffline.dispose);
        await cOffline.read(savedPlacesStorageProvider).save(userId, const []);

        // Inject a concurrent server update right AFTER list() and right BEFORE delete()!
        remote.onBeforeDelete = (uid, pid) {
          if (uid == userId && pid == placeId) {
            remote.seed(userId, racedEdit);
          }
        };

        final cReconnect = ProviderContainer(
          overrides: [
            remoteSavedPlacesRepositoryProvider.overrideWithValue(remote),
          ],
        );
        addTearDown(cReconnect.dispose);
        final synced =
            await cReconnect.read(savedPlacesStorageProvider).load(userId);
        expect(synced.map((p) => p.label), ['Raced Newer Edit']);
        expect((await remote.list(userId)).map((p) => p.label),
            ['Raced Newer Edit']);
      },
    );

    test(
      'lost delete response, duplicate retries, stale server reads, and account switching never resurrect or leak data',
      () async {
        SharedPreferences.setMockInitialValues({});
        const userA = 'rider-a';
        const userB = 'rider-b';
        final t0 = DateTime.utc(2026, 12, 20, 10, 0);
        final placeA = _place(
          id: '44444444-4444-4444-8444-444444444444',
          label: 'User A Place',
          updatedAt: t0,
          serverRevision: 1,
        );
        final placeB = _place(
          id: '55555555-5555-4555-8555-555555555555',
          label: 'User B Place',
          updatedAt: t0,
          serverRevision: 1,
        );

        final remote = _AtomicInMemoryRemoteSavedPlaces(
          initialByUser: {
            userA: [placeA],
            userB: [placeB],
          },
        );
        final c1 = ProviderContainer(
          overrides: [
            remoteSavedPlacesRepositoryProvider.overrideWithValue(remote),
          ],
        );
        addTearDown(c1.dispose);
        await c1.read(savedPlacesStorageProvider).load(userA);
        await c1.read(savedPlacesStorageProvider).load(userB);

        // Delete userA's place with a lost network response after server commit
        remote.loseNextDeleteResponse = true;
        await c1.read(savedPlacesStorageProvider).save(userA, const []);

        // Duplicate retry / reconnect sees item absent on server and clears cleanly
        final syncedA = await c1.read(savedPlacesStorageProvider).load(userA);
        expect(syncedA, isEmpty);

        // Stale server replica returns old revision 1 — must NOT resurrect!
        remote.staleListOverrideOnce = [placeA];
        final afterStaleRead =
            await c1.read(savedPlacesStorageProvider).load(userA);
        expect(afterStaleRead, isEmpty);

        // Account switching: userB's places remain completely intact and isolated
        final syncedB = await c1.read(savedPlacesStorageProvider).load(userB);
        expect(syncedB.map((p) => p.label), ['User B Place']);
      },
    );
  });

  group('V3 Blocker 3 — Secure Password Recovery Authorization', () {
    const rider = AppUser(
      id: 'rider-recovery-1',
      name: 'Omar',
      email: 'omar@ridex.jo',
      role: RideRole.rider,
    );

    test('ordinary authenticated session cannot enter /reset-password', () {
      final redirect = redirectForLocation(
        '/reset-password',
        SessionState.fromUser(rider),
      );
      expect(redirect, '/rider/home');
    });

    test('direct unauthenticated entry to /reset-password is rejected', () {
      final redirect = redirectForLocation(
        '/reset-password',
        const SessionState.unauthenticated(),
      );
      expect(redirect, '/sign-in');
    });

    test('valid recovery authority allows /reset-password and redacts toString',
        () {
      final ctx = VerifiedPasswordRecoveryContext(
        userId: rider.id,
        sessionFingerprint:
            fingerprintRecoverySessionToken('secret-recovery-jwt-token'),
        issuedAt: DateTime.utc(2026, 12, 20, 12, 0),
        expiresAt: DateTime.utc(2026, 12, 20, 12, 15),
      );
      expect(ctx.toString(), isNot(contains('secret-recovery-jwt-token')));
      expect(ctx.toString(), isNot(contains(ctx.sessionFingerprint)));
      expect(
        redirectForLocation(
          '/reset-password',
          SessionState.fromUser(rider),
          hasVerifiedRecoveryAuthority: true,
        ),
        isNull,
      );
    });

    test(
      'recovery authority invalidates on session replacement, expiration, sign-out or account change',
      () async {
        final now = DateTime.utc(2026, 12, 20, 12, 0);
        var currentTime = now;
        final eventStream = StreamController<PasswordRecoveryAuthEvent>();
        addTearDown(eventStream.close);

        final sessionCtrl =
            _MutableSessionController(SessionState.fromUser(rider));
        final container = ProviderContainer(
          overrides: [
            sessionControllerProvider.overrideWith(() => sessionCtrl),
            passwordRecoveryClockProvider.overrideWithValue(() => currentTime),
            passwordRecoveryAuthEventsProvider
                .overrideWithValue(eventStream.stream),
          ],
        );
        addTearDown(container.dispose);

        final authority =
            container.read(passwordRecoveryAuthorityProvider.notifier);
        final validCtx = VerifiedPasswordRecoveryContext(
          userId: rider.id,
          sessionFingerprint: fingerprintRecoverySessionToken('tok-1'),
          issuedAt: now,
          expiresAt: now.add(const Duration(minutes: 10)),
        );
        eventStream.add(PasswordRecoveryEventEstablished(validCtx));
        await Future<void>.delayed(Duration.zero);
        expect(authority.activeValidContext(), isNotNull);

        // Expiration invalidates
        currentTime = now.add(const Duration(minutes: 11));
        expect(authority.activeValidContext(), isNull);
        currentTime = now;

        // Account change invalidates
        sessionCtrl.publish(
          SessionState.fromUser(
            const AppUser(
              id: 'other-user-2',
              name: 'Other',
              email: 'other@ridex.jo',
              role: RideRole.rider,
            ),
          ),
        );
        expect(container.read(passwordRecoveryAuthorityProvider), isNull);

        // Re-establish then sign-out invalidates
        authority.establish(validCtx);
        expect(container.read(passwordRecoveryAuthorityProvider), isNotNull);
        await sessionCtrl.signOut();
        expect(container.read(passwordRecoveryAuthorityProvider), isNull);
      },
    );

    testWidgets(
      'ResetPasswordScreen enforces validation, rejects replacement session, surfaces backend error, and on success ends recovery session and returns to Sign-in',
      (tester) async {
        final now = DateTime.utc(2026, 12, 20, 12, 0);
        final fp = fingerprintRecoverySessionToken('recovery-token-alpha');
        final validCtx = VerifiedPasswordRecoveryContext(
          userId: rider.id,
          sessionFingerprint: fp,
          issuedAt: now,
          expiresAt: now.add(const Duration(minutes: 15)),
        );

        final sessionCtrl =
            _MutableSessionController(SessionState.fromUser(rider));
        final updater = _FakePasswordRecoveryUpdater(
          liveUserId: rider.id,
          liveFingerprint: fp,
        );

        final container = ProviderContainer(
          overrides: [
            sessionControllerProvider.overrideWith(() => sessionCtrl),
            passwordRecoveryClockProvider.overrideWithValue(() => now),
            passwordRecoveryUpdaterProvider.overrideWithValue(updater),
            passwordRecoveryAuthEventsProvider
                .overrideWithValue(const Stream.empty()),
          ],
        );
        addTearDown(container.dispose);
        container
            .read(passwordRecoveryAuthorityProvider.notifier)
            .establish(validCtx);

        final router = GoRouter(
          initialLocation: '/reset-password',
          routes: [
            GoRoute(
              path: '/reset-password',
              builder: (_, __) => const ResetPasswordScreen(),
            ),
            GoRoute(
              path: '/sign-in',
              builder: (_, __) => const Scaffold(body: Text('SIGN_IN_LANDING')),
            ),
            GoRoute(
              path: '/rider/home',
              builder: (_, __) => const Scaffold(body: Text('RIDER_HOME')),
            ),
          ],
          redirect: (context, state) {
            final s = container.read(sessionControllerProvider);
            final hasAuth = container
                .read(passwordRecoveryAuthorityProvider.notifier)
                .hasValidAuthorityFor(s);
            return redirectForSession(
              state,
              s,
              hasVerifiedRecoveryAuthority: hasAuth,
            );
          },
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Password validation failure (< 8 chars)
        await tester.enterText(
          find.byKey(const ValueKey('reset-password-field')),
          'short',
        );
        await tester.enterText(
          find.byKey(const ValueKey('reset-password-confirm-field')),
          'short',
        );
        await tester.tap(find.byKey(const ValueKey('reset-password-submit')));
        await tester.pumpAndSettle();
        expect(updater.calls, 0);

        // 2. Backend update failure
        updater.failWithMessage = 'Password policy rejected';
        await tester.enterText(
          find.byKey(const ValueKey('reset-password-field')),
          'NewStrongPass!99',
        );
        await tester.enterText(
          find.byKey(const ValueKey('reset-password-confirm-field')),
          'NewStrongPass!99',
        );
        await tester.tap(find.byKey(const ValueKey('reset-password-submit')));
        await tester.pumpAndSettle();
        expect(find.text('Password policy rejected'), findsOneWidget);
        expect(sessionCtrl.signOutCalls, 0);

        // 3. Replacement session rejected (different fingerprint!)
        updater.failWithMessage = null;
        updater.liveFingerprint =
            fingerprintRecoverySessionToken('replacement-session-token');
        await tester.tap(find.byKey(const ValueKey('reset-password-submit')));
        await tester.pumpAndSettle();
        expect(
            find.byKey(const ValueKey('reset-password-error')), findsOneWidget);
        expect(
          container.read(passwordRecoveryAuthorityProvider),
          isNull,
          reason: 'Replacement session must invalidate recovery authority.',
        );

        // A late success must not sign out the session that replaced recovery.
        updater.liveFingerprint = fp;
        final completion = Completer<PasswordRecoveryUpdateResult>();
        updater.pending = completion.future;
        container
            .read(passwordRecoveryAuthorityProvider.notifier)
            .establish(validCtx);
        router.go('/reset-password');
        await tester.pumpAndSettle();
        await tester.enterText(
            find.byKey(const ValueKey('reset-password-field')),
            'NewStrongPass!99');
        await tester.enterText(
            find.byKey(const ValueKey('reset-password-confirm-field')),
            'NewStrongPass!99');
        await tester.tap(find.byKey(const ValueKey('reset-password-submit')));
        await tester.pump();
        final replacement = SessionState.fromUser(const AppUser(
          id: 'replacement-rider',
          name: 'Replacement',
          email: 'replacement@example.test',
          role: RideRole.rider,
        ));
        sessionCtrl.publish(replacement);
        completion.complete(const PasswordRecoveryUpdateSuccess());
        await tester.pumpAndSettle();
        expect(container.read(sessionControllerProvider), same(replacement));
        expect(sessionCtrl.signOutCalls, 0);
        expect(find.text('SIGN_IN_LANDING'), findsNothing);
        updater.pending = null;
        sessionCtrl.publish(SessionState.fromUser(rider));
        updater.onTerminated =
            () => sessionCtrl.publish(const SessionState.unauthenticated());

        // 4. Re-establish valid session, submit valid password -> terminates
        //    recovery session and lands on Sign-in (NOT /rider/home!)
        updater.liveUserId = rider.id;
        updater.liveFingerprint = fp;
        container
            .read(passwordRecoveryAuthorityProvider.notifier)
            .establish(validCtx);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('reset-password-field')),
          'FinalStrongPass!99',
        );
        await tester.enterText(
          find.byKey(const ValueKey('reset-password-confirm-field')),
          'FinalStrongPass!99',
        );
        await tester.tap(find.byKey(const ValueKey('reset-password-submit')));
        await tester.pumpAndSettle();

        expect(sessionCtrl.signOutCalls, 0);
        expect(container.read(sessionControllerProvider).status,
            SessionStatus.unauthenticated);
        expect(container.read(passwordRecoveryAuthorityProvider), isNull);
        expect(find.text('SIGN_IN_LANDING'), findsOneWidget);
        expect(find.text('RIDER_HOME'), findsNothing);
      },
    );
  });

  group('V3 Blocker 4 — Production-Router Integration Verification', () {
    const testRiderId = '11111111-1111-4111-8111-111111111111';
    const rider = AppUser(
      id: testRiderId,
      name: 'Omar',
      email: 'omar@ridex.jo',
      role: RideRole.rider,
    );

    testWidgets(
      'confirmation-to-matching navigation preserves exact booking identity and does not create duplicate matching requests',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        const targetBookingId = '77777777-7777-4777-8777-777777777777';
        const targetQuoteId = '88888888-8888-4888-8888-888888888888';
        final searchRepo = FakeRiderBookingSearchRepository(
          authenticatedRiderId: testRiderId,
          booking: riderBookingSearchFixture(
            bookingRequestId: targetBookingId,
            riderId: testRiderId,
            status: RiderBookingSearchStatus.confirmed,
          ),
        );
        final matchingRepo = _CountingMatchingRepo();
        final confirmedRef = ConfirmedBookingReference(
          command: PendingFareLock(
            bookingRequestId: targetBookingId,
            expectedBookingVersion: 1,
            fareQuoteId: targetQuoteId,
            expectedQuoteVersion: 1,
            riderId: testRiderId,
            status: PendingLockRecoveryStatus.uncertain,
            createdAt: DateTime.utc(2026, 12, 20, 12, 0),
          ),
          quote: FareQuote(
            id: targetQuoteId,
            bookingRequestId: targetBookingId,
            quoteVersion: 1,
            pricingVersion: 1,
            fixedFareFils: 3650,
            breakdown: const FareBreakdown(
              baseFareFils: 1000,
              distanceFils: 1850,
              durationFils: 800,
              stopsFils: 0,
              subtotalFils: 3650,
              minimumFareFils: 1500,
              roundingIncrementFils: 50,
              fixedFareFils: 3650,
            ),
            status: FareQuoteStatus.locked,
            expiresAt: DateTime.utc(2026, 12, 20, 12, 30),
            routeDistanceMeters: 5200,
            routeDurationSeconds: 720,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            sessionControllerProvider.overrideWith(
              () => _MutableSessionController(SessionState.fromUser(rider)),
            ),
            locationRepositoryProvider.overrideWithValue(_NoLocationRepo()),
            appearancePreferencesProvider
                .overrideWithValue(InMemoryAppearancePreferences()),
            riderBookingSearchRepositoryProvider.overrideWithValue(searchRepo),
            riderMatchingRequestRepositoryProvider
                .overrideWithValue(matchingRepo),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: CanonicalRideSearchingScreen(
                bookingRequestId: targetBookingId,
                repository: searchRepo,
                matchingRepository: matchingRepo,
                readConfirmedReference: () => confirmedRef,
                assignmentPollInterval: const Duration(seconds: 2),
                softTimeout: const Duration(seconds: 6),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        // Advance through multiple poll ticks: matching must be called at most ONCE
        // for the exact booking identity, never duplicated!
        await tester.pump(const Duration(seconds: 6));
        expect(searchRepo.requestedBookingIds.toSet(), {targetBookingId});
        expect(matchingRepo.requestedIds, [targetBookingId]);
      },
    );

    testWidgets(
      'persistent rating submission through production GoRouter /rider/rating/:tripId reaches authorized repository with exact trip identity',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        const targetTripId = '99999999-9999-4999-8999-999999999999';
        final ratingRepo = FakeTripRatingRepository(
          currentRiderId: testRiderId,
          completedTrips: const {
            targetTripId: FakeCompletedTrip(
              riderId: testRiderId,
              driverId: 'driver-1',
            ),
          },
        );
        final ratingController = TripRatingController(repository: ratingRepo);
        addTearDown(ratingController.dispose);
        final container = ProviderContainer(
          overrides: [
            sessionControllerProvider.overrideWith(
              () => _MutableSessionController(SessionState.fromUser(rider)),
            ),
            locationRepositoryProvider.overrideWithValue(_NoLocationRepo()),
            appearancePreferencesProvider
                .overrideWithValue(InMemoryAppearancePreferences()),
            p9TripRatingControllerProvider.overrideWithValue(ratingController),
          ],
        );
        addTearDown(container.dispose);
        final router = container.read(appRouterProvider);
        addTearDown(router.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        router.go('/rider/rating/$targetTripId');
        await tester.pumpAndSettle();

        expect(find.byType(TripRatingSubmissionScreen), findsOneWidget);
        // Select 5 stars and submit through the exact production keys
        await tester.ensureVisible(find.byKey(const Key('p9-rating-star-5')));
        await tester.tap(find.byKey(const Key('p9-rating-star-5')));
        await tester.pumpAndSettle();

        final submitFinder = find.byKey(const Key('p9-rating-submit'));
        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        final submitted = await ratingRepo.listMyRatings();
        expect(submitted, hasLength(1));
        expect(submitted.single.tripId, targetTripId);
        expect(submitted.single.stars, 5);
      },
    );
  });

  group('V3 Blocker 5 — Payment Status Arabic Localization', () {
    testWidgets(
      'RiderCheckoutPanel and RiderReceiptPanel localize all visible labels, error states, and retry buttons in Arabic',
      (tester) async {
        var retried = false;
        var recheckedReceipt = false;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: const [Locale('en'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: RiderCheckoutPanel(
                state: const RiderCheckoutState(
                  trip: RiderCheckoutTripReadError(
                    RiderCheckoutTripReadFailure.unavailable,
                  ),
                  payment: RiderCheckoutPaymentReadError(
                    RiderCheckoutPaymentReadFailure.unavailable,
                  ),
                  receipt: RiderReceiptReadError(),
                  receiptCheckAttempted: true,
                ),
                onRetry: () => retried = true,
                onReceiptRecheck: () => recheckedReceipt = true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Zero leftover English strings
        expect(find.text('Trip'), findsNothing);
        expect(find.text('Payment'), findsNothing);
        expect(find.text('Receipt'), findsNothing);
        expect(find.text('Recheck status'), findsNothing);
        expect(find.text('Recheck receipt'), findsNothing);
        expect(find.text('Trip status could not be verified.'), findsNothing);
        expect(find.text('Payment status could not be read.'), findsNothing);
        expect(find.text('Receipt could not be verified.'), findsNothing);

        // Localized Arabic strings present
        expect(find.text('الرحلة'), findsOneWidget);
        expect(find.text('الدفع'), findsOneWidget);
        expect(find.text('الإيصال'), findsOneWidget);
        expect(find.text('تعذر التحقق من حالة الرحلة.'), findsOneWidget);
        expect(find.text('تعذر قراءة حالة الدفع.'), findsOneWidget);
        expect(find.text('تعذر التحقق من الإيصال.'), findsOneWidget);
        expect(find.text('إعادة التحقق من الحالة'), findsOneWidget);
        expect(find.text('إعادة التحقق من الإيصال'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('rider-checkout-retry')));
        await tester.tap(find.byKey(const ValueKey('rider-receipt-recheck')));
        expect(retried, isTrue);
        expect(recheckedReceipt, isTrue);
      },
    );
  });
}
