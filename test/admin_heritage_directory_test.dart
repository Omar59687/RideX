import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/providers/admin_directory_provider.dart';
import 'package:ridex/core/providers/admin_operations_provider.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/admin_directory/admin_directory_contract.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/admin_operations_fixture.dart';
import 'helpers/admin_directory_fixture.dart';

Future<void> _route(
  WidgetTester tester,
  String path,
  AdminDirectoryFixture directory,
  Future<void> Function() verify, {
  AdminFixtureSession? session,
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(800, 1500);
  tester.view.devicePixelRatio = 1;
  final container = ProviderContainer(
    overrides: [
      sessionControllerProvider.overrideWith(
        () => session ?? AdminFixtureSession(),
      ),
      adminDirectoryProvider.overrideWithValue(directory),
      adminOperationsReaderProvider.overrideWithValue(AdminOperationsFixture()),
    ],
  );
  final router = container.read(appRouterProvider);
  try {
    router.go(path);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: locale,
          theme: brightness == Brightness.light
              ? AppTheme.light(locale: locale)
              : AppTheme.dark(locale: locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await verify();
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    await tester.pump();
  }
}

void main() {
  for (final path in [
    '/admin/manage',
    '/admin/riders',
    '/admin/drivers',
    '/admin/applications',
    '/admin/account',
  ]) {
    test('Admin-only guard for $path', () {
      expect(
        redirectForLocation(path, const SessionState.unauthenticated()),
        '/sign-in',
      );
      expect(
        redirectForLocation(path, SessionState.fromUser(MockData.demoRider)),
        '/rider/home',
      );
      expect(
        redirectForLocation(path, SessionState.fromUser(MockData.demoDriver)),
        '/driver/home',
      );
    });
  }

  testWidgets(
    'Manage opens the production Rider directory and filters results',
    (tester) async {
      final directory = AdminDirectoryFixture();
      await _route(tester, '/admin/manage', directory, () async {
        expect(find.text('1,248 Registered'), findsOneWidget);
        await tester.tap(find.text('Riders').first);
        await tester.pumpAndSettle();
        expect(find.text('Rider One'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, 'Rider');
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        expect(directory.reads.last, (
          AdminDirectoryRole.rider,
          'all',
          'Rider',
        ));
        await tester.tap(find.text('Suspended'));
        await tester.pumpAndSettle();
        expect(directory.reads.last.$2, 'suspended');
      });
    },
  );

  testWidgets(
    'Driver status filters remain available without horizontal scrolling',
    (tester) async {
      final directory = AdminDirectoryFixture();
      await _route(tester, '/admin/drivers', directory, () async {
        expect(find.text('✓ Approved'), findsOneWidget);
        await tester.tap(find.text('More'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reserved'));
        await tester.pumpAndSettle();
        expect(directory.reads.last.$2, 'reserved');
        expect(find.text('Reserved'), findsOneWidget);
        await tester.tap(find.text('All'));
        await tester.pumpAndSettle();
        expect(directory.reads.last.$2, 'all');
      });
    },
  );

  testWidgets(
    'Suspension requires a reason and carries the displayed version',
    (tester) async {
      final directory = AdminDirectoryFixture();
      await _route(tester, '/admin/drivers', directory, () async {
        await tester.tap(find.text('Driver One'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Suspend account'));
        await tester.pumpAndSettle();
        expect(directory.blocks, isEmpty);
        await tester.enterText(find.byType(TextField).last, 'Policy review');
        await tester.pump();
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(directory.blocks.single, (
          adminDirectoryPerson(AdminDirectoryRole.driver).id,
          3,
          true,
          'Policy review',
        ));
        expect(find.textContaining('Change confirmed'), findsOneWidget);
      });
    },
  );

  testWidgets(
    'Application rejection uses the reviewed ID, version and reason',
    (tester) async {
      final directory = AdminDirectoryFixture();
      await _route(tester, '/admin/applications', directory, () async {
        await tester.tap(find.text('Applicant One'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reject application'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Incomplete');
        await tester.pump();
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(directory.reviews.single, (
          directory.application.driverUserId,
          4,
          'reject',
          'Incomplete',
        ));
      });
    },
  );

  testWidgets('Revoked session does not display a late directory response', (
    tester,
  ) async {
    final session = AdminFixtureSession();
    final directory = AdminDirectoryFixture()
      ..pending = Completer<AdminDirectoryPage>();
    await _route(tester, '/admin/riders', directory, () async {
      directory.isCurrent = false;
      session.revoke();
      await tester.pump();
      directory.pending!.complete(
        AdminDirectoryPage(
            [adminDirectoryPerson(AdminDirectoryRole.rider)], {}, null),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rider One'), findsNothing);
    }, session: session);
  });

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    for (final brightness in Brightness.values) {
      testWidgets('Directory ${locale.languageCode} ${brightness.name}', (
        tester,
      ) async {
        await _route(
          tester,
          '/admin/drivers',
          AdminDirectoryFixture(),
          () async {
            final context = tester.element(find.text('Driver One'));
            expect(
              Directionality.of(context),
              locale.languageCode == 'ar'
                  ? TextDirection.rtl
                  : TextDirection.ltr,
            );
            expect(Theme.of(context).brightness, brightness);
          },
          locale: locale,
          brightness: brightness,
        );
      });
    }
  }
}
