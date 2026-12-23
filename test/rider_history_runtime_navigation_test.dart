import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/rider_history_summary_repository.dart';
import 'package:ridex/features/history/presentation/providers/rider_history_summary_provider.dart';
import 'package:ridex/features/history/presentation/providers/rider_canonical_trip_detail_providers.dart';
import 'package:ridex/features/history/presentation/screens/rider_history_runtime_screens.dart';
import 'package:ridex/features/driver_flow/presentation/screens/driver_completion_status_screen.dart';

const _rider = 'a7000000-0000-0000-0000-000000000001';
const _trip = 'a7100000-0000-0000-0000-000000000001';

class _TestSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
        id: _rider,
        name: 'Synthetic Rider',
        email: 'rider@example.invalid',
        role: RideRole.rider,
      ));
}

class _TestDriverSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
        id: 'a7000000-0000-0000-0000-000000000002',
        name: 'Synthetic Driver',
        email: 'driver@example.invalid',
        role: RideRole.driver,
      ));
}

class _FakeHistory implements RiderHistorySummaryReader {
  String? exactRead;
  Future<RiderHistorySummaryPage> Function(RiderHistorySummaryCursor?)? page;
  final row = RiderHistorySummary(
    tripId: _trip,
    version: 2,
    status: DriverTripLifecycleStatus.completed,
    createdAt: DateTime.utc(2026, 11, 26),
    paymentId: null,
    paymentVersion: null,
    paymentMethod: PaymentMethod.cash,
  );

  @override
  Future<RiderHistorySummaryPage> readPage({
    int limit = 20,
    RiderHistorySummaryCursor? cursor,
  }) async =>
      page == null ? RiderHistorySummaryPage(rows: [row]) : await page!(cursor);

  @override
  Future<RiderHistorySummary?> readExactTrip(String tripId) async {
    exactRead = tripId;
    return tripId == _trip ? row : null;
  }
}

void main() {
  testWidgets('Rider loading and failed page can retry with the exact cursor',
      (tester) async {
    final history = _FakeHistory();
    final first = Completer<RiderHistorySummaryPage>();
    final cursor = RiderHistorySummaryCursor(
        createdAt: history.row.createdAt, tripId: _trip);
    final older = RiderHistorySummary(
      tripId: 'a7100000-0000-0000-0000-000000000002',
      version: 3,
      status: DriverTripLifecycleStatus.completed,
      createdAt: history.row.createdAt.subtract(const Duration(days: 1)),
      paymentId: null,
      paymentVersion: null,
      paymentMethod: null,
    );
    var nextAttempts = 0;
    history.page = (passed) async {
      if (passed == null) return first.future;
      expect(passed, same(cursor));
      if (++nextAttempts == 1) throw StateError('transport unavailable');
      return RiderHistorySummaryPage(rows: [older]);
    };
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_TestSession.new),
        riderHistorySummaryRepositoryProvider.overrideWithValue(history),
      ],
      child: const MaterialApp(home: RoleAwareHistoryRoute()),
    ));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    first.complete(
        RiderHistorySummaryPage(rows: [history.row], nextCursor: cursor));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('canonical-history-$_trip')), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('canonical-history-${older.tripId}')),
        findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });

  testWidgets(
      'legacy Driver completion route makes no unverified success claim',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/driver/completed',
      routes: [
        GoRoute(
          path: '/driver/completed',
          builder: (_, __) => const DriverCompletionStatusScreen(tripId: ''),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_TestDriverSession.new),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Trip completion details are unavailable or unverified.'),
      findsOneWidget,
    );
    expect(find.text('Ride finished successfully'), findsNothing);
    expect(find.textContaining('JOD'), findsNothing);
  });

  testWidgets('Driver history does not expose mock trip data', (tester) async {
    final router = GoRouter(
      initialLocation: '/history',
      routes: [
        GoRoute(
          path: '/history',
          builder: (_, __) => const RoleAwareHistoryRoute(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_TestDriverSession.new),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Trip history could not be verified.',
      ),
      findsOneWidget,
    );
    expect(find.text('Downtown to Airport'), findsNothing);
  });

  testWidgets(
    'unavailable Rider history retains the navigation shell',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/history',
        routes: [
          GoRoute(
            path: '/history',
            builder: (_, __) => const RoleAwareHistoryRoute(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionControllerProvider.overrideWith(_TestSession.new),
            riderHistorySummaryRepositoryProvider.overrideWithValue(null),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Trip history could not be verified.'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
    },
  );

  testWidgets(
    'Rider history passes the authorized trip ID from details to support',
    (tester) async {
      final history = _FakeHistory();
      final router = GoRouter(
        initialLocation: '/history',
        routes: [
          GoRoute(
            path: '/history',
            builder: (_, __) => const RoleAwareHistoryRoute(),
          ),
           GoRoute(
             path: '/history/:tripId',
             builder: (_, state) => RoleAwareTripDetailsRoute(
               tripId: state.pathParameters['tripId']!,
             ),
           ),
           GoRoute(
             path: '/rider/profile-help',
             builder: (_, state) => Scaffold(
               body: Text('Support trip: ${state.uri.queryParameters['tripId']}'),
             ),
           ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionControllerProvider.overrideWith(_TestSession.new),
            riderHistorySummaryRepositoryProvider.overrideWithValue(history),
            riderExactCanonicalCashTripProvider(_trip)
                .overrideWith((ref) async => null),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('canonical-history-$_trip')), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('canonical-history-$_trip')));
      await tester.pumpAndSettle();
      expect(history.exactRead, _trip);
      expect(find.text('Completed'), findsOneWidget);
      expect(
        find.text(
           'Cash payment and receipt could not be verified.',
        ),
         findsOneWidget,
       );
       final supportLink = find.byKey(const ValueKey('td-help-link'));
       await tester.ensureVisible(supportLink);
       await tester.tap(supportLink);
       await tester.pumpAndSettle();
       expect(find.text('Support trip: $_trip'), findsOneWidget);
    },
  );
}
