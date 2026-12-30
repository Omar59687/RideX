import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/mocks/mock_repositories.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/booking_handoff.dart';
import 'package:ridex/core/models/fare_lock_recovery.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/pending_fare_lock.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/repositories/fare_repository.dart';
import 'package:ridex/core/repositories/mock_route_repository.dart';
import 'package:ridex/core/services/fare/pending_fare_lock_store.dart';
import 'package:ridex/features/booking/presentation/providers/rider_payment_selection_provider.dart';
import 'package:ridex/features/booking/presentation/screens/vehicle_type_selection_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

class _MemoryLockStore implements PendingFareLockStore {
  PendingFareLock? slot;
  final List<ConfirmedBookingReference> confirmed = [];

  @override
  Future<void> save(PendingFareLock command) async {
    slot = command;
  }

  @override
  Future<PendingFareLock?> loadForRider(String riderId) async {
    final current = slot;
    return current?.riderId == riderId ? current : null;
  }

  @override
  Future<PendingFareLockSlot> inspectForRider(String riderId) async {
    final current = slot;
    if (current == null) {
      return PendingFareLockSlot.absent(confirmed);
    }
    if (current.riderId != riderId) {
      return const PendingFareLockSlot.corrupt('rider-mismatch');
    }
    return PendingFareLockSlot.valid(current, confirmed);
  }

  @override
  Future<void> clearForRider(String riderId) async {
    if (slot?.riderId == riderId) slot = null;
  }
}

