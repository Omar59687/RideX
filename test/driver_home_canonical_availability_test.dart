import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_home/presentation/providers/canonical_home_availability.dart';
import 'package:ridex/features/driver_home/presentation/screens/driver_home_screen.dart';

import 'package:ridex/core/providers/driver_tracking_providers.dart';
import 'package:ridex/core/services/driver_location/driver_tracking_connection.dart';

class _Connection extends NoopDriverTrackingConnection {
  final signals = StreamController<DriverTrackingConnectionEvent>.broadcast();
  @override
  Stream<DriverTrackingConnectionEvent> get events => signals.stream;
}

class _Session extends SessionController {
  _Session(this.user);
  final AppUser user;
  @override
  SessionState build() => SessionState.fromUser(user);
}

class _Repository implements HomeAvailabilityRepository {
  _Repository(this.snapshot);
  HomeAvailabilitySnapshot snapshot;
  final calls = <(String, String, bool, int)>[];
  Completer<void>? gate;
  Object? readError;
  @override
  Future<HomeAvailabilitySnapshot> read(String id) async {
    if (readError != null) throw readError!;
    return snapshot;
  }

  @override
  Future<void> set(String id, String vehicle, bool online, int version) async {
    calls.add((id, vehicle, online, version));
    await gate?.future;
  }
}

void main() {
  const user = AppUser(
      id: 'driver-a',
      name: 'Driver',
      email: 'driver@example.test',
      role: RideRole.driver,
      driverApprovalStatus: DriverApprovalStatus.approved);
  const offline = HomeAvailabilitySnapshot(
      state: DriverAvailabilityState.offline,
      version: 4,
      eligibleVehicleId: 'vehicle-a');
  const available = HomeAvailabilitySnapshot(
      state: DriverAvailabilityState.available,
      version: 5,
      vehicleId: 'vehicle-a',
      eligibleVehicleId: 'vehicle-a');
  Future<void> pump(WidgetTester tester, _Repository repository,
      {AppUser currentUser = user,
      _Connection? connection,
      bool mockOnline = true}) async {
    tester.view.physicalSize = const Size(800, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          if (connection != null)
            driverTrackingConnectionProvider.overrideWithValue(connection),
          sessionControllerProvider.overrideWith(() => _Session(currentUser)),
          homeAvailabilityRepositoryProvider.overrideWith((ref) => repository),
          driverOnlineProvider.overrideWith((ref) => mockOnline),
        ],
        child: MaterialApp(
            theme: AppTheme.light(), home: const DriverHomeScreen())));
    await tester.pumpAndSettle();
  }

  testWidgets('Driver Home renders canonical Offline despite mock Online',
      (tester) async {
    final repo = _Repository(offline);
    await pump(tester, repo);
    expect(find.text('You are offline'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    final switchTile =
        tester.widget<SwitchListTile>(find.byType(SwitchListTile).first);
    expect(switchTile.value, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'resume and reconnect reload canonical trip state without writing',
      (tester) async {
    final connection = _Connection();
    addTearDown(connection.signals.close);
    final repo = _Repository(offline);
    await pump(tester, repo, connection: connection);
    repo.snapshot = available;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('You are online'), findsOneWidget);
    repo.snapshot = const HomeAvailabilitySnapshot(
        state: DriverAvailabilityState.onTrip,
        version: 6,
        vehicleId: 'vehicle-a',
        eligibleVehicleId: 'vehicle-a');
    connection.signals.add(const DriverTrackingConnectionEvent(
        DriverTrackingConnectionStatus.subscribed, 2));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('On trip'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets('canonical Available renders Online', (tester) async {
    await pump(tester, _Repository(available));
    expect(find.text('You are online'), findsOneWidget);
    expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
        isTrue);
  });

  testWidgets(
      'authenticated Home does not render fabricated earnings or demo offers',
      (tester) async {
    await pump(tester, _Repository(available));
    expect(find.text('Incoming offers'), findsOneWidget);
    expect(find.text('Offers require a verified, approved Driver session.'),
        findsOneWidget);
    expect(find.text('Demo incoming trip'), findsNothing);
    expect(find.text('34.50 JOD'), findsNothing);
    expect(find.text('6 trips'), findsNothing);
    expect(find.byKey(const ValueKey('driver-canonical-active-vehicle')),
        findsOneWidget);
  });

  testWidgets(
      'switch calls canonical mutation with identity, vehicle and version',
      (tester) async {
    final repo = _Repository(offline);
    await pump(tester, repo);
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    expect(repo.calls, [('driver-a', 'vehicle-a', true, 4)]);
  });

  testWidgets('missing vehicle prevents online transition', (tester) async {
    final repo = _Repository(const HomeAvailabilitySnapshot(
        state: DriverAvailabilityState.offline, version: 4));
    await pump(tester, repo);
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pump();
    expect(repo.calls, isEmpty);
  });

  testWidgets('unapproved Driver cannot go online', (tester) async {
    final repo = _Repository(offline);
    await pump(tester, repo,
        currentUser: const AppUser(
            id: 'driver-a',
            name: 'Driver',
            email: 'd@test',
            role: RideRole.driver,
            driverApprovalStatus: DriverApprovalStatus.pending));
    expect(
        tester
            .widget<SwitchListTile>(find.byType(SwitchListTile).first)
            .onChanged,
        isNull);
  });

  for (final state in [
    DriverAvailabilityState.reserved,
    DriverAvailabilityState.onTrip
  ]) {
    testWidgets('$state disables invalid transition', (tester) async {
      final repo = _Repository(HomeAvailabilitySnapshot(
          state: state,
          version: 4,
          vehicleId: 'vehicle-a',
          eligibleVehicleId: 'vehicle-a'));
      await pump(tester, repo);
      expect(
          tester
              .widget<SwitchListTile>(find.byType(SwitchListTile).first)
              .onChanged,
          isNull);
      expect(repo.calls, isEmpty);
    });
  }

  testWidgets('pending mutation prevents duplicate requests', (tester) async {
    final repo = _Repository(offline)..gate = Completer<void>();
    await pump(tester, repo);
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pump();
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pump();
    expect(repo.calls, hasLength(1));
    repo.gate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('unavailable state never renders Online', (tester) async {
    final repo = _Repository(offline)..readError = StateError('unavailable');
    await pump(tester, repo);
    expect(find.text('You are online'), findsNothing);
    expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
        isFalse);
  });
}
