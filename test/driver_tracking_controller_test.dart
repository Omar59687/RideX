import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/errors/driver_location_exception.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/driver_location.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/providers/driver_tracking_providers.dart';
import 'package:ridex/core/providers/diagnostics_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/repositories/driver_location_repository.dart';
import 'package:ridex/core/services/driver_location/driver_gps_stream_service.dart';
import 'package:ridex/core/services/driver_location/driver_tracking_connection.dart';

import 'helpers/recording_error_reporter.dart';

void main() {
  final startTime = DateTime.utc(2026, 9, 17, 10);

  late FakeTrackingRepository repository;
  late FakeDriverGpsStreamService gps;
  late FakeDriverTrackingLifecycle lifecycle;
  late FakeDriverTrackingConnection connection;
  late FakeDriverTrackingSessionMonitor sessionMonitor;
  late RecordingAppErrorReporter reporter;
  late ProviderContainer container;
  late ProviderSubscription<DriverTrackingState> keepAlive;
  late DateTime currentTime;

  setUp(() {
    currentTime = startTime.add(const Duration(minutes: 2));
    repository = FakeTrackingRepository();
    gps = FakeDriverGpsStreamService();
    lifecycle = FakeDriverTrackingLifecycle();
    connection = FakeDriverTrackingConnection();
    sessionMonitor = FakeDriverTrackingSessionMonitor();
    reporter = RecordingAppErrorReporter();
    container = ProviderContainer(
      overrides: [
        driverLocationRepositoryProvider.overrideWithValue(repository),
        driverGpsStreamServiceProvider.overrideWithValue(gps),
        driverTrackingLifecycleProvider.overrideWithValue(lifecycle),
        driverTrackingConnectionProvider.overrideWithValue(connection),
        driverTrackingSessionMonitorProvider.overrideWithValue(sessionMonitor),
        appErrorReporterProvider.overrideWithValue(reporter),
        driverTrackingClockProvider.overrideWithValue(
          () => currentTime,
        ),
      ],
    );
    keepAlive = container.listen(driverTrackingControllerProvider, (_, __) {});
  });

  tearDown(() async {
    await container.read(driverTrackingControllerProvider.notifier).stop();
    keepAlive.close();
    container.dispose();
    await sessionMonitor.dispose();
  });

  test('does not start when canonical availability is ineligible', () async {
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.offline,
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);

    await controller.start();

    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.unavailable);
    expect(repository.latestCount, 0);
    expect(gps.listenCount, 0);
  });

  test('starts after canonical reads and stops the owned stream', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);

    await controller.start();
    expect(repository.availabilityCount, 1);
    expect(repository.latestCount, 1);
    expect(gps.listenCount, 1);
    expect(gps.configurations.single, same(DriverGpsTrackingConfig.available));
    expect(gps.maxActiveSubscriptions, 1);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.sharing);

    await controller.stop();

    expect(gps.cancelCount, 1);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.stopped);
  });

  test('cleanup failures are reported without breaking Stop state', () async {
    final error = StateError(rawErrorCanary);
    connection.disconnectError = error;
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();

    await controller.stop();

    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.stopped);
    expect(reporter.reports.single.error, same(error));
  });

  test('connection startup failure cancels the foreground stream', () async {
    connection.connectError = StateError('connection failed');
    final controller =
        container.read(driverTrackingControllerProvider.notifier);

    await controller.start();

    final state = container.read(driverTrackingControllerProvider);
    expect(state.status, DriverTrackingStatus.unavailable);
    expect(state.failure, DriverLocationFailure.networkFailure);
    expect(gps.cancelCount, 1);
    expect(connection.disconnectCount, 1);
  });

  test('raw tracking failures are reported but never exposed in state',
      () async {
    final error = StateError(rawErrorCanary);
    connection.connectError = error;
    final controller =
        container.read(driverTrackingControllerProvider.notifier);

    await controller.start();

    final state = container.read(driverTrackingControllerProvider);
    expect(state.failure, DriverLocationFailure.networkFailure);
    expect(state.toString(), isNot(contains(rawErrorCanary)));
    expect(reporter.reports.single.error, same(error));
  });

  test('includes the canonical active trip when publishing onTrip fixes',
      () async {
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);

    await controller.start();
    expect(
      gps.configurations.single,
      same(DriverGpsTrackingConfig.activeTrip),
    );
    gps.add(_fix(startTime.add(const Duration(seconds: 1))));
    await repository.waitForPublishes(1);

    expect(repository.published.single.tripId, 'trip-1');
  });

  test('stop invalidates a pending start before it can open a stream',
      () async {
    final availability = Completer<DriverAvailability?>();
    repository.availabilityResult = availability.future;
    final controller =
        container.read(driverTrackingControllerProvider.notifier);

    final start = controller.start();
    await Future<void>.delayed(Duration.zero);
    await controller.stop();
    availability.complete(repository.availability);
    await start;

    expect(gps.listenCount, 0);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.stopped);
  });

  test('ignores duplicate starts and owns one stream', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);

    await Future.wait([controller.start(), controller.start()]);

    expect(repository.availabilityCount, 1);
    expect(repository.latestCount, 1);
    expect(gps.listenCount, 1);
    expect(gps.maxActiveSubscriptions, 1);
  });

  test('uses reserved tracking while canonically reserved', () async {
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.reserved,
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);

    await controller.start();

    expect(gps.configurations.single, same(DriverGpsTrackingConfig.reserved));
  });

  test(
      'stationary fresh 7-20m fixes keep publishing for three minutes after a 6m baseline',
      () async {
    currentTime = startTime;
    repository.latest = _saved(4, startTime);
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    for (var tick = 1; tick <= 9; tick++) {
      currentTime = startTime.add(Duration(seconds: tick * 20));
      final fix =
          _fix(currentTime, accuracyMeters: [7.0, 12.0, 20.0][(tick - 1) % 3]);
      gps.add(fix);
      await repository.waitForPublishes(tick);
      await flush(2);
      final state = container.read(driverTrackingControllerProvider);
      expect(repository.published.last.recordedAt, currentTime);
      expect(repository.published.last.sequence, 4 + tick);
      expect(state.hasMatchingQualityAt(currentTime), isTrue);
      expect(state.latestConfirmedLocation!.point.accuracyMeters,
          fix.point.accuracyMeters);
      expect(currentTime.difference(state.latestConfirmedLocation!.recordedAt),
          Duration.zero);
      expect(currentTime.difference(state.latestConfirmedLocation!.receivedAt),
          Duration.zero);
    }
    expect(repository.maxConcurrentPublishes, 1);
  });

  test('accepts available fixes no more often than every 10 seconds', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final first = _fix(startTime.add(const Duration(seconds: 1)));
    final tooSoon = _fix(
      startTime.add(const Duration(seconds: 10)),
      latitude: 31.964158,
    );
    final due = _fix(
      startTime.add(const Duration(seconds: 11)),
      latitude: 31.965158,
    );

    gps.add(first);
    await repository.waitForPublishes(1);
    gps.add(tooSoon);
    await flush(2);
    expect(repository.publishAttempts, 1);
    gps.add(due);
    await repository.waitForPublishes(2);

    expect(repository.published.map((sample) => sample.recordedAt), [
      first.recordedAt,
      due.recordedAt,
    ]);
  });

  test('accepts onTrip fixes no more often than every 5 seconds', () async {
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final first = _fix(startTime.add(const Duration(seconds: 1)));
    final tooSoon = _fix(
      startTime.add(const Duration(seconds: 5)),
      latitude: 31.963258,
    );
    final due = _fix(
      startTime.add(const Duration(seconds: 6)),
      latitude: 31.963358,
    );

    gps.add(first);
    await repository.waitForPublishes(1);
    gps.add(tooSoon);
    await flush(2);
    expect(repository.publishAttempts, 1);
    gps.add(due);
    await repository.waitForPublishes(2);

    expect(repository.published.map((sample) => sample.recordedAt), [
      first.recordedAt,
      due.recordedAt,
    ]);
  });

  test('replaces available tracking with one reserved stream', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.reserved,
    );

    await controller.synchronizeCanonicalState();

    expect(repository.availabilityCount, 2);
    expect(gps.configurations, [
      DriverGpsTrackingConfig.available,
      DriverGpsTrackingConfig.reserved,
    ]);
    expect(gps.listenCount, 2);
    expect(gps.cancelCount, 1);
    expect(gps.maxActiveSubscriptions, 1);
  });

  test('runs a pending canonical sync after initial start completes', () async {
    final availability = Completer<DriverAvailability?>();
    final latest = Completer<SavedDriverLocation?>();
    repository.availabilityResult = availability.future;
    repository.latestResult = latest.future;
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    final start = controller.start();
    await flush();
    availability.complete(
      const DriverAvailability(state: DriverAvailabilityState.available),
    );
    await flush(2);
    repository.availabilityResult = null;
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );

    await controller.synchronizeCanonicalState();
    repository.latestResult = null;
    latest.complete(null);
    await start;
    await flush(4);

    expect(repository.availabilityCount, 2);
    expect(gps.configurations, [
      DriverGpsTrackingConfig.available,
      DriverGpsTrackingConfig.activeTrip,
    ]);
    expect(gps.maxActiveSubscriptions, 1);
  });

  test('replaces available tracking with one active-trip stream', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );

    await controller.synchronizeCanonicalState();

    expect(gps.configurations, [
      same(DriverGpsTrackingConfig.available),
      same(DriverGpsTrackingConfig.activeTrip),
    ]);
    expect(gps.cancelCount, 1);
    expect(gps.maxActiveSubscriptions, 1);
    expect(connection.connectCount, 1);

    gps.add(_fix(startTime.add(const Duration(seconds: 1))));
    await repository.waitForPublishes(1);
    expect(repository.published.single.tripId, 'trip-1');
  });

  test('replaces active-trip tracking with one available stream', () async {
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.available,
    );

    await controller.synchronizeCanonicalState();

    expect(gps.configurations, [
      same(DriverGpsTrackingConfig.activeTrip),
      same(DriverGpsTrackingConfig.available),
    ]);
    expect(gps.cancelCount, 1);
    expect(gps.maxActiveSubscriptions, 1);
    expect(connection.connectCount, 1);
  });

  test('coalesces concurrent syncs with one trailing canonical read', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final availability = Completer<DriverAvailability?>();
    repository.availabilityResult = availability.future;

    final first = controller.synchronizeCanonicalState();
    final second = controller.synchronizeCanonicalState();
    await flush();
    availability.complete(
      const DriverAvailability(
        state: DriverAvailabilityState.onTrip,
        activeTripId: 'trip-1',
      ),
    );
    repository.availabilityResult = null;
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.reserved,
    );
    await Future.wait([first, second]);

    expect(repository.availabilityCount, 3);
    expect(gps.configurations, [
      DriverGpsTrackingConfig.available,
      DriverGpsTrackingConfig.activeTrip,
      DriverGpsTrackingConfig.reserved,
    ]);
    expect(gps.listenCount, 3);
    expect(gps.maxActiveSubscriptions, 1);
  });

  test('queues a trailing canonical sync while replacing the stream', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );
    final cancellation = Completer<void>();
    gps.cancelGate = cancellation.future;

    final first = controller.synchronizeCanonicalState();
    await flush(2);
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.reserved,
    );
    final second = controller.synchronizeCanonicalState();
    cancellation.complete();
    await Future.wait([first, second]);

    expect(repository.availabilityCount, 3);
    expect(gps.configurations, [
      DriverGpsTrackingConfig.available,
      DriverGpsTrackingConfig.activeTrip,
      DriverGpsTrackingConfig.reserved,
    ]);
    expect(gps.maxActiveSubscriptions, 1);
  });

  test('defers reconnect recovery until canonical sync completes', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final availability = Completer<DriverAvailability?>();
    repository.availabilityResult = availability.future;
    final synchronization = controller.synchronizeCanonicalState();
    await flush();

    connection.emit(DriverTrackingConnectionStatus.channelError);
    connection.emit(DriverTrackingConnectionStatus.subscribed);
    await flush(2);
    repository.availabilityResult = null;
    availability.complete(repository.availability);
    await synchronization;
    await flush(5);

    expect(repository.availabilityCount, 3);
    expect(repository.latestCount, 2);
    expect(gps.listenCount, 2);
    expect(gps.maxActiveSubscriptions, 1);
    expect(connection.connectCount, 2);
  });

  test('runs a pending canonical sync after recovery completes', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final availability = Completer<DriverAvailability?>();
    repository.availabilityResult = availability.future;
    final recovery = controller.recoverAfterConnectivity();
    await flush(2);

    await controller.synchronizeCanonicalState();
    repository.availabilityResult = null;
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );
    availability.complete(
      const DriverAvailability(state: DriverAvailabilityState.available),
    );
    await recovery;
    await flush(4);

    expect(repository.availabilityCount, 3);
    expect(repository.latestCount, 2);
    expect(gps.configurations, [
      DriverGpsTrackingConfig.available,
      DriverGpsTrackingConfig.available,
      DriverGpsTrackingConfig.activeTrip,
    ]);
    expect(gps.maxActiveSubscriptions, 1);
  });

  test('offline canonical state stops all tracking resources', () async {
    repository.latest = _saved(4, startTime);
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.offline,
    );

    await controller.synchronizeCanonicalState();

    expect(gps.listenCount, 1);
    expect(gps.cancelCount, 1);
    expect(gps.activeSubscriptions, 0);
    expect(connection.disconnectCount, 1);
    final state = container.read(driverTrackingControllerProvider);
    expect(state.status, DriverTrackingStatus.unavailable);
    expect(state.failure, DriverLocationFailure.ineligible);
    expect(state.latestConfirmedAt, startTime);
  });

  test('missing canonical state stops all tracking resources', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = null;

    await controller.synchronizeCanonicalState();

    expect(gps.cancelCount, 1);
    expect(gps.activeSubscriptions, 0);
    expect(connection.disconnectCount, 1);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.unavailable);
  });

  test('eligible canonical state restarts after offline stop', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.offline,
    );
    await controller.synchronizeCanonicalState();
    repository.latest = _saved(4, startTime.add(const Duration(seconds: 1)));
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.available,
    );

    await controller.synchronizeCanonicalState();

    expect(repository.availabilityCount, 3);
    expect(repository.latestCount, 2);
    expect(gps.listenCount, 2);
    expect(gps.cancelCount, 1);
    expect(gps.activeSubscriptions, 1);
    expect(gps.maxActiveSubscriptions, 1);
    expect(connection.connectCount, 2);
    expect(connection.disconnectCount, 1);
    final state = container.read(driverTrackingControllerProvider);
    expect(state.status, DriverTrackingStatus.sharing);
    expect(state.nextSequence, 5);
    expect(
      state.latestConfirmedAt,
      startTime.add(const Duration(seconds: 1)),
    );
  });

  test('onTrip state restarts with active-trip publishing after offline stop',
      () async {
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.offline,
    );
    await controller.synchronizeCanonicalState();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-2',
    );

    await controller.synchronizeCanonicalState();
    gps.add(_fix(startTime.add(const Duration(seconds: 1))));
    await repository.waitForPublishes(1);

    expect(gps.configurations, [
      DriverGpsTrackingConfig.activeTrip,
      DriverGpsTrackingConfig.activeTrip,
    ]);
    expect(gps.maxActiveSubscriptions, 1);
    expect(repository.published.single.tripId, 'trip-2');
  });

  test('foreground return stays stopped while canonical state is offline',
      () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.offline,
    );
    await controller.synchronizeCanonicalState();

    lifecycle.emit(DriverTrackingLifecycleState.background);
    await flush();
    lifecycle.emit(DriverTrackingLifecycleState.foreground);
    await flush(3);

    expect(gps.listenCount, 1);
    expect(gps.activeSubscriptions, 0);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.unavailable);

    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.reserved,
    );
    await controller.synchronizeCanonicalState();

    expect(gps.listenCount, 2);
    expect(gps.activeSubscriptions, 1);
    expect(gps.maxActiveSubscriptions, 1);
  });

  test('explicit Stop prevents canonical state from restarting tracking',
      () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    await controller.stop();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );

    await controller.synchronizeCanonicalState();

    expect(gps.listenCount, 1);
    expect(gps.activeSubscriptions, 0);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.stopped);
  });

  test('rapid offline to eligible sync restarts only one stream', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.offline,
    );
    final cancellation = Completer<void>();
    gps.cancelGate = cancellation.future;

    final offline = controller.synchronizeCanonicalState();
    await flush(2);
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );
    final eligible = controller.synchronizeCanonicalState();
    cancellation.complete();
    await Future.wait([offline, eligible]);

    expect(repository.availabilityCount, 3);
    expect(gps.listenCount, 2);
    expect(gps.activeSubscriptions, 1);
    expect(gps.maxActiveSubscriptions, 1);
    expect(connection.connectCount, 2);
    expect(connection.disconnectCount, 1);
    expect(gps.configurations.last, same(DriverGpsTrackingConfig.activeTrip));
  });

  test('exposes replacement failure and allows a later canonical retry',
      () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );
    gps.foregroundError = StateError('provider');

    await controller.synchronizeCanonicalState();

    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.unavailable);
    expect(gps.activeSubscriptions, 0);

    gps.foregroundError = null;
    await controller.synchronizeCanonicalState();

    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.sharing);
    expect(gps.activeSubscriptions, 1);
    expect(gps.maxActiveSubscriptions, 1);
    expect(gps.configurations.last, same(DriverGpsTrackingConfig.activeTrip));
  });

  test('publishes valid fixes sequentially after the saved maximum', () async {
    repository.latest = _saved(7, startTime);
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final first = _fix(
      startTime.add(const Duration(seconds: 30)),
      latitude: 31.964158,
    );
    final second = _fix(
      startTime.add(const Duration(seconds: 60)),
      latitude: 31.965158,
    );

    gps.add(first);
    await repository.waitForAttempts(1);
    gps.add(second);
    await repository.waitForPublishes(2);

    expect(repository.published.map((sample) => sample.sequence), [8, 9]);
    expect(repository.maxConcurrentPublishes, 1);
  });

  test('ignores missing-accuracy and stale fixes', () async {
    repository.latest = _saved(3, startTime);
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final missingAccuracy = DriverLocationFix(
      point: LocationPoint(latitude: 1, longitude: 2),
      recordedAt: startTime.add(const Duration(seconds: 1)),
    );

    gps.add(missingAccuracy);
    gps.add(_fix(startTime));
    await flush(2);

    expect(repository.publishAttempts, 0);
    expect(container.read(driverTrackingControllerProvider).latestConfirmedAt,
        startTime);

    gps.add(_fix(
      startTime.add(const Duration(seconds: 30)),
      latitude: 31.964158,
    ));
    await repository.waitForPublishes(1);

    expect(repository.published.map((sample) => sample.sequence), [4]);
  });

  test('expired and future readings preserve canonical state until recovery',
      () async {
    repository.latest = _saved(4, startTime);
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();

    gps.add(_fix(startTime.subtract(const Duration(minutes: 14))));
    gps.add(_fix(startTime.add(const Duration(minutes: 8))));
    await flush(2);

    expect(repository.publishAttempts, 0);
    expect(container.read(driverTrackingControllerProvider).latestConfirmedAt,
        startTime);

    final recovered = _fix(
      startTime.add(const Duration(minutes: 3)),
      latitude: 31.964158,
    );
    gps.add(recovered);
    await repository.waitForPublishes(1);

    expect(repository.published.single.recordedAt, recovered.recordedAt);
    expect(repository.published.single.sequence, 5);
  });

  test('temporary inaccuracy cannot replace the last valid canonical fix',
      () async {
    repository.latest = _saved(4, startTime);
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();

    gps.add(_fix(
      startTime.add(const Duration(seconds: 30)),
      latitude: 31.964158,
      accuracyMeters: 500,
    ));
    await flush(2);

    expect(repository.publishAttempts, 0);
    expect(container.read(driverTrackingControllerProvider).latestConfirmedAt,
        startTime);

    final recovered = _fix(
      startTime.add(const Duration(seconds: 60)),
      latitude: 31.964158,
    );
    gps.add(recovered);
    await repository.waitForPublishes(1);

    expect(repository.published.single.recordedAt, recovered.recordedAt);
    expect(repository.published.single.point.accuracyMeters, 6);
  });

  test('ignores a fix with the same timestamp as the latest accepted fix',
      () async {
    repository.latest = _saved(3, startTime);
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();

    gps.add(_fix(startTime));
    await Future<void>.delayed(Duration.zero);

    expect(repository.publishAttempts, 0);
    expect(repository.published, isEmpty);
  });

  test('does not publish duplicate observations', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();

    gps.add(_fix(startTime.add(const Duration(seconds: 1))));
    await repository.waitForPublishes(1);
    gps.add(_fix(startTime.add(const Duration(seconds: 1))));
    await flush(2);

    expect(repository.publishAttempts, 1);
    expect(repository.published, hasLength(1));
  });

  test('suppresses available jitter but permits a bounded heartbeat', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final first = _fix(startTime.add(const Duration(seconds: 1)));
    final heartbeat = _fix(startTime.add(const Duration(seconds: 16)));

    gps.add(first);
    await repository.waitForPublishes(1);
    gps.add(_fix(
      startTime.add(const Duration(seconds: 5)),
      accuracyMeters: 12,
      headingDegrees: 180,
      speedMetersPerSecond: 8,
    ));
    gps.add(_fix(
      startTime.add(const Duration(seconds: 11)),
      latitude: 31.963358,
    ));
    await flush(2);

    expect(repository.publishAttempts, 1);
    expect(repository.availabilityCount, 1);
    expect(repository.latestCount, 1);

    gps.add(heartbeat);
    await repository.waitForPublishes(2);

    expect(repository.published.map((sample) => sample.recordedAt), [
      first.recordedAt,
      heartbeat.recordedAt,
    ]);
  });

  test('preserves meaningful active-trip movement updates', () async {
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final first = _fix(startTime.add(const Duration(seconds: 1)));
    final moved = _fix(
      startTime.add(const Duration(seconds: 11)),
      latitude: 31.963258,
    );

    gps.add(first);
    await repository.waitForPublishes(1);
    gps.add(_fix(
      startTime.add(const Duration(seconds: 6)),
      latitude: 31.963208,
    ));
    await flush(2);
    expect(repository.publishAttempts, 1);
    gps.add(moved);
    await repository.waitForPublishes(2);

    expect(repository.published.map((sample) => sample.recordedAt), [
      first.recordedAt,
      moved.recordedAt,
    ]);
    expect(repository.published.last.tripId, 'trip-1');
  });

  test('coalesces queued fixes to the latest location', () async {
    final publishGate = Completer<void>();
    repository.publishGate = publishGate.future;
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();

    final first = _fix(
      startTime.add(const Duration(seconds: 1)),
      latitude: 31.963158,
    );
    final second = _fix(
      startTime.add(const Duration(seconds: 31)),
      latitude: 31.964158,
    );
    final latest = _fix(
      startTime.add(const Duration(seconds: 61)),
      latitude: 31.965158,
    );
    gps.add(first);
    await repository.waitForAttempts(1);
    gps.add(second);
    gps.add(latest);
    publishGate.complete();
    await repository.waitForPublishes(2);

    expect(repository.publishAttempts, 2);
    expect(repository.published.map((sample) => sample.recordedAt), [
      first.recordedAt,
      latest.recordedAt,
    ]);
  });

  test('out-of-order callback cannot replace a newer queued fix', () async {
    final publishGate = Completer<void>();
    repository.publishGate = publishGate.future;
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final first = _fix(startTime.add(const Duration(seconds: 1)));
    final newer = _fix(
      startTime.add(const Duration(seconds: 61)),
      latitude: 31.964158,
    );

    gps.add(first);
    await repository.waitForAttempts(1);
    gps.add(newer);
    gps.add(_fix(
      startTime.add(const Duration(seconds: 31)),
      latitude: 31.965158,
    ));
    publishGate.complete();
    await repository.waitForPublishes(2);

    expect(repository.publishAttempts, 2);
    expect(repository.published.map((sample) => sample.recordedAt), [
      first.recordedAt,
      newer.recordedAt,
    ]);
  });

  test('stops and exposes a sanitized publish failure', () async {
    repository.publishError = const DriverLocationException(
      DriverLocationFailure.networkFailure,
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();

    gps.add(_fix(startTime.add(const Duration(seconds: 1))));
    await repository.waitForAttempts(1);
    await Future<void>.delayed(Duration.zero);

    final state = container.read(driverTrackingControllerProvider);
    expect(state.status, DriverTrackingStatus.unavailable);
    expect(state.failure, DriverLocationFailure.networkFailure);
    expect(gps.cancelCount, 1);
  });

  test('assignment rejection switches to a fresh Trip GPS stream', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    repository.availability = const DriverAvailability(
      state: DriverAvailabilityState.onTrip,
      activeTripId: 'trip-1',
    );
    repository.publishError =
        const DriverLocationException(DriverLocationFailure.ineligible);
    final rejected = _fix(startTime.add(const Duration(seconds: 1)));
    gps.add(rejected);
    await repository.waitForAttempts(1);
    await flush(5);

    expect(gps.configurations, [
      DriverGpsTrackingConfig.available,
      DriverGpsTrackingConfig.activeTrip,
    ]);
    expect(gps.maxActiveSubscriptions, 1);
    expect(repository.published, isEmpty);

    repository.publishError = null;
    final latest = _fix(startTime.add(const Duration(seconds: 22)));
    gps.add(latest);
    await repository.waitForPublishes(1);
    expect(repository.publishAttempts, 2);
    expect(repository.published.single.tripId, 'trip-1');
    expect(repository.published.single.recordedAt, latest.recordedAt);
  });

  test('stale sequence rejection refetches canonical sequence', () async {
    final publishGate = Completer<void>();
    repository.publishGate = publishGate.future;
    repository.publishError = const DriverLocationException(
      DriverLocationFailure.staleSequence,
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();

    gps.add(_fix(startTime.add(const Duration(seconds: 1))));
    await repository.waitForAttempts(1);
    repository.latest = _saved(10, startTime.add(const Duration(seconds: 2)));
    publishGate.complete();
    await flush(5);

    expect(repository.availabilityCount, 2);
    expect(repository.latestCount, 2);
    expect(gps.listenCount, 2);

    repository.publishError = null;
    gps.add(_fix(
      startTime.add(const Duration(seconds: 32)),
      latitude: 31.964158,
    ));
    await repository.waitForPublishes(1);

    expect(repository.published.single.sequence, 11);
    expect(repository.publishAttempts, 2);
  });

  test('stop and restart discard queued fixes from the old session', () async {
    final publishGate = Completer<void>();
    repository.publishGate = publishGate.future;
    final controller =
        container.read(driverTrackingControllerProvider.notifier);

    await controller.start();
    gps.add(_fix(startTime.add(const Duration(seconds: 1))));
    await repository.waitForAttempts(1);
    gps.add(_fix(
      startTime.add(const Duration(seconds: 21)),
      latitude: 31.963258,
    ));
    await controller.stop();
    await controller.start();
    gps.add(_fix(
      startTime.add(const Duration(seconds: 41)),
      latitude: 31.963358,
    ));
    publishGate.complete();
    await repository.waitForPublishes(2);

    expect(repository.publishAttempts, 2);
    expect(repository.published.map((sample) => sample.recordedAt), [
      startTime.add(const Duration(seconds: 1)),
      startTime.add(const Duration(seconds: 41)),
    ]);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.sharing);
  });

  test(
      'background cancels the stream and foreground resumes requested tracking',
      () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();

    lifecycle.emit(DriverTrackingLifecycleState.background);
    await flush();
    expect(gps.cancelCount, 1);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.paused);

    lifecycle.emit(DriverTrackingLifecycleState.foreground);
    await flush(3);

    expect(repository.availabilityCount, 2);
    expect(repository.latestCount, 2);
    expect(gps.listenCount, 2);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.sharing);
  });

  test('repeated foreground events do not create duplicate resumes', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    lifecycle.emit(DriverTrackingLifecycleState.background);
    await flush();

    lifecycle.emit(DriverTrackingLifecycleState.foreground);
    lifecycle.emit(DriverTrackingLifecycleState.foreground);
    await flush(4);

    expect(repository.availabilityCount, 2);
    expect(gps.listenCount, 2);
  });

  test('Stop while backgrounded prevents a later foreground resume', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    lifecycle.emit(DriverTrackingLifecycleState.background);
    await flush();
    await controller.stop();
    lifecycle.emit(DriverTrackingLifecycleState.foreground);
    await flush(3);

    expect(repository.availabilityCount, 1);
    expect(gps.listenCount, 1);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.stopped);
  });

  test('sign-out clears tracking intent and prevents auto-resume', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    lifecycle.emit(DriverTrackingLifecycleState.background);
    await flush();
    await controller.stopForSignOut();
    lifecycle.emit(DriverTrackingLifecycleState.foreground);
    await flush(3);

    expect(repository.availabilityCount, 1);
    expect(gps.listenCount, 1);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.stopped);
  });

  test('session replacement stops GPS before another identity can publish',
      () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    sessionMonitor.userId = 'b1000000-0000-4000-8000-000000000001';
    sessionMonitor.identity = Object();
    await controller.start();
    expect(gps.activeSubscriptions, 1);

    sessionMonitor.userId = 'b2000000-0000-4000-8000-000000000002';
    sessionMonitor.identity = Object();
    sessionMonitor.emitChange();
    await flush(3);
    gps.add(_fix(startTime.add(const Duration(seconds: 1))));
    await flush(3);

    expect(gps.activeSubscriptions, 0);
    expect(gps.cancelCount, 1);
    expect(repository.publishAttempts, 0);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.stopped);
  });

  test('recovery uses the higher canonical sequence without replaying failure',
      () async {
    repository.publishError = const DriverLocationException(
      DriverLocationFailure.networkFailure,
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final failedFix = _fix(startTime.add(const Duration(seconds: 1)));
    gps.add(failedFix);
    await repository.waitForAttempts(1);
    await flush();

    repository.publishError = null;
    repository.latest = _saved(10, startTime.add(const Duration(seconds: 2)));
    await controller.recoverAfterConnectivity();
    gps.add(_fix(
      startTime.add(const Duration(seconds: 32)),
      latitude: 31.964158,
    ));
    await repository.waitForPublishes(1);

    expect(repository.published.single.sequence, 11);
    expect(repository.publishAttempts, 2);
    expect(gps.listenCount, 2);
  });

  test('repeated recovery signals coalesce to one canonical restart', () async {
    repository.publishError = const DriverLocationException(
      DriverLocationFailure.networkFailure,
    );
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    gps.add(_fix(startTime.add(const Duration(seconds: 1))));
    await repository.waitForAttempts(1);
    await flush();

    final availability = Completer<DriverAvailability?>();
    repository.availabilityResult = availability.future;
    repository.publishError = null;
    final first = controller.recoverAfterConnectivity();
    final second = controller.recoverAfterConnectivity();
    await flush();
    availability.complete(repository.availability);
    await Future.wait([first, second]);

    expect(repository.availabilityCount, 2);
    expect(gps.listenCount, 2);
  });

  test('Stop during recovery prevents a replacement stream', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final availability = Completer<DriverAvailability?>();
    repository.availabilityResult = availability.future;
    final recovery = controller.recoverAfterConnectivity();
    await flush();
    await controller.stop();
    availability.complete(repository.availability);
    await recovery;

    expect(gps.listenCount, 1);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.stopped);
  });

  test('disconnect followed by resubscribe recovers once', () async {
    repository.latest = _saved(7, startTime);
    final cancellation = Completer<void>();
    gps.cancelGate = cancellation.future;
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    connection.emit(DriverTrackingConnectionStatus.subscribed);
    await flush();
    connection.emit(DriverTrackingConnectionStatus.channelError);
    await flush(2);

    final disconnected = container.read(driverTrackingControllerProvider);
    expect(disconnected.status, DriverTrackingStatus.unavailable);
    expect(disconnected.failure, DriverLocationFailure.networkFailure);
    expect(disconnected.latestConfirmedAt, repository.latest!.receivedAt);

    connection.emit(DriverTrackingConnectionStatus.subscribed);
    await flush(2);
    expect(gps.listenCount, 1);

    cancellation.complete();
    await flush(4);

    expect(repository.availabilityCount, 2);
    expect(repository.latestCount, 2);
    expect(gps.listenCount, 2);
    expect(connection.connectCount, 2);
    expect(gps.maxActiveSubscriptions, 1);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.sharing);
  });

  test('manual retry replaces an unavailable connection once', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    connection.emit(DriverTrackingConnectionStatus.channelError);
    await flush(2);

    await controller.start();

    expect(connection.disconnectCount, 1);
    expect(connection.connectCount, 2);
    expect(gps.listenCount, 2);
    expect(gps.maxActiveSubscriptions, 1);
    expect(container.read(driverTrackingControllerProvider).status,
        DriverTrackingStatus.sharing);
  });

  test('repeated connection statuses do not duplicate recovery', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    connection.emit(DriverTrackingConnectionStatus.channelError);
    connection.emit(DriverTrackingConnectionStatus.subscribed);
    connection.emit(DriverTrackingConnectionStatus.subscribed);
    await flush(4);

    expect(repository.availabilityCount, 2);
    expect(gps.listenCount, 2);
    expect(connection.connectCount, 2);
  });

  test('Stop while disconnected prevents recovery on resubscribe', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    connection.emit(DriverTrackingConnectionStatus.channelError);
    await controller.stop();
    connection.emit(DriverTrackingConnectionStatus.subscribed);
    await flush(3);

    expect(repository.availabilityCount, 1);
    expect(gps.listenCount, 1);
    expect(connection.disconnectCount, 1);
  });

  test('background and resume clean up and recreate the connection', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    lifecycle.emit(DriverTrackingLifecycleState.background);
    await flush();
    expect(connection.disconnectCount, 1);

    lifecycle.emit(DriverTrackingLifecycleState.foreground);
    await flush(3);

    expect(connection.connectCount, 2);
    expect(gps.listenCount, 2);
  });

  test('disposal cancels the connection subscription and channel', () async {
    final localContainer = ProviderContainer(
      overrides: [
        driverLocationRepositoryProvider.overrideWithValue(repository),
        driverGpsStreamServiceProvider.overrideWithValue(gps),
        driverTrackingLifecycleProvider.overrideWithValue(lifecycle),
        driverTrackingConnectionProvider.overrideWithValue(connection),
      ],
    );
    final keepAlive =
        localContainer.listen(driverTrackingControllerProvider, (_, __) {});
    final controller =
        localContainer.read(driverTrackingControllerProvider.notifier);
    await controller.start();

    keepAlive.close();
    localContainer.dispose();
    await flush();

    expect(connection.disposeCount, 1);
  });

  test('Stop and restart ignore the removed channel status', () async {
    final controller =
        container.read(driverTrackingControllerProvider.notifier);
    await controller.start();
    final oldGeneration = connection.generation;
    await controller.stop();
    await controller.start();
    connection.emitFromGeneration(
      DriverTrackingConnectionStatus.channelError,
      oldGeneration,
    );
    connection.emit(DriverTrackingConnectionStatus.subscribed);
    await flush(3);

    expect(repository.availabilityCount, 2);
    expect(gps.listenCount, 2);
  });
}

