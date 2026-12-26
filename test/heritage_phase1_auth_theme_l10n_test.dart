import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/app.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/errors/auth_exception.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/features/auth/presentation/screens/account_blocked_screen.dart';
import 'package:ridex/features/admin_operations/admin_operations_screen.dart';
import 'package:ridex/features/auth/presentation/screens/profile_error_screen.dart';
import 'package:ridex/features/auth/presentation/screens/sign_in_screen.dart';
import 'package:ridex/features/auth/presentation/screens/sign_up_screen.dart';
import 'package:ridex/features/auth/presentation/screens/welcome_screen.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/in_memory_appearance_preferences.dart';

void main() {
  group('Heritage Phase 1 — Locale & Theme Persistence + RTL', () {
    test('appLocaleProvider persists Arabic selection across container restart',
        () async {
      final prefs = InMemoryAppearancePreferences();
      final container1 = ProviderContainer(
        overrides: [appearancePreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container1.dispose);

      expect(container1.read(appLocaleProvider), const Locale('en'));
      await container1
          .read(appLocaleProvider.notifier)
          .setLocale(const Locale('ar'));
      expect(container1.read(appLocaleProvider), const Locale('ar'));

      final container2 = ProviderContainer(
        overrides: [appearancePreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container2.dispose);

      container2.read(appLocaleProvider);
      await Future<void>.delayed(Duration.zero);
      expect(container2.read(appLocaleProvider), const Locale('ar'));
    });

    testWidgets(
        'Arabic locale sets RTL directionality, IBM Plex Sans Arabic font, and LTR email input',
        (tester) async {
      final prefs = InMemoryAppearancePreferences();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWith((_) => _FakeAuthRepo()),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final locale = ref.watch(appLocaleProvider);
              return MaterialApp(
                locale: locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                theme: AppTheme.light(locale: locale),
                darkTheme: AppTheme.dark(locale: locale),
                themeMode: ThemeMode.dark,
                home: const SignInScreen(backendConfigured: true),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Toggle EN -> AR using HeritageLanguagePill
      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();

      expect(find.text('أهلاً بعودتك'), findsOneWidget);
      final dir = Directionality.of(tester.element(find.text('أهلاً بعودتك')));
      expect(dir, TextDirection.rtl);

      final theme = Theme.of(tester.element(find.text('أهلاً بعودتك')));
      expect(
        theme.textTheme.displaySmall?.fontFamily,
        AppTextStyles.arabicFontFamily,
      );

      // Email TextField remains LTR even in Arabic RTL
      final emailField = tester.widget<TextField>(find.byType(TextField).first);
      expect(emailField.textDirection, TextDirection.ltr);
    });
  });

  group('Heritage Phase 1 — Two-Step Registration (Option B)', () {
    testWidgets(
        'validates step 1, preserves input on Back, checks password match & strength, submits Rider signup',
        (tester) async {
      final repo = _FakeAuthRepo();
      final prefs = InMemoryAppearancePreferences();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWith((_) => repo),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppTheme.light(),
            home: const SignUpScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('STEP 1 OF 2'), findsOneWidget);
      expect(find.textContaining('creates a Rider account'), findsOneWidget);

      // Submitting empty step 1 blocks progression
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();
      expect(find.text('STEP 1 OF 2'), findsOneWidget);

      // Fill step 1 and continue
      final step1Fields = find.byType(TextFormField);
      await tester.enterText(step1Fields.at(0), 'Zaid Mansour');
      await tester.enterText(step1Fields.at(1), 'zaid@example.com');
      await tester.enterText(step1Fields.at(2), '0791234567');
      final continueBtn = find.widgetWithText(ElevatedButton, 'Continue');
      await tester.ensureVisible(continueBtn);
      await tester.tap(continueBtn);
      await tester.pumpAndSettle();

      expect(find.text('STEP 2 OF 2'), findsOneWidget);

      // Navigate Back -> values must be preserved
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('STEP 1 OF 2'), findsOneWidget);
      expect(find.text('Zaid Mansour'), findsOneWidget);
      expect(find.text('zaid@example.com'), findsOneWidget);
      expect(find.text('0791234567'), findsOneWidget);

      // Advance again to Step 2
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();

      // Password mismatch validation + strength meter
      final step2Fields = find.byType(TextFormField);
      await tester.enterText(step2Fields.at(0), 'RideX2026!');
      await tester.pump();
      expect(find.text('Strong password'), findsOneWidget);

      await tester.enterText(step2Fields.at(1), 'Different1!');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Passwords do not match.'), findsOneWidget);
      expect(repo.signedUpEmail, isNull);

      // Matching password -> submits real signup
      await tester.enterText(step2Fields.at(1), 'RideX2026!');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create account'));
      await tester.pumpAndSettle();

      expect(repo.signedUpName, 'Zaid Mansour');
      expect(repo.signedUpEmail, 'zaid@example.com');
      expect(repo.signedUpPassword, 'RideX2026!');
      expect(repo.signedUpPhone, '+962791234567');
    });

    testWidgets(
        'validates mandatory Jordan phone on step 1 and submits normalized E.164',
        (tester) async {
      final repo = _FakeAuthRepo();
      final prefs = InMemoryAppearancePreferences();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWith((_) => repo),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppTheme.light(),
            home: const SignUpScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final step1Fields = find.byType(TextFormField);
      await tester.enterText(step1Fields.at(0), 'Zaid Mansour');
      await tester.enterText(step1Fields.at(1), 'zaid@example.com');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();

      expect(
        find.text('Please enter your Jordan mobile number'),
        findsOneWidget,
      );
      expect(find.text('STEP 1 OF 2'), findsOneWidget);

      await tester.enterText(step1Fields.at(2), '0761234567');
      final invalidContinueBtn =
          find.widgetWithText(ElevatedButton, 'Continue');
      await tester.ensureVisible(invalidContinueBtn);
      await tester.tap(invalidContinueBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Enter a valid Jordan number (e.g. 079 123 4567)'),
        findsOneWidget,
      );
      expect(find.text('STEP 1 OF 2'), findsOneWidget);

      await tester.enterText(step1Fields.at(2), '0791234567');
      final continueBtn = find.widgetWithText(ElevatedButton, 'Continue');
      await tester.ensureVisible(continueBtn);
      await tester.tap(continueBtn);
      await tester.pumpAndSettle();
      expect(find.text('STEP 2 OF 2'), findsOneWidget);

      final step2Fields = find.byType(TextFormField);
      await tester.enterText(step2Fields.at(0), 'RideX2026!');
      await tester.enterText(step2Fields.at(1), 'RideX2026!');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create account'));
      await tester.pumpAndSettle();

      expect(repo.signedUpName, 'Zaid Mansour');
      expect(repo.signedUpEmail, 'zaid@example.com');
      expect(repo.signedUpPassword, 'RideX2026!');
      expect(repo.signedUpPhone, '+962791234567');
    });

    testWidgets(
        'renders confirmation notice in positive style with sign-in link',
        (tester) async {
      const confirmationMessage =
          'Account created. Please confirm your email before signing in.';
      final repo = _FakeAuthRepo(signUpError: confirmationMessage);
      final prefs = InMemoryAppearancePreferences();
      final router = GoRouter(
        initialLocation: '/sign-up',
        routes: [
          GoRoute(
            path: '/sign-up',
            builder: (_, __) => const SignUpScreen(),
          ),
          GoRoute(
            path: '/sign-in',
            builder: (_, __) => const Scaffold(body: Text('Sign in route')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWith((_) => repo),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppTheme.light(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final step1Fields = find.byType(TextFormField);
      await tester.enterText(step1Fields.at(0), 'Zaid Mansour');
      await tester.enterText(step1Fields.at(1), 'zaid@example.com');
      await tester.enterText(step1Fields.at(2), '0791234567');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
      await tester.pumpAndSettle();

      final step2Fields = find.byType(TextFormField);
      await tester.enterText(step2Fields.at(0), 'RideX2026!');
      await tester.enterText(step2Fields.at(1), 'RideX2026!');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Create account'));
      await tester.pumpAndSettle();

      final noticeText = tester.widget<Text>(find.text(confirmationMessage));
      final errorColor =
          Theme.of(tester.element(find.text(confirmationMessage)))
              .colorScheme
              .error;
      expect(noticeText.style?.color, isNot(errorColor));
      expect(find.byIcon(Icons.mark_email_read_outlined), findsOneWidget);

      final noticeSignInButton = find.descendant(
        of: find.byKey(const ValueKey('signup-step-2')),
        matching: find.text('Sign in'),
      );
      await tester.ensureVisible(noticeSignInButton);
      await tester.tap(noticeSignInButton);
      await tester.pumpAndSettle();
      expect(find.text('Sign in route'), findsOneWidget);
    });
  });

  group('Heritage Phase 1 — Sign In, Visibility Toggle, Recovery & Auth States',
      () {
    testWidgets(
        'password visibility toggle, auth failure message, and Forgot Password bottom sheet',
        (tester) async {
      final repo = _FakeAuthRepo(signInError: 'Incorrect email or password.');
      final prefs = InMemoryAppearancePreferences();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWith((_) => repo),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppTheme.light(),
            home: const SignInScreen(backendConfigured: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      expect(tester.widget<TextField>(fields.at(1)).obscureText, isTrue);

      // Toggle password visibility
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(tester.widget<TextField>(fields.at(1)).obscureText, isFalse);

      // Submit invalid credentials -> displays error
      await tester.enterText(fields.at(0), 'rider@example.com');
      await tester.enterText(fields.at(1), 'wrongpass');
      final signInBtn = find.widgetWithText(ElevatedButton, 'Sign in');
      await tester.ensureVisible(signInBtn);
      await tester.tap(signInBtn);
      await tester.pumpAndSettle();
      expect(find.text('Incorrect email or password.'), findsOneWidget);

      // Open Forgot Password bottom sheet and send reset link
      final forgotBtn = find.text('Forgot password?');
      await tester.ensureVisible(forgotBtn);
      await tester.tap(forgotBtn);
      await tester.pumpAndSettle();
      expect(find.text('Reset password'), findsOneWidget);

      final sendBtn = find.widgetWithText(ElevatedButton, 'Send reset link');
      await tester.ensureVisible(sendBtn);
      await tester.tap(sendBtn);
      await tester.pumpAndSettle();
      expect(repo.resetEmail, 'rider@example.com');
      expect(find.text('Check your email'), findsOneWidget);
    });

    testWidgets(
        'session restoration routes authenticated Rider and Admin to role homes',
        (tester) async {
      for (final entry in <(RideRole, Type)>[
        (RideRole.rider, RiderHomeScreen),
        (RideRole.admin, AdminOperationsScreen),
      ]) {
        final prefs = InMemoryAppearancePreferences();
        final repo = _FakeAuthRepo(
          restoredUser: AppUser(
            id: 'u-${entry.$1.name}',
            name: 'Test ${entry.$1.name}',
            email: '${entry.$1.name}@example.com',
            role: entry.$1,
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              appearancePreferencesProvider.overrideWithValue(prefs),
              authRepositoryProvider.overrideWith((_) => repo),
            ],
            child: const RideXApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(entry.$2), findsOneWidget);
      }
    });

    testWidgets(
        'Welcome, AccountBlocked, and ProfileError render cleanly across responsive widths',
        (tester) async {
      final prefs = InMemoryAppearancePreferences();
      for (final width in <double>[320, 390, 768]) {
        await tester.binding.setSurfaceSize(Size(width, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final screen in const <Widget>[
          WelcomeScreen(),
          AccountBlockedScreen(),
          ProfileErrorScreen(),
        ]) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appearancePreferencesProvider.overrideWithValue(prefs),
                authRepositoryProvider.overrideWith((_) => _FakeAuthRepo()),
              ],
              child: MaterialApp(
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                theme: AppTheme.light(),
                home: screen,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('loading state shows spinner while sign-in is pending',
        (tester) async {
      final completer = Completer<AppUser>();
      final repo = _FakeAuthRepo(pendingSignIn: completer);
      final prefs = InMemoryAppearancePreferences();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWith((_) => repo),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppTheme.light(),
            home: const SignInScreen(backendConfigured: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'rider@example.com');
      await tester.enterText(fields.at(1), 'RideX2026!');
      final signInBtn = find.widgetWithText(ElevatedButton, 'Sign in');
      await tester.ensureVisible(signInBtn);
      await tester.tap(signInBtn);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete(
        const AppUser(
          id: 'u-1',
          name: 'Omar',
          email: 'rider@example.com',
          role: RideRole.rider,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        ProviderScope.containerOf(tester.element(find.byType(SignInScreen)))
            .read(sessionControllerProvider)
            .user
            ?.email,
        'rider@example.com',
      );
    });
  });
}

class _FakeAuthRepo implements AuthRepository, PasswordRecoveryRepository {
  _FakeAuthRepo({
    this.signInError,
    this.signUpError,
    this.restoredUser,
    this.pendingSignIn,
  });

  final String? signInError;
  final String? signUpError;
  final AppUser? restoredUser;
  final Completer<AppUser>? pendingSignIn;

  String? signedUpName;
  String? signedUpEmail;
  String? signedUpPassword;
  String? signedUpPhone;
  String? resetEmail;

  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();

  @override
  Future<AppUser?> restoreSession() async => restoredUser;

  @override
  Future<AppUser> continueAsDemo() async => const AppUser(
        id: 'demo',
        name: 'Demo Rider',
        email: 'demo@ridex.app',
        role: RideRole.rider,
      );

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    if (pendingSignIn != null) return pendingSignIn!.future;
    if (signInError != null) throw AuthException(signInError!);
    return AppUser(
      id: 'user-1',
      name: 'Rider',
      email: email,
      role: RideRole.rider,
    );
  }

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async {
    signedUpName = name;
    signedUpEmail = email;
    signedUpPassword = password;
    signedUpPhone = phone;
    if (signUpError != null) throw AuthException(signUpError!);
    return AppUser(
      id: 'new-user',
      name: name,
      email: email,
      role: RideRole.rider,
    );
  }

  @override
  Future<void> signOut() async {}

  @override
  Future<void> resetPasswordForEmail({required String email}) async {
    resetEmail = email;
  }
}
