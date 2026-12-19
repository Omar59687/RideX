// RadioListTile.groupValue is deprecated after the project's Flutter 3.27
// baseline; retain the compatible API while asserting selected state.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/repositories/location_repository.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/settings/presentation/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemorySharedPreferencesAsync preferencesBackend;
  SharedPreferencesAsyncPlatform? previousPlatform;

  setUp(() {
    previousPlatform = SharedPreferencesAsyncPlatform.instance;
    preferencesBackend = InMemorySharedPreferencesAsync.empty();
    SharedPreferencesAsyncPlatform.instance = preferencesBackend;
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = previousPlatform;
  });

  testWidgets('Settings shows and saves Light, Dark, and System choices', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen()),
        for (final path in ['/rider/home', '/history', '/rider/profile'])
          GoRoute(path: path, builder: (_, __) => const Scaffold()),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        appearancePreferencesProvider.overrideWithValue(
          SharedPreferencesAsync(),
        ),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-theme-light')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-theme-dark')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-theme-system')), findsOneWidget);
    expect(container.read(appearanceThemeModeProvider), ThemeMode.system);

    await tester.tap(find.byKey(const ValueKey('settings-theme-dark')));
    await tester.pumpAndSettle();
    expect(container.read(appearanceThemeModeProvider), ThemeMode.dark);

    await tester.tap(find.byKey(const ValueKey('settings-theme-light')));
    await tester.pumpAndSettle();
    expect(container.read(appearanceThemeModeProvider), ThemeMode.light);

    await tester.tap(find.byKey(const ValueKey('settings-theme-system')));
    await tester.pumpAndSettle();
    expect(container.read(appearanceThemeModeProvider), ThemeMode.system);

    expect(container.read(sessionControllerProvider).user, isNull);
  });

  testWidgets('theme and Arabic restore in a fresh provider container',
      (tester) async {
    final before = ProviderContainer();
    final after = ProviderContainer();
    addTearDown(before.dispose);
    addTearDown(after.dispose);
    await before
        .read(appearanceThemeModeProvider.notifier)
        .setThemeMode(ThemeMode.dark);
    await before.read(appLocaleProvider.notifier).setLocale(const Locale('ar'));

    after.read(appearanceThemeModeProvider);
    after.read(appLocaleProvider);
    await tester.pump();
    expect(after.read(appearanceThemeModeProvider), ThemeMode.dark);
    expect(after.read(appLocaleProvider), const Locale('ar'));
  });

  testWidgets(
      'permission sheet shows inspected status and opens device settings',
      (tester) async {
    final location = _SettingsLocationRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [locationRepositoryProvider.overrideWithValue(location)],
      child: const MaterialApp(home: SettingsScreen()),
    ));
    final row = find.byKey(const Key('settings-location-permissions'));
    await tester.scrollUntilVisible(row, 200);
    await tester.tap(row);
    await tester.pumpAndSettle();
    final status =
        find.byKey(const ValueKey('settings-location-status-detail'));
    expect(tester.widget<Text>(status).data, contains('denied'));
    await tester.tap(find.text('Open device settings'));
    expect(location.opened, isTrue);
  });
}

class _SettingsLocationRepository implements LocationRepository {
  bool opened = false;

  @override
  Future<CurrentLocationState> inspectCurrentLocation() async =>
      const CurrentLocationState(
        status: CurrentLocationStatus.unavailable,
        permission: LocationPermissionStatus.denied,
        failure: LocationFailure.permissionDenied,
      );

  @override
  Future<bool> openAppSettings() async {
    opened = true;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async => false;

  @override
  Future<CurrentLocationState> requestPermissionAndLocate() =>
      inspectCurrentLocation();
}
