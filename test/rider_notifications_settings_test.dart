import 'package:ridex/core/providers/rider_notification_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/core/widgets/mock_bottom_nav_bar.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';
import 'package:ridex/features/notifications/presentation/screens/notifications_screen.dart';
import 'package:ridex/features/settings/presentation/screens/settings_screen.dart';

import 'helpers/driver_account_fixture.dart';
import 'helpers/driver_journey_fixture.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('rider notifications expose unread state and mark all read',
      (tester) async {
    final app = _buildApp(
      initialLocation: '/notifications',
      user: MockData.demoRider,
    );
    addTearDown(app.dispose);

    await tester.pumpWidget(app.widget);
    await tester.pumpAndSettle();

    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('1 unread notification'), findsOneWidget);
    expect(find.byType(RideXBottomNavigation), findsNothing);

    await tester.tap(find.byKey(const Key('notifications-mark-all-read')));
    await tester.pump();

    expect(
      app.container
          .read(notificationsControllerProvider)
          .every((notification) => notification.isRead),
      isTrue,
    );
    expect(find.text('All caught up'), findsOneWidget);
  });

  testWidgets('tapping an unread notification marks that item read',
      (tester) async {
    final app = _buildApp(
      initialLocation: '/notifications',
      user: MockData.demoRider,
    );
    addTearDown(app.dispose);

    await tester.pumpWidget(app.widget);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('notification-1')));
    await tester.pump();

    expect(
      app.container
          .read(notificationsControllerProvider)
          .firstWhere((notification) => notification.id == '1')
          .isRead,
      isTrue,
    );
  });

  testWidgets('rider settings persist the Home badge preference',
      (tester) async {
    await _setLargeTestSurface(tester);
    final app = _buildApp(
      initialLocation: '/settings',
      user: MockData.demoRider,
    );
    addTearDown(app.dispose);

    await tester.pumpWidget(app.widget);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('rider-settings-content')), findsOneWidget);
    expect(find.byKey(const Key('settings-notifications-row')), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-notifications-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-notification-badge')));
    await tester.pumpAndSettle();

    expect(app.container.read(riderNotificationBadgeProvider).valueOrNull,
        isFalse);
  });

  testWidgets('settings notification preferences persist across toggles',
      (tester) async {
    await _setLargeTestSurface(tester);
    final authRepository = _TestAuthRepository(MockData.demoRider);
    final app = _buildApp(
      initialLocation: '/settings',
      user: MockData.demoRider,
      authRepository: authRepository,
    );
    addTearDown(app.dispose);

    await tester.pumpWidget(app.widget);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-notifications-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-notification-badge')));
    await tester.pumpAndSettle();
    expect(app.container.read(riderNotificationBadgeProvider).valueOrNull,
        isFalse);

    await app.container.read(sessionControllerProvider.notifier).signOut();
    expect(authRepository.didSignOut, isTrue);
    await tester.pumpAndSettle();
    expect(
        app.container.read(riderNotificationBadgeProvider).valueOrNull, isNull);
    final preferences = await SharedPreferences.getInstance();
    expect(
        preferences
            .getBool('rider.notifications.badge.v1.${MockData.demoRider.id}'),
        isFalse);
  });

  testWidgets(
      'driver notifications stay isolated and settings use Heritage preferences',
      (tester) async {
    await _setLargeTestSurface(tester);
    final app = _buildApp(
      initialLocation: '/notifications',
      user: MockData.demoDriver,
    );
    addTearDown(app.dispose);

    await tester.pumpWidget(app.widget);
    await tester.pumpAndSettle();

    expect(find.byType(MockBottomNavBar), findsOneWidget);
    expect(find.byType(RideXBottomNavigation), findsNothing);
    expect(find.text('1 new update'), findsNothing);

    app.router.go('/settings');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('driver-settings-content')), findsOneWidget);
    expect(find.byKey(const Key('rider-settings-content')), findsNothing);
    expect(find.text('Unread inbox badge'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.byType(MockBottomNavBar), findsNothing);
    expect(find.text('Appearance'), findsOneWidget);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(
      app.container.read(appearanceThemeModeProvider),
      ThemeMode.dark,
    );
  });
}

_TestApp _buildApp({
  required String initialLocation,
  required AppUser user,
  AuthRepository? authRepository,
}) {
  final repository = authRepository ?? _TestAuthRepository(user);
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWith((ref) => repository),
      appearancePreferencesProvider
          .overrideWithValue(DriverAccountPreferences()),
      if (user.isDriverApproved)
        locationRepositoryProvider.overrideWithValue(journeyLocation()),
    ],
  );
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/notifications',
        builder: (_, __) => const NotificationsScreen(),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, __) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/sign-in',
        builder: (_, __) => const Scaffold(body: Text('Sign in route')),
      ),
      for (final path in [
        '/rider/home',
        '/driver/home',
        '/history',
        '/rider/profile',
        '/driver/profile',
      ])
        GoRoute(
          path: path,
          builder: (_, __) => Scaffold(body: Text('$path route')),
        ),
    ],
  );
  return _TestApp(
    container: container,
    router: router,
    widget: UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        routerConfig: router,
      ),
    ),
  );
}

class _TestApp {
  const _TestApp({
    required this.container,
    required this.router,
    required this.widget,
  });

  final ProviderContainer container;
  final GoRouter router;
  final Widget widget;

  void dispose() {
    router.dispose();
    container.dispose();
  }
}

class _TestAuthRepository implements AuthRepository {
  _TestAuthRepository(this.user);

  final AppUser user;
  var didSignOut = false;

  @override
  Stream<void> authStateChanges() => const Stream.empty();

  @override
  Future<AppUser?> restoreSession() async => user;

  @override
  Future<AppUser> continueAsDemo() async => user;

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async =>
      user;

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async =>
      user;

  @override
  Future<void> signOut() async {
    didSignOut = true;
  }
}

Future<void> _setLargeTestSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(430, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}
