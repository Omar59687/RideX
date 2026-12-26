import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_repositories.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/features/auth/presentation/screens/sign_in_screen.dart';
import 'package:ridex/features/auth/presentation/screens/sign_up_screen.dart';
import 'package:ridex/features/auth/presentation/screens/verify_otp_screen.dart';
import 'package:ridex/features/auth/presentation/widgets/jordan_phone_field.dart';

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
