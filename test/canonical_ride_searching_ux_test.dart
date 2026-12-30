import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/mocks/mock_repositories.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/booking_handoff.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/pending_fare_lock.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/rider_booking_search.dart';
import 'package:ridex/core/models/rider_matching_request.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/mock_route_repository.dart';
import 'package:ridex/core/repositories/rider_booking_cancellation_repository.dart';
import 'package:ridex/core/repositories/rider_matching_request_repository.dart';
import 'package:ridex/core/services/rider_cancellation/rider_cancellation_coordinator.dart';
import 'package:ridex/features/booking/application/rider_search_controller.dart';
import 'package:ridex/features/booking/presentation/screens/canonical_ride_searching_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/fake_rider_booking_search_repository.dart';
import 'helpers/fake_rider_trip_tracking_repository.dart';

const _rider = AppUser(
  id: riderIdFixture,
  name: 'Test Rider',
  email: 'rider@example.com',
  role: RideRole.rider,
);
const _quoteId = '99999999-9999-4999-8999-999999999999';

ConfirmedBookingReference _reference() => ConfirmedBookingReference(
      command: PendingFareLock(
        bookingRequestId: riderBookingIdFixture,
        expectedBookingVersion: 1,
        fareQuoteId: _quoteId,
        expectedQuoteVersion: 1,
        riderId: riderIdFixture,
        status: PendingLockRecoveryStatus.uncertain,
        createdAt: DateTime.utc(2026),
      ),
      quote: FareQuote(
        id: _quoteId,
        bookingRequestId: riderBookingIdFixture,
        quoteVersion: 1,
        pricingVersion: 1,
        fixedFareFils: 1000,
        breakdown: const FareBreakdown(
          baseFareFils: 1000,
          distanceFils: 0,
          durationFils: 0,
          stopsFils: 0,
          subtotalFils: 1000,
          minimumFareFils: 1000,
          roundingIncrementFils: 50,
          fixedFareFils: 1000,
        ),
        status: FareQuoteStatus.locked,
        expiresAt: DateTime.utc(2030),
        createdAt: DateTime.utc(2026),
        routeDistanceMeters: 1000,
        routeDurationSeconds: 100,
      ),
    );

class _MatchingFake implements RiderMatchingRequestRepository {
  _MatchingFake(this.run);
  final Future<RiderMatchingRequestResult> Function(int version) run;
  final versions = <int>[];

  @override
  Future<RiderMatchingRequestResult> requestMatching(
    ConfirmedBookingReference reference, {
    required int expectedBookingVersion,
  }) {
    versions.add(expectedBookingVersion);
    return run(expectedBookingVersion);
  }
}

RiderMatchingRequestResult _result(RiderMatchingState state) =>
    RiderMatchingRequestResult(
      bookingRequestId: riderBookingIdFixture,
      fareQuoteId: _quoteId,
      state: state,
    );

class _SessionForTest extends SessionController {
  _SessionForTest(this.initial);

  final SessionState initial;

  @override
  SessionState build() => initial;
}