Future<void> flush([int count = 1]) async {
  for (var index = 0; index < count; index++) {
    await Future<void>.delayed(Duration.zero);
  }
}

DriverLocationFix _fix(
  DateTime recordedAt, {
  double latitude = 31.963158,
  double accuracyMeters = 6,
  double? headingDegrees,
  double? speedMetersPerSecond,
}) =>
    DriverLocationFix(
      point: LocationPoint(
        latitude: latitude,
        longitude: 35.930359,
        accuracyMeters: accuracyMeters,
      ),
      recordedAt: recordedAt,
      headingDegrees: headingDegrees,
      speedMetersPerSecond: speedMetersPerSecond,
    );

SavedDriverLocation _saved(int sequence, DateTime recordedAt) =>
    SavedDriverLocation(
      point: LocationPoint(
        latitude: 31.963158,
        longitude: 35.930359,
        accuracyMeters: 6,
      ),
      sequence: sequence,
      recordedAt: recordedAt,
      receivedAt: recordedAt,
    );

class FakeDriverGpsStreamService implements DriverGpsStreamService {
  StreamController<DriverLocationFix>? _controller;
  final configurations = <DriverGpsTrackingConfig>[];
  Object? foregroundError;
  Future<void>? cancelGate;
  int listenCount = 0;
  int cancelCount = 0;
  int activeSubscriptions = 0;
  int maxActiveSubscriptions = 0;

