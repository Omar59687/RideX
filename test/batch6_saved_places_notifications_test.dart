import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/place_prediction.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/core/repositories/place_repository.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/presentation/screens/saved_places_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.current);

  AppUser? current;

  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();

  @override
  Future<AppUser> continueAsDemo() async => current ?? _userA;

  @override
  Future<AppUser?> restoreSession() async => current;

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async =>
      current ?? _userA;

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async =>
      current ?? _userA;

  @override
  Future<void> signOut() async {
    current = null;
  }
}

class _FakePlaceRepository implements PlaceRepository {
  @override
  Future<List<PlacePrediction>> autocomplete({
    required String query,
    required String sessionToken,
    LocationPoint? bias,
  }) async {
    return const [
      PlacePrediction(
        placeId: 'p-abdoun',
        primaryText: 'Abdoun Circle',
        secondaryText: 'Cairo St, Abdoun, Amman',
      ),
    ];
  }

  @override
  Future<RideLocation> resolvePrediction({
    required PlacePrediction prediction,
    required String sessionToken,
  }) async {
    return RideLocation(
      point: LocationPoint(latitude: 31.9462, longitude: 35.8871),
      label: prediction.primaryText,
      address: prediction.secondaryText,
      source: LocationSelectionSource.search,
      providerName: 'google',
      providerPlaceReference: prediction.placeId,
    );
  }

  @override
  Future<List<RideLocation>> forwardGeocode({
    required String address,
    LocationPoint? bias,
  }) async =>
      const [];

  @override
  Future<RideLocation?> reverseGeocode({
    required LocationPoint point,
    required LocationSelectionSource source,
  }) async {
    return RideLocation(
      point: point,
      label: 'Mecca Street',
      address: 'Mecca St, Amman',
      source: source,
    );
  }
}

class _FakeEngagementRepo implements EngagementNotificationRepository {
  _FakeEngagementRepo(this._items);

  final List<EngagementNotification> _items;
  EngagementFailure? failure;

  @override
  Future<List<EngagementNotification>> listNotifications(
      EngagementRole role) async {
    if (failure != null) throw EngagementException(failure!);
    return List<EngagementNotification>.from(_items);
  }

  @override
  Future<EngagementNotification> getNotification(
    EngagementRole role,
    String id,
  ) async {
    if (failure != null) throw EngagementException(failure!);
    return _items.firstWhere((e) => e.id == id);
  }

  @override
  Future<void> markRead(EngagementRole role, String id) async {
    if (failure != null) throw EngagementException(failure!);
    final idx = _items.indexWhere((e) => e.id == id);
    if (idx >= 0) {
      _items[idx] = _items[idx].copyWith(isRead: true);
    }
  }

  @override
  Future<void> markAllRead(EngagementRole role) async {
    if (failure != null) throw EngagementException(failure!);
    for (var i = 0; i < _items.length; i++) {
      _items[i] = _items[i].copyWith(isRead: true);
    }
  }
}

const _userA = AppUser(
  id: 'user-a',
  name: 'Omar',
  email: 'omar@ridex.jo',
  role: RideRole.rider,
);

const _userB = AppUser(
  id: 'user-b',
  name: 'Lina',
  email: 'lina@ridex.jo',
  role: RideRole.rider,
);