void main() {
  test(
      'silent refresh after verified snapshot never emits loading and suppresses unchanged state',
      () async {
    final bookingRepo = FakeRiderBookingSearchRepository(
      authenticatedRiderId: riderIdFixture,
      booking: riderBookingSearchFixture(
        status: RiderBookingSearchStatus.searching,
        version: 3,
      ),
    );
    final session = SessionState.fromUser(_rider);
    final controller = RiderSearchController(
      bookingRequestId: riderBookingIdFixture,
      repository: bookingRepo,
      cancellationCoordinator: RiderCancellationCoordinator(
        repository: const UnavailableRiderBookingCancellationRepository(),
      ),
      readSession: () => session,
    );
    addTearDown(controller.dispose);

    await controller.refresh(allowMatching: false);
    expect(controller.state.phase, RiderSearchPhase.searching);

    final emitted = <RiderSearchPhase>[];
    controller.addListener(() => emitted.add(controller.state.phase));

    await controller.refresh(allowMatching: false, silent: true);
    expect(emitted, isEmpty);
    expect(controller.state.phase, RiderSearchPhase.searching);

    // When the backend snapshot actually changes, silent refresh emits the new
    // phase directly without flashing loading.
    bookingRepo.booking = riderBookingSearchFixture(
      status: RiderBookingSearchStatus.cancelled,
      version: 4,
    );
    await controller.refresh(allowMatching: false, silent: true);
    expect(emitted, [RiderSearchPhase.cancelled]);
    expect(emitted, isNot(contains(RiderSearchPhase.loading)));
  });

  test('non-silent refresh still emits loading before resolving', () async {
    final bookingRepo = FakeRiderBookingSearchRepository(
      authenticatedRiderId: riderIdFixture,
      booking: riderBookingSearchFixture(
        status: RiderBookingSearchStatus.searching,
        version: 3,
      ),
    );
    final session = SessionState.fromUser(_rider);
    final controller = RiderSearchController(
      bookingRequestId: riderBookingIdFixture,
      repository: bookingRepo,
      cancellationCoordinator: RiderCancellationCoordinator(
        repository: const UnavailableRiderBookingCancellationRepository(),
      ),
      readSession: () => session,
    );
    addTearDown(controller.dispose);

    await controller.refresh(allowMatching: false);
    expect(controller.state.phase, RiderSearchPhase.searching);

    final emitted = <RiderSearchPhase>[];
    controller.addListener(() => emitted.add(controller.state.phase));

    await controller.refresh(allowMatching: false, silent: false);
    expect(emitted.first, RiderSearchPhase.loading);
    expect(emitted.last, RiderSearchPhase.searching);
  });

  test('noCandidates transitions cleanly to searching on retryMatching',
      () async {
    var attempt = 0;
    final secondMatchStarted = Completer<void>();
    final secondMatchResult = Completer<RiderMatchingRequestResult>();
    final matching = _MatchingFake((_) {
      attempt++;
      if (attempt == 1) {
        return Future<RiderMatchingRequestResult>.value(
          _result(RiderMatchingState.noCandidates),
        );
      }
      secondMatchStarted.complete();
      return secondMatchResult.future;
    });
    final bookingRepo = FakeRiderBookingSearchRepository(
      authenticatedRiderId: riderIdFixture,
      booking: riderBookingSearchFixture(
        status: RiderBookingSearchStatus.searching,
        version: 3,
      ),
    );
    final session = SessionState.fromUser(_rider);
    final controller = RiderSearchController(
      bookingRequestId: riderBookingIdFixture,
      repository: bookingRepo,
      matchingRepository: matching,
      readConfirmedReference: _reference,
      cancellationCoordinator: RiderCancellationCoordinator(
        repository: const UnavailableRiderBookingCancellationRepository(),
      ),
      readSession: () => session,
    );
    addTearDown(controller.dispose);

    final reachedNoCandidates = Completer<void>();
    controller.addListener(() {
      if (controller.state.phase == RiderSearchPhase.noCandidates &&
          !reachedNoCandidates.isCompleted) {
        reachedNoCandidates.complete();
      }
    });

    await controller.refresh();
    await reachedNoCandidates.future;
    expect(controller.state.phase, RiderSearchPhase.noCandidates);
    expect(controller.canRetryMatching, isTrue);

    await controller.retryMatching();
    await secondMatchStarted.future;
    expect(controller.state.phase, RiderSearchPhase.searching);
    expect(controller.state.matchingInProgress, isTrue);
    expect(matching.versions, [3, 3]);

    secondMatchResult.complete(_result(RiderMatchingState.awaitingDriver));
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.phase, RiderSearchPhase.searching);
    expect(controller.state.matchingInProgress, isFalse);
  });

  testWidgets(
      'canonical searching screen renders stops summary strip and forwards stops to map',
      (tester) async {
    List<RideLocation>? forwardedStops;
    final bookingRepo = FakeRiderBookingSearchRepository(
      authenticatedRiderId: riderIdFixture,
      booking: riderBookingSearchFixture(
        status: RiderBookingSearchStatus.searching,
        version: 3,
      ),
    );
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
        bookingRepositoryProvider
            .overrideWith((ref) => MockBookingRepository()),
        routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
        mapConfigurationProvider.overrideWith((ref) async => true),
        mapPlatformSupportedProvider.overrideWithValue(true),
        locationSelectionMapBuilderProvider.overrideWithValue(
          (
            context, {
            required activeEndpoint,
            required pickup,
            required destination,
            required currentLocation,
            required routeGeometry,
            required onPointSelected,
            stops = const [],
            selectOnCameraIdle = false,
            onCameraDragStart,
            onCameraDragEnd,
            routeColor,
            interactive = true,
            mapPadding = EdgeInsets.zero,
          }) {
            forwardedStops = stops;
            return const SizedBox.shrink(
              key: ValueKey('searching-captured-map'),
            );
          },
        ),
      ],
    );
    addTearDown(container.dispose);

    final stop1 = MockData.locations[2];
    final stop2 = MockData.locations[3];
    final booking = container.read(bookingControllerProvider.notifier);
    booking.setPickup(MockData.locations[0]);
    booking.setDestination(MockData.locations[1]);
    booking.addStop(stop1);
    booking.addStop(stop2);
    booking.setVehicleType(MockData.vehicleTypes.first);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CanonicalRideSearchingScreen(
            bookingRequestId: riderBookingIdFixture,
            repository: bookingRepo,
            readConfirmedReference: _reference,
            allowAutomaticMatching: false,
            assignmentPollInterval: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('searching-captured-map')), findsOneWidget);
    expect(forwardedStops, hasLength(2));
    expect(forwardedStops![0].label, stop1.label);
    expect(forwardedStops![1].label, stop2.label);

    final summary =
        find.byKey(const ValueKey('canonical-search-stops-summary'));
    expect(summary, findsOneWidget);
    expect(find.descendant(of: summary, matching: find.text(stop1.label)),
        findsOneWidget);
    expect(find.descendant(of: summary, matching: find.text(stop2.label)),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'displays snapshot.lockedFareFils when confirmedRef is null and draft has stale mock fare',
      (tester) async {
    final bookingRepo = FakeRiderBookingSearchRepository(
      authenticatedRiderId: riderIdFixture,
      booking: RiderBookingSearchSnapshot(
        bookingRequestId: riderBookingIdFixture,
        riderId: riderIdFixture,
        version: 3,
        status: RiderBookingSearchStatus.searching,
        paymentMethod: PaymentMethod.cash,
        lockedFareFils: 3500,
      ),
    );
    final container = ProviderContainer(
      overrides: [
        sessionControllerProvider.overrideWith(
          () => _SessionForTest(SessionState.fromUser(_rider)),
        ),
        authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
        bookingRepositoryProvider
            .overrideWith((ref) => MockBookingRepository()),
        routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
        mapConfigurationProvider.overrideWith((ref) async => true),
        mapPlatformSupportedProvider.overrideWithValue(true),
        locationSelectionMapBuilderProvider.overrideWithValue(
          (
            context, {
            required activeEndpoint,
            required pickup,
            required destination,
            required currentLocation,
            required routeGeometry,
            required onPointSelected,
            stops = const [],
            selectOnCameraIdle = false,
            onCameraDragStart,
            onCameraDragEnd,
            routeColor,
            interactive = true,
            mapPadding = EdgeInsets.zero,
          }) =>
              const SizedBox.shrink(),
        ),
      ],
    );
    addTearDown(container.dispose);

    final booking = container.read(bookingControllerProvider.notifier);
    booking.setPickup(MockData.locations[0]);
    booking.setDestination(MockData.locations[1]);
    // MockData.vehicleTypes.first has hardcoded estimatedFare/baseFare 4.20.
    booking.setVehicleType(MockData.vehicleTypes.first);
    expect(container.read(bookingControllerProvider).estimatedFare, 4.20);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CanonicalRideSearchingScreen(
            bookingRequestId: riderBookingIdFixture,
            repository: bookingRepo,
            readConfirmedReference: () => null,
            allowAutomaticMatching: false,
            assignmentPollInterval: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('JOD 3.50'), findsOneWidget);
    expect(find.textContaining('4.20'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