  @override
  Stream<DriverLocationFix> foregroundFixes(DriverGpsTrackingConfig config) {
    configurations.add(config);
    listenCount++;
    if (foregroundError case final error?) throw error;
    final controller = StreamController<DriverLocationFix>.broadcast(
      onListen: () {
        activeSubscriptions++;
        if (activeSubscriptions > maxActiveSubscriptions) {
          maxActiveSubscriptions = activeSubscriptions;
        }
      },
    );
    _controller = controller;
    return _CancelAwareStream(controller.stream, () async {
      cancelCount++;
      await cancelGate;
      activeSubscriptions--;
    });
  }

  void add(DriverLocationFix fix) => _controller!.add(fix);
}

class _CancelAwareStream<T> extends Stream<T> {
  _CancelAwareStream(this._source, this._onCancel);

  final Stream<T> _source;
  final Future<void> Function() _onCancel;

  @override
  StreamSubscription<T> listen(
    void Function(T event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return _CancelAwareSubscription(
      _source.listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      ),
      _onCancel,
    );
  }
}

class _CancelAwareSubscription<T> implements StreamSubscription<T> {
  _CancelAwareSubscription(this._source, this._onCancel);

  final StreamSubscription<T> _source;
  final Future<void> Function() _onCancel;
  Future<void>? _cancellation;