Widget _wrapApp({
  required Widget home,
  Locale locale = const Locale('en'),
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      locale: locale,
      themeMode: themeMode,
      theme: AppTheme.light(locale: locale),
      darkTheme: AppTheme.dark(locale: locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  group('Batch 6 — Saved Places persistence & UI', () {
    test('user-scoped storage isolates saved places between users', () async {
      final storage = MemorySavedPlacesStorage();
      final authRepo = _FakeAuthRepository(_userA);
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          savedPlacesStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      // Let session restore complete for user A.
      container.read(sessionControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      container.read(savedPlacesControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      await container
          .read(savedPlacesControllerProvider.notifier)
          .addOrUpdatePlace(
            label: 'Home',
            kind: SavedPlaceKind.home,
            location: RideLocation(
              point: LocationPoint(latitude: 31.9539, longitude: 35.9106),
              label: 'Home',
              address: 'Abdoun, Amman',
              source: LocationSelectionSource.map,
            ),
          );

      expect(container.read(savedPlacesControllerProvider).places.length, 1);

      // Switch to user B -> must not see user A's saved places.
      authRepo.current = _userB;
      container.read(sessionControllerProvider.notifier).state =
          const SessionState(
        status: SessionStatus.authenticated,
        user: _userB,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(savedPlacesControllerProvider).places, isEmpty);
    });

    testWidgets('empty state shows local-storage disclosure and add CTA',
        (tester) async {
      final storage = MemorySavedPlacesStorage();
      await tester.pumpWidget(
        _wrapApp(
          home: const SavedPlacesScreen(),
          overrides: [
            authRepositoryProvider
                .overrideWithValue(_FakeAuthRepository(_userA)),
            savedPlacesStorageProvider.overrideWithValue(storage),
            placeRepositoryProvider.overrideWithValue(_FakePlaceRepository()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Saved places'), findsOneWidget);
      expect(
          find.textContaining('stored locally on this device'), findsOneWidget);
      expect(find.byKey(const ValueKey('saved-places-add-button')),
          findsOneWidget);
    });

    testWidgets(
        'renders saved places, supports delete confirmation, Arabic RTL, and 2.0x text scale',
        (tester) async {
      final place = SavedPlace(
        id: 'home',
        label: 'Home',
        kind: SavedPlaceKind.home,
        location: RideLocation(
          point: LocationPoint(latitude: 31.9539, longitude: 35.9106),
          label: 'Home',
          address: 'Abdoun, Cairo St, Bldg 14',
          source: LocationSelectionSource.search,
        ),
        updatedAt: DateTime.utc(2026, 12, 19),
      );
      final storage = MemorySavedPlacesStorage({
        'user-a': [place]
      });

      await tester.pumpWidget(
        _wrapApp(
          home: const SavedPlacesScreen(),
          locale: const Locale('ar'),
          textScale: 2.0,
          overrides: [
            authRepositoryProvider
                .overrideWithValue(_FakeAuthRepository(_userA)),
            savedPlacesStorageProvider.overrideWithValue(storage),
            placeRepositoryProvider.overrideWithValue(_FakePlaceRepository()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('الأماكن المحفوظة'), findsOneWidget);
      expect(find.text('Abdoun, Cairo St, Bldg 14'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Open manage menu and delete with confirmation.
      await tester.tap(find.byKey(const ValueKey('saved-place-more-home')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('saved-place-delete-home')));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('saved-place-confirm-delete')));
      await tester.pumpAndSettle();

      expect(find.text('Abdoun, Cairo St, Bldg 14'), findsNothing);
    });
  });

  group('Batch 6 — Notifications Option A', () {
    testWidgets(
        'renders grouped notifications, filters unread, marks read, and navigates to trip',
        (tester) async {
      String? navigatedRoute;
      final now = DateTime.now();
      final repo = _FakeEngagementRepo([
        EngagementNotification(
          id: 'n-1',
          role: EngagementRole.rider,
          title: 'Driver arrived for trip-42',
          body: 'Tariq is waiting at Mecca St Gate 2.',
          createdAt: now.subtract(const Duration(minutes: 4)),
          isRead: false,
        ),
        EngagementNotification(
          id: 'n-2',
          role: EngagementRole.rider,
          title: 'Safety check enabled',
          body: 'Your trusted contacts can follow your live trip.',
          createdAt: now.subtract(const Duration(days: 2)),
          isRead: true,
        ),
      ]);
      final controller = EngagementNotificationController(
        repository: repo,
        role: EngagementRole.rider,
      );
      await controller.load();

      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => EngagementNotificationsScreen(
              controller: controller,
            ),
          ),
          GoRoute(
            path: '/history/:tripId',
            builder: (_, state) {
              navigatedRoute = state.uri.toString();
              return const Scaffold(body: Text('Trip Detail Stub'));
            },
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Notifications'), findsOneWidget);
      expect(find.byKey(const Key('p9-unread-count')), findsOneWidget);
      expect(find.byKey(const Key('p9-notification-n-1')), findsOneWidget);
      expect(find.byKey(const Key('p9-notification-n-2')), findsOneWidget);

      // Filter to Unread -> hides n-2
      await tester
          .tap(find.byKey(const ValueKey('notifications-filter-unread')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('p9-notification-n-1')), findsOneWidget);
      expect(find.byKey(const Key('p9-notification-n-2')), findsNothing);

      // Tap unread notification -> marks read, opens detail dialog with View trip
      await tester.tap(find.byKey(const Key('p9-notification-n-1')));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const Key('p9-notification-detail-n-1')), findsOneWidget);
      expect(controller.unreadCount, 0);

      await tester.tap(find.text('View trip'));
      await tester.pumpAndSettle();
      expect(navigatedRoute, '/history/trip-42');
    });

    testWidgets('renders Arabic RTL dark mode with 2.0x text scale cleanly',
        (tester) async {
      final repo = _FakeEngagementRepo([
        EngagementNotification(
          id: 'n-ar',
          role: EngagementRole.rider,
          title: 'السائق في الطريق',
          body: 'طارق سيصل خلال 3 دقائق إلى شارع مكة.',
          createdAt: DateTime.now().subtract(const Duration(minutes: 6)),
          isRead: false,
        ),
      ]);
      final controller = EngagementNotificationController(
        repository: repo,
        role: EngagementRole.rider,
      );
      await controller.load();

      await tester.pumpWidget(
        _wrapApp(
          locale: const Locale('ar'),
          themeMode: ThemeMode.dark,
          textScale: 2.0,
          home: EngagementNotificationsScreen(
            controller: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('الإشعارات'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
