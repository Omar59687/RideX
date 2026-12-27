import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/p9_backend/p9_engagement_routes.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/fake_trip_rating_repository.dart';
import 'package:ridex/features/p9_engagement/trip_rating_contract.dart';
import 'package:ridex/features/p9_engagement/trip_rating_controller.dart';
import 'package:ridex/features/p9_engagement/trip_rating_history_screen.dart';
import 'package:ridex/features/p9_engagement/trip_rating_submission_screen.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

void main() {
  Widget wrapApp(
    Widget child, {
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
  }) {
    return MaterialApp(
      locale: locale,
      theme: ThemeData(brightness: brightness, useMaterial3: true),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: child,
    );
  }

  group('TripRatingHistoryScreen Heritage polish', () {
    testWidgets('Driver empty state shows role-aware EN copy', (tester) async {
      final repo = FakeTripRatingRepository(
        currentRiderId: 'rider-1',
        completedTrips: const {},
      );
      final controller = TripRatingController(repository: repo);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrapApp(
          TripRatingHistoryScreen(
            controller: controller,
            isDriverView: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Received Ratings'), findsOneWidget);
      expect(find.text('No passenger ratings received yet.'), findsOneWidget);
      expect(find.byKey(const Key('p9-rating-history-empty')), findsOneWidget);
      expect(find.text('You have not rated any trips yet.'), findsNothing);
    });

    testWidgets('Driver ratings list renders summary hero and tag pills',
        (tester) async {
      final repo = _StaticRatingRepository([
        TripRating(
          id: 'r-1',
          tripId: 'trip-101',
          riderId: 'rider-1',
          driverId: 'driver-1',
          stars: 5,
          comment: 'professional, friendly',
          createdAt: DateTime.utc(2026, 12, 10, 14, 30),
        ),
        TripRating(
          id: 'r-2',
          tripId: 'trip-102',
          riderId: 'rider-2',
          driverId: 'driver-1',
          stars: 4,
          comment: 'Smooth and polite ride',
          createdAt: DateTime.utc(2026, 12, 11, 9, 15),
        ),
      ]);
      final controller = TripRatingController(repository: repo);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrapApp(
          TripRatingHistoryScreen(
            controller: controller,
            isDriverView: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Received Ratings'), findsOneWidget);
      expect(
          find.byKey(const Key('p9-rating-history-summary')), findsOneWidget);
      expect(find.text('4.5'), findsOneWidget);
      expect(find.text('2 ratings received'), findsOneWidget);
      expect(find.text('Professional'), findsOneWidget);
      expect(find.text('Friendly'), findsOneWidget);
      expect(find.text('Smooth and polite ride'), findsOneWidget);
      expect(find.text('Trip: trip-101'), findsOneWidget);
      expect(find.text('Trip: trip-102'), findsOneWidget);
      // Human-formatted date instead of raw ISO timestamp
      expect(find.textContaining('2026-12-10T'), findsNothing);
      expect(find.textContaining('Received'), findsWidgets);
    });

    testWidgets('Rider view preserves copy and supports Dark mode + AR RTL',
        (tester) async {
      final repo = FakeTripRatingRepository(
        currentRiderId: 'rider-1',
        completedTrips: const {},
        seed: [
          TripRating(
            id: 'r-ar-1',
            tripId: 'trip-ar',
            riderId: 'rider-1',
            driverId: 'driver-1',
            stars: 5,
            comment: 'clean_car, on_time',
            createdAt: DateTime.utc(2026, 12, 5, 11, 0),
          ),
        ],
      );
      final controller = TripRatingController(repository: repo);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrapApp(
          TripRatingHistoryScreen(controller: controller),
          locale: const Locale('ar'),
          brightness: Brightness.dark,
        ),
      );
      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, HeritageHomePalette.dark.bg);
      expect(find.text('تقييمات رحلاتي'), findsOneWidget);
      expect(find.text('5.0'), findsWidgets);
      expect(find.text('تقييم واحد مرسل'), findsOneWidget);
      expect(find.text('سيارة نظيفة'), findsOneWidget);
      expect(find.text('في الوقت المحدد'), findsOneWidget);
      expect(find.text('الرحلة: trip-ar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Driver Arabic empty state renders cleanly in Dark mode',
        (tester) async {
      final repo = FakeTripRatingRepository(
        currentRiderId: 'rider-1',
        completedTrips: const {},
      );
      final controller = TripRatingController(repository: repo);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrapApp(
          TripRatingHistoryScreen(
            controller: controller,
            isDriverView: true,
          ),
          locale: const Locale('ar'),
          brightness: Brightness.dark,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('التقييمات المستلمة'), findsOneWidget);
      expect(find.text('لم تستلم تقييمات من الركاب بعد.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('P9TripRatingHistoryRoute wiring and unavailable screen', () {
    testWidgets('Passes isDriverView true for driver and false for rider',
        (tester) async {
      final driverRepo = FakeTripRatingRepository(
        currentRiderId: 'rider-1',
        completedTrips: const {},
      );
      final driverController = TripRatingController(repository: driverRepo);
      addTearDown(driverController.dispose);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('driver-scope'),
          overrides: [
            sessionControllerProvider.overrideWith(
              () => _TestSession(_user('driver-1', RideRole.driver)),
            ),
            p9TripRatingControllerProvider.overrideWithValue(driverController),
          ],
          child: const MaterialApp(
            home: P9TripRatingHistoryRoute(requiredRole: RideRole.driver),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final driverScreen = tester.widget<TripRatingHistoryScreen>(
        find.byType(TripRatingHistoryScreen),
      );
      expect(driverScreen.isDriverView, isTrue);
      expect(find.text('Received Ratings'), findsOneWidget);

      final riderRepo = FakeTripRatingRepository(
        currentRiderId: 'rider-1',
        completedTrips: const {},
      );
      final riderController = TripRatingController(repository: riderRepo);
      addTearDown(riderController.dispose);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('rider-scope'),
          overrides: [
            sessionControllerProvider.overrideWith(
              () => _TestSession(_user('rider-1', RideRole.rider)),
            ),
            p9TripRatingControllerProvider.overrideWithValue(riderController),
          ],
          child: const MaterialApp(
            home: P9TripRatingHistoryRoute(requiredRole: RideRole.rider),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final riderScreen = tester.widget<TripRatingHistoryScreen>(
        find.byType(TripRatingHistoryScreen),
      );
      expect(riderScreen.isDriverView, isFalse);
      expect(find.text('My Trip Ratings'), findsOneWidget);
    });

    testWidgets('Unavailable screen uses Heritage palette and recovery button',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionControllerProvider.overrideWith(
              () => _TestSession(_user('driver-1', RideRole.driver)),
            ),
            supabaseClientProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
            home: const P9TripRatingHistoryRoute(requiredRole: RideRole.driver),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, HeritageHomePalette.dark.bg);
      expect(
        find.text('This authenticated feature is unavailable.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('p9-unavailable-back-button')),
        findsOneWidget,
      );
    });
  });

  group('TripRatingSubmissionScreen Heritage polish', () {
    testWidgets('Star labels update across 1 to 5 in EN and AR',
        (tester) async {
      final repo = FakeTripRatingRepository(
        currentRiderId: 'rider-1',
        completedTrips: const {
          'trip-1': FakeCompletedTrip(
            riderId: 'rider-1',
            driverId: 'driver-1',
          ),
        },
      );
      final controller = TripRatingController(repository: repo);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrapApp(
          TripRatingSubmissionScreen(
            controller: controller,
            tripId: 'trip-1',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('p9-rating-star-prompt')), findsOneWidget);

      const enLabels = ['Poor', 'Fair', 'Good', 'Great', 'Excellent!'];
      for (var i = 1; i <= 5; i++) {
        await tester.tap(find.byKey(Key('p9-rating-star-$i')));
        await tester.pumpAndSettle();
        expect(find.text(enLabels[i - 1]), findsOneWidget);
      }

      await tester.pumpWidget(
        wrapApp(
          TripRatingSubmissionScreen(
            controller: controller,
            tripId: 'trip-1',
          ),
          locale: const Locale('ar'),
          brightness: Brightness.dark,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ممتاز!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Back button appears when pushed and pops cleanly',
        (tester) async {
      final repo = FakeTripRatingRepository(
        currentRiderId: 'rider-1',
        completedTrips: const {
          'trip-1': FakeCompletedTrip(
            riderId: 'rider-1',
            driverId: 'driver-1',
          ),
        },
      );
      final controller = TripRatingController(repository: repo);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TripRatingSubmissionScreen(
                        controller: controller,
                        tripId: 'trip-1',
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('p9-rating-back')), findsOneWidget);
      await tester.tap(find.byKey(const Key('p9-rating-back')));
      await tester.pumpAndSettle();

      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets(
        'Post-submit state displays Back to Home action and routes to /rider/home',
        (tester) async {
      final repo = FakeTripRatingRepository(
        currentRiderId: 'rider-1',
        completedTrips: const {
          'trip-1': FakeCompletedTrip(
            riderId: 'rider-1',
            driverId: 'driver-1',
          ),
        },
      );
      final controller = TripRatingController(repository: repo);
      addTearDown(controller.dispose);

      final router = GoRouter(
        initialLocation: '/rate',
        routes: [
          GoRoute(
            path: '/rate',
            builder: (_, __) => TripRatingSubmissionScreen(
              controller: controller,
              tripId: 'trip-1',
            ),
          ),
          GoRoute(
            path: '/rider/home',
            builder: (_, __) => const Scaffold(
              body: Center(child: Text('Rider Home Destination')),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('p9-rating-star-5')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('p9-rating-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('p9-rating-success')), findsOneWidget);
      expect(find.byKey(const Key('p9-rating-submit')), findsNothing);
      expect(find.byKey(const Key('p9-rating-done')), findsOneWidget);

      await tester.tap(find.byKey(const Key('p9-rating-done')));
      await tester.pumpAndSettle();

      expect(find.text('Rider Home Destination'), findsOneWidget);
    });
  });
}

final class _StaticRatingRepository implements TripRatingRepository {
  _StaticRatingRepository(this.items);

  final List<TripRating> items;

  @override
  Future<List<TripRating>> listMyRatings() async => items;

  @override
  Future<TripRating> submitRating(SubmitTripRatingRequest request) =>
      throw UnimplementedError();
}

final class _TestSession extends SessionController {
  _TestSession(this.actor);

  final AppUser actor;

  @override
  SessionState build() => SessionState.fromUser(actor);
}

AppUser _user(String id, RideRole role) => AppUser(
      id: id,
      name: 'Test User',
      email: 'test@example.test',
      role: role,
      driverApprovalStatus:
          role == RideRole.driver ? DriverApprovalStatus.approved : null,
    );