  @override
  Future<void> cancel() => _cancellation ??= _cancel();

  Future<void> _cancel() async {
    await _onCancel();
    await _source.cancel();
  }

  @override
  bool get isPaused => _source.isPaused;

  @override
  void onData(void Function(T data)? handleData) => _source.onData(handleData);

  @override
  void onDone(void Function()? handleDone) => _source.onDone(handleDone);

  @override
  void onError(Function? handleError) => _source.onError(handleError);

  @override
  void pause([Future<void>? resumeSignal]) => _source.pause(resumeSignal);

  @override
  void resume() => _source.resume();

  @override
  Future<E> asFuture<E>([E? futureValue]) => _source.asFuture(futureValue);
}

class FakeDriverTrackingLifecycle implements DriverTrackingLifecycle {
  final _controller =
      StreamController<DriverTrackingLifecycleState>.broadcast();

  @override
  Stream<DriverTrackingLifecycleState> get changes => _controller.stream;

  void emit(DriverTrackingLifecycleState state) => _controller.add(state);

  @override
  void dispose() {}
}

class FakeDriverTrackingSessionMonitor implements DriverTrackingSessionMonitor {
  final _controller = StreamController<void>.broadcast();
  String? userId;
  Object? identity;

  @override
  String? get authenticatedUserId => userId;

