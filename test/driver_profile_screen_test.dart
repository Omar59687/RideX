import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/profile/presentation/screens/driver_profile_screen.dart';

class _DriverSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
        id: 'driver-test',
        name: 'Verified Driver',
        email: 'driver@example.test',
        role: RideRole.driver,
        driverApprovalStatus: DriverApprovalStatus.approved,
      ));
}

void main() {
  testWidgets(
      'Driver profile avoids demo vehicle/rating and opens canonical workspace',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/driver/profile',
      routes: [
        GoRoute(
          path: '/driver/profile',
          builder: (_, __) => const DriverProfileScreen(),
        ),
        GoRoute(
          path: '/driver/admin',
          builder: (_, __) => const Scaffold(body: Text('Canonical workspace')),
        ),
        GoRoute(
          path: '/driver/home',
          builder: (_, __) => const Scaffold(body: Text('Driver home')),
        ),
        GoRoute(
          path: '/history',
          builder: (_, __) => const Scaffold(body: Text('History')),
        ),
        GoRoute(
          path: '/settings',
          builder: (_, __) => const Scaffold(body: Text('Settings')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(ProviderScope(
      overrides: [sessionControllerProvider.overrideWith(_DriverSession.new)],
      child: MaterialApp.router(
        theme: AppTheme.light(),
        routerConfig: router,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Verified Driver'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('Toyota Camry · 652-UKW'), findsNothing);
    expect(find.text('4.9 · 25 recommended'), findsNothing);
    expect(find.textContaining('Profile editing unavailable'), findsOneWidget);

    await tester.tap(find.text('Vehicle and application'));
    await tester.pumpAndSettle();
    expect(find.text('Canonical workspace'), findsOneWidget);
  });
}