class _OneTapFareRepository
    implements
        FareRepository,
        FareLockRecoveryRepository,
        BookingConfirmationRepository {
  final List<String> calls = [];
  FareFailure? nextFetchQuoteFailure;
  int _version = 1;
  final String bookingId = 'booking-101';
  String _status = 'draft';
  String? _lockedQuoteId;
  FareQuote? _lastQuote;
  String _paymentMethod = 'cash';
  String? _riderId;

  void setRiderId(String riderId) {
    _riderId = riderId;
  }

  @override
  Future<FareBookingRef> createBookingDraft({
    required FareRouteLocation pickup,
    required FareRouteLocation destination,
    required String vehicleTypeCode,
    required String paymentMethod,
    List<FareStopInput> stops = const [],
  }) async {
    calls.add('createBookingDraft:$vehicleTypeCode:$paymentMethod');
    _paymentMethod = paymentMethod;
    _version = 1;
    _status = 'draft';
    _lockedQuoteId = null;
    return FareBookingRef(bookingRequestId: bookingId, version: _version);
  }

  @override
  Future<FareBookingRef> updateBookingDraft({
    required String bookingRequestId,
    required int expectedBookingVersion,
    required FareRouteLocation pickup,
    required FareRouteLocation destination,
    required String vehicleTypeCode,
    required String paymentMethod,
    List<FareStopInput> stops = const [],
  }) async {
    calls.add('updateBookingDraft:$vehicleTypeCode:$paymentMethod');
    _paymentMethod = paymentMethod;
    _version = expectedBookingVersion + 1;
    return FareBookingRef(
      bookingRequestId: bookingRequestId,
      version: _version,
    );
  }

  @override
  Future<FareQuote> fetchQuote({
    required String bookingRequestId,
    required int expectedBookingVersion,
    required int routeDistanceMeters,
    required int routeDurationSeconds,
  }) async {
    calls.add('fetchQuote:$bookingRequestId:v$expectedBookingVersion');
    final failure = nextFetchQuoteFailure;
    if (failure != null) {
      nextFetchQuoteFailure = null;
      throw FareException(failure);
    }
    final now = DateTime.now().toUtc();
    const breakdown = FareBreakdown(
      baseFareFils: 1000,
      distanceFils: 1500,
      durationFils: 500,
      stopsFils: 0,
      subtotalFils: 3000,
      minimumFareFils: 1500,
      roundingIncrementFils: 50,
      fixedFareFils: 3000,
    );
    final quote = FareQuote(
      id: 'quote-101',
      bookingRequestId: bookingRequestId,
      quoteVersion: 1,
      pricingVersion: 1,
      currency: 'JOD',
      status: FareQuoteStatus.calculated,
      fixedFareFils: 3000,
      routeDistanceMeters: routeDistanceMeters,
      routeDurationSeconds: routeDurationSeconds,
      breakdown: breakdown,
      createdAt: now,
      expiresAt: now.add(const Duration(minutes: 5)),
    );
    _lastQuote = quote;
    return quote;
  }

  @override
  Future<FareQuote> lockQuote({
    required String bookingRequestId,
    required String fareQuoteId,
    required int expectedBookingVersion,
    required int expectedQuoteVersion,
  }) async {
    calls.add('lockQuote:$bookingRequestId:$fareQuoteId');
    final q = _lastQuote!;
    final locked = FareQuote(
      id: q.id,
      bookingRequestId: q.bookingRequestId,
      quoteVersion: q.quoteVersion,
      pricingVersion: q.pricingVersion,
      currency: q.currency,
      status: FareQuoteStatus.locked,
      fixedFareFils: q.fixedFareFils,
      routeDistanceMeters: q.routeDistanceMeters,
      routeDurationSeconds: q.routeDurationSeconds,
      breakdown: q.breakdown,
      createdAt: q.createdAt,
      expiresAt: q.expiresAt,
    );
    _lastQuote = locked;
    _lockedQuoteId = locked.id;
    _version = expectedBookingVersion + 1;
    return locked;
  }

  @override
  Future<List<CanonicalFareBooking>> readCanonicalFareLock({
    required String bookingRequestId,
    required String riderId,
  }) async {
    calls.add('readCanonicalFareLock:$bookingRequestId');
    final q = _lastQuote;
    final resolvedRiderId = _riderId ?? riderId;
    return [
      CanonicalFareBooking(
        id: bookingRequestId,
        riderId: resolvedRiderId,
        version: _version,
        status: _status,
        paymentMethod: PaymentMethod.fromBackendValue(_paymentMethod),
        fareQuoteId: _lockedQuoteId,
        quotes: q == null
            ? const []
            : [
                CanonicalFareQuote(
                  riderId: resolvedRiderId,
                  quote: q,
                  lockedAt: q.status == FareQuoteStatus.locked
                      ? DateTime.now().toUtc()
                      : null,
                ),
              ],
      ),
    ];
  }

  @override
  Future<void> confirmLockedBooking({
    required String bookingRequestId,
    required int expectedVersion,
    required String idempotencyKey,
    required String riderId,
  }) async {
    calls.add('confirmLockedBooking:$bookingRequestId:v$expectedVersion');
    _status = 'confirmed';
    _version = expectedVersion + 1;
  }
}

Future<ProviderContainer> _createSignedInRiderContainer({
  required _OneTapFareRepository fareRepo,
  required _MemoryLockStore lockStore,
  bool preselectVehicle = true,
}) async {
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
      bookingRepositoryProvider.overrideWith((ref) => MockBookingRepository()),
      routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
      fareRepositoryProvider.overrideWithValue(fareRepo),
      pendingFareLockStoreProvider.overrideWithValue(lockStore),
    ],
  );
  await container.read(sessionControllerProvider.notifier).signUp(
        name: 'Rider Test',
        email: 'rider.onetap@ridex.app',
        password: 'Password123!',
      );
  final userId = container.read(sessionControllerProvider).user!.id;
  fareRepo.setRiderId(userId);

  final booking = container.read(bookingControllerProvider.notifier);
  booking.setPickup(MockData.locations[0]);
  booking.setDestination(MockData.locations[1]);
  if (preselectVehicle) {
    booking.setVehicleType(MockData.vehicleTypes.first);
  }
  container.read(routeControllerProvider);
  return container;
}