  @override
  Object? get sessionIdentity => identity;

  @override
  Stream<void> get changes => _controller.stream;

  void emitChange() => _controller.add(null);

  Future<void> dispose() => _controller.close();
}

class FakeDriverTrackingConnection implements DriverTrackingConnection {
  final _controller =
      StreamController<DriverTrackingConnectionEvent>.broadcast();
  int connectCount = 0;
  int disconnectCount = 0;
  int disposeCount = 0;
  int generation = 0;
  Object? connectError;
  Object? disconnectError;

  @override
  Stream<DriverTrackingConnectionEvent> get events => _controller.stream;

  @override
  Future<int> connect() async {
    connectCount++;
    if (connectError case final error?) throw error;
    generation++;
    return generation;
  }

  @override
  Future<void> disconnect() async {
    disconnectCount++;
    if (disconnectError case final error?) throw error;
  }

  void emit(DriverTrackingConnectionStatus status) =>
      emitFromGeneration(status, generation);

  void emitFromGeneration(
    DriverTrackingConnectionStatus status,
    int generation,
  ) =>
      _controller.add(DriverTrackingConnectionEvent(status, generation));

  @override
  Future<void> dispose() async {
    disposeCount++;
    await _controller.close();
  }
}

class FakeTrackingRepository implements DriverLocationRepository {
  DriverAvailability? availability = const DriverAvailability(
    state: DriverAvailabilityState.available,
  );
  SavedDriverLocation? latest;
  Object? publishError;
  Future<void>? publishGate;
  Future<DriverAvailability?>? availabilityResult;
  Future<SavedDriverLocation?>? latestResult;
  final published = <DriverLocationSample>[];
  final _publishWaiters = <int, Completer<void>>{};
  final _attemptWaiters = <int, Completer<void>>{};
  int availabilityCount = 0;
  int latestCount = 0;
  int publishAttempts = 0;
  int activePublishes = 0;
  int maxConcurrentPublishes = 0;

