import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/features/driver_application/data/become_driver_repository.dart';
import 'package:ridex/features/driver_application/presentation/providers/become_driver_provider.dart';
import 'package:ridex/features/driver_application/presentation/screens/become_driver_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

const _testRider = AppUser(
  id: 'rider-apply-1',
  name: 'Omar Ahmad',
  email: 'omar@ridex.jo',
  role: RideRole.rider,
);

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.user);
  final AppUser user;

  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();

  @override
  Future<AppUser> continueAsDemo() async => user;

  @override
  Future<AppUser?> restoreSession() async => user;

  @override
  Future<AppUser> signIn(
          {required String email, required String password}) async =>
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
  Future<void> signOut() async {}
}

class _FakeBecomeDriverRepository implements BecomeDriverRepository {
  _FakeBecomeDriverRepository({this.errorToThrow});

  final Object? errorToThrow;
  DriverApplicationSubmission? lastSubmission;

  @override
  Future<DriverApplicationResult> submit(
    DriverApplicationSubmission submission,
  ) async {
    lastSubmission = submission;
    if (errorToThrow != null) throw errorToThrow!;
    return DriverApplicationResult(
      applicationId: 'app-123',
      approvalStatus: 'pending',
      plateNumber: submission.plateNumber.toUpperCase(),
    );
  }
}

Widget _buildTestApp({
  required BecomeDriverRepository? repository,
  Locale locale = const Locale('en'),
  ThemeMode themeMode = ThemeMode.light,
}) {
  final router = GoRouter(
    initialLocation: '/rider/become-driver',
    routes: [
      GoRoute(
        path: '/rider/become-driver',
        builder: (_, __) => const BecomeDriverScreen(),
      ),
      GoRoute(
        path: '/rider/home',
        builder: (_, __) => const Scaffold(body: Text('Rider Home Route')),
      ),
      GoRoute(
        path: '/rider/profile',
        builder: (_, __) => const Scaffold(body: Text('Rider Profile Route')),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(_FakeAuthRepository(_testRider)),
      becomeDriverRepositoryProvider.overrideWithValue(repository),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      locale: locale,
      themeMode: themeMode,
      theme: AppTheme.light(locale: locale),
      darkTheme: AppTheme.dark(locale: locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
}

void main() {
  test(
      'route guard allows rider to access /rider/become-driver and redirects others',
      () {
    const riderSession = SessionState(
      status: SessionStatus.authenticated,
      user: _testRider,
    );
    expect(
      redirectForLocation(
        '/rider/become-driver',
        riderSession,
        backendConfigured: true,
      ),
      isNull,
    );

    const driverSession = SessionState(
      status: SessionStatus.authenticated,
      user: AppUser(
        id: 'drv-1',
        name: 'Driver',
        email: 'drv@ridex.jo',
        role: RideRole.driver,
      ),
    );
    expect(
      redirectForLocation(
        '/rider/become-driver',
        driverSession,
        backendConfigured: true,
      ),
      '/driver/home',
    );
  });

  testWidgets('completes 3-step flow with validation and submits application',
      (tester) async {
    final repo = _FakeBecomeDriverRepository();
    await tester.pumpWidget(_buildTestApp(repository: repo));
    await tester.pumpAndSettle();

    expect(find.text('STEP 1 OF 3'), findsOneWidget);
    expect(find.text('Omar Ahmad'), findsOneWidget);

    // Step 1 validation fails on empty ID / license
    await tester.tap(find.byKey(const ValueKey('become-driver-next-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('become-driver-error')), findsOneWidget);

    // Fill valid step 1
    await tester.enterText(
      find.byKey(const ValueKey('become-driver-national-id')),
      '9981023456',
    );
    await tester.enterText(
      find.byKey(const ValueKey('become-driver-license')),
      'DL-2026-8841',
    );
    await tester.tap(find.byKey(const ValueKey('become-driver-next-button')));
    await tester.pumpAndSettle();

    expect(find.text('STEP 2 OF 3'), findsOneWidget);

    // Fill valid step 2
    await tester.enterText(
        find.byKey(const ValueKey('become-driver-make')), 'Toyota');
    await tester.enterText(
        find.byKey(const ValueKey('become-driver-model')), 'Prius');
    await tester.enterText(
        find.byKey(const ValueKey('become-driver-year')), '2022');
    await tester.enterText(
        find.byKey(const ValueKey('become-driver-color')), 'Silver');
    await tester.enterText(
        find.byKey(const ValueKey('become-driver-plate')), '18-44210');
    await tester.tap(find.byKey(const ValueKey('become-driver-next-button')));
    await tester.pumpAndSettle();

    expect(find.text('STEP 3 OF 3'), findsOneWidget);
    expect(find.text('Toyota Prius'), findsOneWidget);
    expect(find.text('18-44210'), findsOneWidget);

    // Submit
    await tester.tap(find.byKey(const ValueKey('become-driver-submit-button')));
    await tester.pumpAndSettle();

    expect(repo.lastSubmission, isNotNull);
    expect(repo.lastSubmission!.plateNumber, '18-44210');
    expect(find.byKey(const ValueKey('become-driver-pending-view')),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('become-driver-return-home')));
    await tester.pumpAndSettle();
    expect(find.text('Rider Home Route'), findsOneWidget);
  });

  testWidgets('shows honest error when RPC is not deployed (PGRST202)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = _FakeBecomeDriverRepository(
      errorToThrow: const BecomeDriverException(
        BecomeDriverFailureReason.rpcNotDeployed,
      ),
    );
    await tester.pumpWidget(_buildTestApp(
      repository: repo,
      locale: const Locale('ar'),
      themeMode: ThemeMode.dark,
    ));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('become-driver-national-id')),
      '9981023456',
    );
    await tester.enterText(
      find.byKey(const ValueKey('become-driver-license')),
      'DL-2026-8841',
    );
    await tester.tap(find.byKey(const ValueKey('become-driver-next-button')));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const ValueKey('become-driver-make')), 'Kia');
    await tester.enterText(
        find.byKey(const ValueKey('become-driver-model')), 'Niro');
    await tester.enterText(
        find.byKey(const ValueKey('become-driver-year')), '2023');
    await tester.enterText(
        find.byKey(const ValueKey('become-driver-color')), 'White');
    await tester.enterText(
        find.byKey(const ValueKey('become-driver-plate')), '32-56789');
    await tester.tap(find.byKey(const ValueKey('become-driver-next-button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('become-driver-submit-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('become-driver-error')), findsOneWidget);
    expect(find.textContaining('غير مفعّلة'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('become-driver-pending-view')), findsNothing);
  });
}
