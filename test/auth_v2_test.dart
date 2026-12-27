import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/errors/auth_exception.dart';
import 'package:ridex/core/mocks/mock_repositories.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/password_recovery_service.dart';
import 'package:ridex/features/auth/presentation/screens/reset_password_screen.dart';
import 'package:ridex/features/auth/presentation/screens/sign_in_screen.dart';
import 'package:ridex/features/auth/presentation/screens/sign_up_screen.dart';
import 'package:ridex/features/auth/presentation/screens/verify_otp_screen.dart';
import 'package:ridex/features/auth/presentation/widgets/jordan_phone_field.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

void main() {
  test('Jordan phone formatting and validation are deterministic', () {
    expect(JordanPhone.normalize('079 123 4567'), '+962791234567');
    expect(JordanPhone.normalize('٠٧٩ ١٢٣ ٤٥٦٧'), '+962791234567');
    expect(JordanPhone.normalize('۰۷۹ ۱۲۳ ۴۵۶۷'), '+962791234567');
    expect(JordanPhone.format('+962791234567'), '+962 79 123 4567');
    expect(JordanPhone.validate('+962 79 123 4567'), isNull);
    expect(JordanPhone.validate('+962 76 123 4567'), isNotNull);
  });

  testWidgets('email sign-in keeps the existing credential submit',
      (tester) async {
    final repository = _RecordingAuthRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWith((ref) => repository),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SignInScreen(backendConfigured: false),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    final signIn = find.widgetWithText(ElevatedButton, 'Sign in');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    expect(repository.email, 'demo@ridex.app');
    expect(repository.password, '123456');
  });

  testWidgets('sign-in shows email address and password only', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SignInScreen(backendConfigured: true),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Phone'), findsNothing);
    expect(find.text('Mobile number'), findsNothing);
    expect(
      find.textContaining('Phone sign-in is not available'),
      findsNothing,
    );
  });

  testWidgets('public signup clearly creates a Rider account', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SignUpScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('creates a Rider account'), findsOneWidget);
    expect(find.textContaining('Driver account'), findsNothing);
  });

  testWidgets('production OTP route never presents mock verification',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const VerifyOtpScreen(
            phone: '+962791234567',
            backendConfigured: true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('482701'), findsNothing);
    expect(
      find.textContaining('not connected to the production backend'),
      findsOneWidget,
    );
    final button = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Verify and continue'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('mock phone OTP verifies directly with deterministic code',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/verify-otp',
      routes: [
        GoRoute(
          path: '/verify-otp',
          builder: (_, __) => const VerifyOtpScreen(
            phone: '+962791234567',
            backendConfigured: false,
          ),
        ),
        GoRoute(
          path: '/rider/home',
          builder: (_, __) => const Scaffold(body: Text('Rider home route')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.light(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Verify your number'), findsOneWidget);
    expect(find.text('482701'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '482701');
    await tester.ensureVisible(find.text('Verify and continue'));
    await tester.tap(find.text('Verify and continue'));
    await tester.pumpAndSettle();

    expect(find.text('Rider home route'), findsOneWidget);
  });

  testWidgets(
      'reset password accepts 6 chars and navigates to sign-in before session flips',
      (tester) async {
    final now = DateTime.utc(2026, 12, 27);
    final recoveryContext = VerifiedPasswordRecoveryContext(
      userId: 'rider-1',
      sessionFingerprint: 'fp-123',
      issuedAt: now,
      expiresAt: now.add(const Duration(minutes: 10)),
    );
    final updater = _RecordingPasswordRecoveryUpdater();
    final router = GoRouter(
      initialLocation: '/reset-password',
      routes: [
        GoRoute(
          path: '/reset-password',
          builder: (_, __) => const ResetPasswordScreen(),
        ),
        GoRoute(
          path: '/sign-in',
          builder: (_, __) => const Scaffold(body: Text('Sign in route')),
        ),
      ],
    );
    addTearDown(router.dispose);

    final container = ProviderContainer(
      overrides: [
        sessionControllerProvider.overrideWith(_StaleAuthenticatedSession.new),
        passwordRecoveryClockProvider.overrideWithValue(() => now),
        passwordRecoveryAuthEventsProvider
            .overrideWithValue(const Stream.empty()),
        passwordRecoveryUpdaterProvider.overrideWithValue(updater),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(passwordRecoveryAuthorityProvider.notifier)
        .establish(recoveryContext);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.light(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('reset-password-field')),
      '12345',
    );
    await tester.enterText(
      find.byKey(const ValueKey('reset-password-confirm-field')),
      '12345',
    );
    await tester.tap(find.byKey(const ValueKey('reset-password-submit')));
    await tester.pumpAndSettle();

    expect(
        find.text('Password must be at least 6 characters.'), findsOneWidget);
    expect(updater.lastPassword, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('reset-password-field')),
      '123456',
    );
    await tester.enterText(
      find.byKey(const ValueKey('reset-password-confirm-field')),
      '123456',
    );
    await tester.tap(find.byKey(const ValueKey('reset-password-submit')));
    await tester.pumpAndSettle();

    expect(updater.lastPassword, '123456');
    expect(find.text('Sign in route'), findsOneWidget);
    expect(
      find.text('Your password has been updated. You can now sign in.'),
      findsOneWidget,
    );
  });

  testWidgets('Arabic sign-up localizes email confirmation banner',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider
              .overrideWith((ref) => _ConfirmationRequiredAuthRepository()),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          theme: AppTheme.light(locale: const Locale('ar')),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SignUpScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'عمر خليل');
    await tester.enterText(fields.at(1), 'omar@example.com');
    await tester.enterText(fields.at(2), '079 123 4567');
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    final step2Fields = find.byType(TextFormField);
    await tester.enterText(step2Fields.at(0), '123456');
    await tester.enterText(step2Fields.at(1), '123456');
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    expect(
      find.text(
          'تم إنشاء الحساب. يرجى تأكيد بريدك الإلكتروني قبل تسجيل الدخول.'),
      findsOneWidget,
    );
    expect(find.textContaining('Account created.'), findsNothing);
  });
}

class _StaleAuthenticatedSession extends SessionController {
  @override
  SessionState build() => const SessionState.loading();
}

class _RecordingPasswordRecoveryUpdater implements PasswordRecoveryUpdater {
  String? lastPassword;

  @override
  Future<PasswordRecoveryUpdateResult> updatePassword(
    String newPassword, {
    required VerifiedPasswordRecoveryContext expectedContext,
  }) async {
    lastPassword = newPassword;
    return const PasswordRecoveryUpdateSuccess();
  }
}

class _ConfirmationRequiredAuthRepository extends MockAuthRepository {
  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async {
    throw const AuthException(
      'Account created. Please confirm your email before signing in.',
    );
  }
}

class _RecordingAuthRepository extends MockAuthRepository {
  String? email;
  String? password;
  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    this.email = email;
    this.password = password;
    return super.signIn(email: email, password: password);
  }
}
