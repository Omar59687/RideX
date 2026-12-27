import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/history/presentation/providers/driver_trip_history_provider.dart';
import 'package:ridex/features/history/presentation/screens/rider_history_runtime_screens.dart';

const _driver = 'a9000000-0000-0000-0000-000000000001';
const _trip = 'a9100000-0000-0000-0000-000000000001';

class _DriverSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
        id: _driver,
        name: 'Synthetic Driver',
        email: 'driver@example.invalid',
        role: RideRole.driver,
        driverApprovalStatus: DriverApprovalStatus.approved,
      ));
}

final class _HistoryReader implements DriverTripHistoryReader {
  _HistoryReader({this.rows = const [], this.detail});

  final List<DriverTripHistoryTrip> rows;
  final DriverTripHistoryTrip? detail;
  final exactIds = <String>[];
  Future<DriverTripHistoryPage> Function(DriverTripHistoryCursor?)? page;

  @override
  Future<DriverTripHistoryPage> readPage({
    int limit = 20,
    DriverTripHistoryCursor? cursor,
  }) async =>
      page == null
          ? DriverTripHistoryPage(trips: rows, nextCursor: null)
          : await page!(cursor);

  @override
  Future<DriverTripHistoryTrip?> readExactTrip(String tripId) async {
    exactIds.add(tripId);
    return tripId == _trip ? detail : null;
  }
}

DriverTripHistoryTrip _tripRow() => DriverTripHistoryTrip(
      tripId: _trip,
      driverId: _driver,
      version: 4,
      status: DriverTripLifecycleStatus.completed,
      createdAt: DateTime.utc(2026, 11, 28, 10),
      updatedAt: DateTime.utc(2026, 11, 28, 11),
      pickup: const DriverHistoryLocation(
        latitude: 31.95,
        longitude: 35.93,
        label: 'Exact saved pickup',
      ),
      destination: const DriverHistoryLocation(
        latitude: 31.96,
        longitude: 35.94,
      ),
      stops: const [
        DriverTripHistoryStop(
          sequence: 1,
          location: DriverHistoryLocation(
            latitude: 31.955,
            longitude: 35.935,
            label: 'Exact saved stop',
          ),
        ),
      ],
    );

void main() {
  testWidgets('Driver retries a failed page and preserves its verified rows',
      (tester) async {
    final trip = _tripRow();
    final cursor =
        DriverTripHistoryCursor(createdAt: trip.createdAt, tripId: trip.tripId);
    final reader = _HistoryReader();
    var attempts = 0;
    reader.page = (passed) async {
      if (passed == null) {
        return DriverTripHistoryPage(trips: [trip], nextCursor: cursor);
      }
      expect(passed, same(cursor));
      if (++attempts == 1) throw StateError('transport unavailable');
      return DriverTripHistoryPage(trips: [], nextCursor: null);
    };
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(reader, router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('driver-history-$_trip')), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.byKey(const ValueKey('driver-history-$_trip')), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });

  testWidgets(
      'Driver opens exact authorized Trip details and returns to History',
      (tester) async {
    final reader = _HistoryReader(rows: [_tripRow()], detail: _tripRow());
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(reader, router));
    await tester.pumpAndSettle();

    expect(find.textContaining('Exact saved pickup'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('driver-history-$_trip')));
    await tester.pumpAndSettle();

    expect(reader.exactIds, [_trip]);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Exact saved pickup'), findsOneWidget);
    expect(find.text('Exact saved stop'), findsOneWidget);
    expect(find.text('31.96, 35.94'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('trip-details-open-google-maps')),
      findsOneWidget,
    );
    expect(find.text('Open in Google Maps'), findsOneWidget);
    expect(find.textContaining('JOD'), findsNothing);
    expect(find.textContaining('Payment'), findsNothing);
    expect(find.textContaining('Receipt'), findsNothing);
    expect(find.text('Get help with this ride'), findsNothing);

    await tester.tap(find.byTooltip('Trip history'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('driver-history-$_trip')), findsOneWidget);
  });

  testWidgets('empty canonical Driver history has a real empty state',
      (tester) async {
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(_app(_HistoryReader(), router));
    await tester.pumpAndSettle();

    expect(find.text('No trips found.'), findsOneWidget);
    expect(find.text('Driver trip history is unavailable'), findsNothing);
  });
}

GoRouter _router() => GoRouter(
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
          path: '/driver/home',
          builder: (_, __) => const Scaffold(body: Text('Driver home')),
        ),
      ],
    );

Widget _app(_HistoryReader reader, GoRouter router) => ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_DriverSession.new),
        driverTripHistoryRepositoryProvider.overrideWithValue(reader),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
