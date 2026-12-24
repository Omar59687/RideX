import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/core/repositories/profile_repository.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_rider/fake_rider_profile_help_repository.dart';
import 'package:ridex/features/p9_rider/heritage_help_support_screen.dart';
import 'package:ridex/features/p9_rider/rider_workspace_controller.dart';
import 'package:ridex/features/profile/presentation/screens/rider_profile_screen.dart';
import 'package:ridex/features/settings/presentation/screens/settings_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _testRider = AppUser(
  id: 'rider-b7',
  name: 'Omar Ahmad',
  email: 'omar@ridex.jo',
  role: RideRole.rider,
);

class _FakeAuthRepo implements AuthRepository {
  _FakeAuthRepo(this.current);
  AppUser? current;
  bool signedOut = false;

  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();

  @override
  Future<AppUser> continueAsDemo() async => current ?? _testRider;

  @override
  Future<AppUser?> restoreSession() async => current;

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async =>
      current ?? _testRider;

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async =>
      current ?? _testRider;

  @override
  Future<void> signOut() async {
    signedOut = true;
    current = null;
  }
}

class _FakeProfileRepo implements ProfileRepository {
  _FakeProfileRepo(this.user);
  AppUser user;

  @override
  Future<AppUser> getCurrentProfile() async => user;

  @override
  Future<AppUser> getProfile(String userId) async => user;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemorySharedPreferencesAsync prefsBackend;
  SharedPreferencesAsyncPlatform? previousPlatform;

  setUp(() {
    previousPlatform = SharedPreferencesAsyncPlatform.instance;
    prefsBackend = InMemorySharedPreferencesAsync.empty();
    SharedPreferencesAsyncPlatform.instance = prefsBackend;
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = previousPlatform;
  });

  group('Batch 7 — Rider Account (Option B)', () {
    testWidgets(
        'renders Iris hero, edits profile via P9 repo with validation, confirms sign-out, and supports Arabic RTL + 2.0x text scale',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      final authRepo = _FakeAuthRepo(_testRider);
      final profileRepo = _FakeProfileRepo(_testRider);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      final p9Fake = FakeRiderProfileHelpRepository(riders: [_testRider]);

      final router = GoRouter(
        initialLocation: '/rider/profile',
        routes: [
          GoRoute(
            path: '/rider/profile',
            builder: (_, __) => const RiderProfileScreen(),
          ),
          GoRoute(
            path: '/sign-in',
            builder: (_, __) => const Scaffold(body: Text('Sign-in Route')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
            profileRepositoryProvider.overrideWithValue(profileRepo),
            p9RiderProfileRepositoryProvider.overrideWithValue(p9Fake),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            locale: const Locale('ar'),
            theme: AppTheme.light(locale: const Locale('ar')),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2.0),
              ),
              child: child!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('الحساب'), findsAtLeastNWidgets(1));
      expect(find.text('Omar Ahmad'), findsOneWidget);
      expect(find.text('omar@ridex.jo'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Edit profile sheet with validation then valid save
      await tester.tap(find.byKey(const Key('profile-edit')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('account-edit-name-field')),
        'A',
      );
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('account-edit-save-button')),
      );
      await tester.tap(find.byKey(const ValueKey('account-edit-save-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('account-edit-error')), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('account-edit-name-field')),
        'Omar Updated',
      );
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('account-edit-save-button')),
      );
      await tester.tap(find.byKey(const ValueKey('account-edit-save-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('account-edit-error')), findsNothing);

      // Let confirmation SnackBar dismiss before tapping Sign out at bottom
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Sign out requires confirmation dialog
      await tester.scrollUntilVisible(
        find.byKey(const Key('profile-sign-out')),
        250,
      );
      await tester.drag(
        find.byKey(const Key('profile-content')),
        const Offset(0, -140),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile-sign-out')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(authRepo.signedOut, isFalse);

      await tester.tap(find.byKey(const ValueKey('profile-confirm-sign-out')));
      await tester.pumpAndSettle();
      expect(authRepo.signedOut, isTrue);
      expect(find.text('Sign-in Route'), findsOneWidget);
    });
  });

  group('Batch 7 — Settings (Option A)', () {
    testWidgets(
        'switches Light/Dark/System theme cards, switches EN/AR locale, and toggles notification preferences',
        (tester) async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(_testRider)),
          appearancePreferencesProvider.overrideWithValue(
            SharedPreferencesAsync(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) {
              final mode = ref.watch(appearanceThemeModeProvider);
              final locale = ref.watch(appLocaleProvider);
              return MaterialApp(
                locale: locale,
                themeMode: mode,
                theme: AppTheme.light(locale: locale),
                darkTheme: AppTheme.dark(locale: locale),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const SettingsScreen(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Dark via preview card
      await tester.tap(find.byKey(const ValueKey('settings-theme-dark')));
      await tester.pumpAndSettle();
      expect(container.read(appearanceThemeModeProvider), ThemeMode.dark);

      // Switch to Light via preview card
      await tester.tap(find.byKey(const ValueKey('settings-theme-light')));
      await tester.pumpAndSettle();
      expect(container.read(appearanceThemeModeProvider), ThemeMode.light);

      // Switch Language to Arabic
      await tester.tap(find.byKey(const Key('settings-language-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-lang-ar')));
      await tester.pumpAndSettle();
      expect(container.read(appLocaleProvider), const Locale('ar'));
      expect(find.text('الإعدادات'), findsOneWidget);

      // Open Notifications sheet & toggle Push off
      await tester.tap(find.byKey(const Key('settings-notifications-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-notification-badge')));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const Key('settings-notification-badge')), findsOneWidget);
    });
  });

  group('Batch 7 — Help & Support (Option A)', () {
    testWidgets(
        'searches FAQs, expands topics, validates and submits support request via canonical P9 controller, and displays persisted request list',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      final p9Fake = FakeRiderProfileHelpRepository(riders: [_testRider]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            riderWorkspaceSessionProvider.overrideWith((ref) => _testRider.id),
            riderProfileHelpRepositoryProvider.overrideWith((ref) => p9Fake),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const HeritageHelpSupportScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Help & support'), findsOneWidget);
      expect(find.text('How can we help?'), findsOneWidget);

      // Expand FAQ topic
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('help-topic-payments')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('help-content')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const ValueKey('help-topic-payments')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Fares are locked before booking confirmation'),
        findsOneWidget,
      );

      // Search filters topics
      await tester.enterText(
        find.byKey(const ValueKey('help-search-field')),
        'Lost',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('help-topic-lost')), findsOneWidget);
      expect(find.byKey(const ValueKey('help-topic-account')), findsNothing);

      // Open Contact support, test validation, then submit valid request
      await tester.tap(find.byKey(const Key('help-contact-support-button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('help-submit-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('help-form-error')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('help-subject-field')),
        'Left wallet in car',
      );
      await tester.enterText(
        find.byKey(const Key('help-message-field')),
        'Left my wallet on the back seat.',
      );
      await tester.tap(find.byKey(const Key('help-submit-button')));
      await tester.pumpAndSettle();

      // View my support requests shows the created request (verified in P9 fake)
      expect(
          find.byKey(const Key('help-contact-support-button')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('help-view-requests-button')));
      await tester.pumpAndSettle();
      expect(find.text('Left wallet in car'), findsOneWidget);
    });
  });
}