Widget _buildRoutedApp(
  ProviderContainer container, {
  required List<String> navigatedLocations,
}) {
  final router = GoRouter(
    initialLocation: '/rider/vehicles',
    routes: [
      GoRoute(
        path: '/rider/vehicles',
        builder: (_, __) => const VehicleTypeSelectionScreen(
          enableDirectCashRequestInTest: true,
        ),
      ),
      GoRoute(
        path: '/rider/cash-searching',
        builder: (_, state) {
          navigatedLocations.add(state.uri.toString());
          return const Scaffold(body: Text('Cash Searching Screen'));
        },
      ),
      GoRoute(
        path: '/rider/fare',
        builder: (_, state) {
          navigatedLocations.add(state.uri.toString());
          return const Scaffold(body: Text('Fare Details Screen'));
        },
      ),
    ],
  );
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      theme: AppTheme.light(),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
    ),
  );
}

void main() {
  testWidgets(
      '1-tap Cash request runs canonical sequence and navigates to /rider/cash-searching',
      (tester) async {
    final fareRepo = _OneTapFareRepository();
    final lockStore = _MemoryLockStore();
    final container = await _createSignedInRiderContainer(
      fareRepo: fareRepo,
      lockStore: lockStore,
    );
    addTearDown(container.dispose);

    final navigated = <String>[];
    await tester.pumpWidget(
      _buildRoutedApp(container, navigatedLocations: navigated),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('fare-details-link')), findsOneWidget);
    expect(find.textContaining('Request Economy · JOD'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('confirm-vehicle-button')));
    await tester.pumpAndSettle();

    expect(fareRepo.calls, contains('createBookingDraft:economy:cash'));
    expect(fareRepo.calls, contains('fetchQuote:booking-101:v1'));
    expect(fareRepo.calls, contains('lockQuote:booking-101:quote-101'));
    expect(
      fareRepo.calls,
      contains('confirmLockedBooking:booking-101:v2'),
    );
    expect(lockStore.slot, isNotNull);
    expect(navigated, ['/rider/cash-searching?booking=booking-101']);
    expect(find.text('Cash Searching Screen'), findsOneWidget);
  });

  testWidgets(
      '1-tap Cash request updates draft.estimatedFare to locked quote fare',
      (tester) async {
    final fareRepo = _OneTapFareRepository();
    final lockStore = _MemoryLockStore();
    final container = await _createSignedInRiderContainer(
      fareRepo: fareRepo,
      lockStore: lockStore,
    );
    addTearDown(container.dispose);

    final navigated = <String>[];
    await tester.pumpWidget(
      _buildRoutedApp(container, navigatedLocations: navigated),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('confirm-vehicle-button')));
    await tester.pumpAndSettle();

    final draft = container.read(bookingControllerProvider);
    expect(draft.estimatedFare, closeTo(3.00, 0.0001));
    expect(draft.estimatedFare, isNot(closeTo(4.20, 0.0001)));
    expect(navigated, ['/rider/cash-searching?booking=booking-101']);
  });

  testWidgets(
      'quote failure shows inline error banner and retry reuses draft cleanly',
      (tester) async {
    final fareRepo = _OneTapFareRepository()
      ..nextFetchQuoteFailure = FareFailure.networkFailure;
    final lockStore = _MemoryLockStore();
    final container = await _createSignedInRiderContainer(
      fareRepo: fareRepo,
      lockStore: lockStore,
    );
    addTearDown(container.dispose);

    final navigated = <String>[];
    await tester.pumpWidget(
      _buildRoutedApp(container, navigatedLocations: navigated),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('confirm-vehicle-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('inline-booking-error')), findsOneWidget);
    expect(
      find.text(
        'No connection right now. Check your internet and try again.',
      ),
      findsOneWidget,
    );
    expect(navigated, isEmpty);

    // Retry reuses the persisted draft via updateBookingDraft and succeeds.
    await tester.tap(find.byKey(const ValueKey('confirm-vehicle-button')));
    await tester.pumpAndSettle();

    expect(fareRepo.calls, contains('createBookingDraft:economy:cash'));
    expect(fareRepo.calls, contains('updateBookingDraft:economy:cash'));
    expect(navigated, ['/rider/cash-searching?booking=booking-101']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Card selection shows Cash-only banner with 1-tap Switch to Cash action',
      (tester) async {
    final fareRepo = _OneTapFareRepository();
    final lockStore = _MemoryLockStore();
    final container = await _createSignedInRiderContainer(
      fareRepo: fareRepo,
      lockStore: lockStore,
    );
    addTearDown(container.dispose);

    final navigated = <String>[];
    await tester.pumpWidget(
      _buildRoutedApp(container, navigatedLocations: navigated),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Card'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('live-card-notice-banner')),
      findsOneWidget,
    );
    expect(
      find.text("Card payment isn't available yet — Cash rides are ready now"),
      findsOneWidget,
    );
    expect(find.text('Cash only for now'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('switch-to-cash-button')));
    await tester.pumpAndSettle();

    expect(
      container.read(riderPaymentSelectionProvider),
      PaymentMethod.cash,
    );
    expect(find.byKey(const ValueKey('live-card-notice-banner')), findsNothing);
    expect(find.textContaining('Request Economy · JOD'), findsOneWidget);
  });

  testWidgets(
      'existing PendingFareLock routes safely to /rider/fare without creating duplicate draft',
      (tester) async {
    final fareRepo = _OneTapFareRepository();
    final lockStore = _MemoryLockStore();
    final container = await _createSignedInRiderContainer(
      fareRepo: fareRepo,
      lockStore: lockStore,
    );
    addTearDown(container.dispose);

    final userId = container.read(sessionControllerProvider).user!.id;
    await container
        .read(pendingFareLockControllerProvider.notifier)
        .stageForDispatch(
          PendingFareLock(
            bookingRequestId: 'booking-existing',
            expectedBookingVersion: 1,
            fareQuoteId: 'quote-existing',
            expectedQuoteVersion: 1,
            riderId: userId,
            status: PendingLockRecoveryStatus.uncertain,
            createdAt: DateTime.now().toUtc(),
          ),
        );

    final navigated = <String>[];
    await tester.pumpWidget(
      _buildRoutedApp(container, navigatedLocations: navigated),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pending-lock-banner')), findsOneWidget);
    expect(
      find.text('You have an active booking confirmation in progress'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('confirm-vehicle-button')));
    await tester.pumpAndSettle();

    expect(fareRepo.calls, isEmpty);
    expect(navigated, ['/rider/fare']);
    expect(find.text('Fare Details Screen'), findsOneWidget);
  });

  testWidgets(
      'displays Jordan tiered cash rate hint and integer-fils fare across tiers',
      (tester) async {
    final fareRepo = _OneTapFareRepository();
    final lockStore = _MemoryLockStore();
    final container = await _createSignedInRiderContainer(
      fareRepo: fareRepo,
      lockStore: lockStore,
    );
    addTearDown(container.dispose);

    final navigated = <String>[];
    await tester.pumpWidget(
      _buildRoutedApp(container, navigatedLocations: navigated),
    );
    await tester.pumpAndSettle();

    // Economy is selected initially.
    expect(find.byKey(const ValueKey('fare-formula-hint')), findsOneWidget);
    expect(
      find.text('0.50 JOD base · 0.30/km · 0.05/min · +0.20/stop'),
      findsOneWidget,
    );

    final draft = container.read(bookingControllerProvider);
    final routeResult =
        container.read(routeControllerProvider).resultFor(draft)!;
    String expectedJod({
      required int baseFils,
      required int perKmFils,
      required int perMinFils,
      required int perStopFils,
      required int minFareFils,
      required int stops,
    }) {
      final d = (routeResult.distanceMeters * perKmFils + 500) ~/ 1000;
      final t = (routeResult.durationSeconds * perMinFils + 30) ~/ 60;
      final sub = baseFils + d + t + (stops * perStopFils);
      final clamped = sub > minFareFils ? sub : minFareFils;
      final rounded = ((clamped + 25) ~/ 50) * 50;
      return (rounded / 1000).toStringAsFixed(2);
    }

    final economyExpected = expectedJod(
      baseFils: 500,
      perKmFils: 300,
      perMinFils: 50,
      perStopFils: 200,
      minFareFils: 1000,
      stops: draft.stops.length,
    );
    expect(find.text('Request Economy · JOD $economyExpected'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('vehicle-standard')));
    await tester.pumpAndSettle();
    expect(
      find.text('0.75 JOD base · 0.40/km · 0.07/min · +0.25/stop'),
      findsOneWidget,
    );
    final standardExpected = expectedJod(
      baseFils: 750,
      perKmFils: 400,
      perMinFils: 70,
      perStopFils: 250,
      minFareFils: 1500,
      stops: draft.stops.length,
    );
    expect(
      find.text('Request Standard · JOD $standardExpected'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.byKey(const ValueKey('vehicle-premium')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vehicle-premium')));
    await tester.pumpAndSettle();
    expect(
      find.text('1.20 JOD base · 0.55/km · 0.10/min · +0.35/stop'),
      findsOneWidget,
    );
    final premiumExpected = expectedJod(
      baseFils: 1200,
      perKmFils: 550,
      perMinFils: 100,
      perStopFils: 350,
      minFareFils: 2500,
      stops: draft.stops.length,
    );
    expect(
      find.text('Request Premium · JOD $premiumExpected'),
      findsOneWidget,
    );
  });

  testWidgets('fare formula hint renders in Arabic locale', (tester) async {
    final fareRepo = _OneTapFareRepository();
    final lockStore = _MemoryLockStore();
    final container = await _createSignedInRiderContainer(
      fareRepo: fareRepo,
      lockStore: lockStore,
    );
    addTearDown(container.dispose);

    final router = GoRouter(
      initialLocation: '/rider/vehicles',
      routes: [
        GoRoute(
          path: '/rider/vehicles',
          builder: (_, __) => const VehicleTypeSelectionScreen(
            enableDirectCashRequestInTest: true,
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light(),
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('بداية 0.50 د.أ · 0.30/كم · 0.05/د · +0.20/توقف'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'route summary shows pickup, stops, destination, stop count badge, and forwards stops to map',
      (tester) async {
    final fareRepo = _OneTapFareRepository();
    final lockStore = _MemoryLockStore();
    List<RideLocation>? forwardedStops;

    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
        bookingRepositoryProvider
            .overrideWith((ref) => MockBookingRepository()),
        routeRepositoryProvider.overrideWithValue(const MockRouteRepository()),
        fareRepositoryProvider.overrideWithValue(fareRepo),
        pendingFareLockStoreProvider.overrideWithValue(lockStore),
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
              key: ValueKey('captured-selection-map'),
            );
          },
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(sessionControllerProvider.notifier).signUp(
          name: 'Rider Test',
          email: 'rider.multistop@ridex.app',
          password: 'Password123!',
        );
    final userId = container.read(sessionControllerProvider).user!.id;
    fareRepo.setRiderId(userId);

    final pickup = MockData.locations[0];
    final stop1 = MockData.locations[2];
    final stop2 = MockData.locations[3];
    final destination = MockData.locations[1];

    final booking = container.read(bookingControllerProvider.notifier);
    booking.setPickup(pickup);
    booking.setDestination(destination);
    booking.addStop(stop1);
    booking.addStop(stop2);
    booking.setVehicleType(MockData.vehicleTypes.first);
    container.read(routeControllerProvider);

    final navigated = <String>[];
    await tester.pumpWidget(
      _buildRoutedApp(container, navigatedLocations: navigated),
    );
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('captured-selection-map')), findsOneWidget);
    expect(forwardedStops, hasLength(2));
    expect(forwardedStops![0].label, stop1.label);
    expect(forwardedStops![1].label, stop2.label);

    expect(find.text(pickup.label), findsOneWidget);
    expect(find.text(stop1.label), findsOneWidget);
    expect(find.text(stop2.label), findsOneWidget);
    expect(find.text(destination.label), findsOneWidget);
    expect(
      find.byKey(const ValueKey('route-summary-stops-badge')),
      findsOneWidget,
    );
    expect(find.text('2 stops'), findsOneWidget);

    final sheet = tester.widget<DraggableScrollableSheet>(
      find.byType(DraggableScrollableSheet),
    );
    expect(sheet.minChildSize, 0.42);
    expect(tester.takeException(), isNull);
  });
}