  Future<void> waitForPublishes(int count) {
    if (published.length >= count) return Future<void>.value();
    final completer = Completer<void>();
    _publishWaiters[count] = completer;
    return completer.future;
  }

  Future<void> waitForAttempts(int count) {
    if (publishAttempts >= count) return Future<void>.value();
    final completer = Completer<void>();
    _attemptWaiters[count] = completer;
    return completer.future;
  }

  @override
  Future<DriverAvailability?> fetchAvailability() async {
    availabilityCount++;
    return availabilityResult ?? availability;
  }

  @override
  Future<SavedDriverLocation?> fetchLatestLocation() async {
    latestCount++;
    return latestResult ?? latest;
  }

  @override
  Future<SavedDriverLocation> publish(DriverLocationSample sample) async {
    publishAttempts++;
    for (final entry in _attemptWaiters.entries) {
      if (publishAttempts >= entry.key && !entry.value.isCompleted) {
        entry.value.complete();
      }
    }
    activePublishes++;
    if (activePublishes > maxConcurrentPublishes) {
      maxConcurrentPublishes = activePublishes;
    }
    await Future<void>.delayed(Duration.zero);
    await publishGate;
    activePublishes--;
    for (final entry in _publishWaiters.entries) {
      if (publishAttempts >= entry.key && !entry.value.isCompleted) {
        entry.value.complete();
      }
    }
    if (publishError case final error?) throw error;
    published.add(sample);
    return SavedDriverLocation(
        point: sample.point,
        sequence: sample.sequence,
        recordedAt: sample.recordedAt,
        receivedAt: sample.recordedAt,
        tripId: sample.tripId,
        headingDegrees: sample.headingDegrees,
        speedMetersPerSecond: sample.speedMetersPerSecond);
  }
}
