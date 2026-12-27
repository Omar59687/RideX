import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/features/auth/presentation/screens/sign_up_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

void main() {
  Widget buildSubject({
    required AuthRepository repo,
    Locale locale = const Locale('en'),
  }) {
    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.light(locale: locale),
        home: const SignUpScreen(),
      ),
    );
  }

  testWidgets('requires Jordan phone on step 1 and submits normalized +9627...',
      (tester) async {
    final repo = _RecordingSignUpRepo();
    await tester.pumpWidget(buildSubject(repo: repo));
    await tester.pumpAndSettle();

    expect(find.text('Phone number'), findsOneWidget);
    expect(find.text('Phone number (optional)'), findsNothing);

    final step1Fields = find.byType(TextFormField);
    await tester.enterText(step1Fields.at(0), 'Omar Hassan');
    await tester.enterText(step1Fields.at(1), 'omar@example.com');

    // Empty phone is rejected on Step 1.
    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pumpAndSettle();

    expect(
      find.text('Please enter your Jordan mobile number'),
      findsOneWidget,
    );
    expect(find.text('STEP 1 OF 2'), findsOneWidget);

    // Invalid Jordan format is rejected on Step 1.
    await tester.enterText(step1Fields.at(2), '076 123 4567');
    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pumpAndSettle();

    expect(
      find.text('Enter a valid Jordan number (e.g. 079 123 4567)'),
      findsOneWidget,
    );
    expect(find.text('STEP 1 OF 2'), findsOneWidget);

    // Valid Jordan phone advances to Step 2 and submits normalized E.164.
    await tester.enterText(step1Fields.at(2), '079 123 4567');
    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pumpAndSettle();

    expect(find.text('STEP 2 OF 2'), findsOneWidget);

    final step2Fields = find.byType(TextFormField);
    await tester.enterText(step2Fields.at(0), 'RideX2026!');
    await tester.enterText(step2Fields.at(1), 'RideX2026!');
    await tester.ensureVisible(
      find.widgetWithText(ElevatedButton, 'Create account'),
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Create account'));
    await tester.pumpAndSettle();

    expect(repo.phone, '+962791234567');
  });

  testWidgets('shows localized Arabic mandatory phone label and errors',
      (tester) async {
    final repo = _RecordingSignUpRepo();
    await tester.pumpWidget(
      buildSubject(repo: repo, locale: const Locale('ar')),
    );
    await tester.pumpAndSettle();

    expect(find.text('رقم الهاتف'), findsOneWidget);
    expect(find.text('رقم الهاتف (اختياري)'), findsNothing);

    final step1Fields = find.byType(TextFormField);
    await tester.enterText(step1Fields.at(0), 'عمر حسن');
    await tester.enterText(step1Fields.at(1), 'omar@example.com');

    await tester.ensureVisible(find.byType(ElevatedButton));
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    expect(find.text('يرجى إدخال رقم هاتفك الأردني'), findsOneWidget);

    await tester.enterText(step1Fields.at(2), '0761234567');
    await tester.ensureVisible(find.byType(ElevatedButton));
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    expect(
      find.text('أدخل رقم هاتف أردني صحيح (مثل 079 123 4567)'),
      findsOneWidget,
    );
  });
}

class _RecordingSignUpRepo implements AuthRepository {
  String? phone;

  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();

  @override
  Future<AppUser> continueAsDemo() {
    throw UnimplementedError();
  }

  @override
  Future<AppUser?> restoreSession() async => null;

  @override
  Future<AppUser> signIn({required String email, required String password}) {
    throw UnimplementedError();
  }

  @override
  Future<void> signOut() async {}

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async {
    this.phone = phone;
    return AppUser(
      id: 'u-1',
      name: name,
      email: email,
      role: RideRole.rider,
    );
  }
}
