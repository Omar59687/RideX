import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/rider_history_summary_repository.dart';
import 'package:ridex/features/history/presentation/providers/rider_canonical_trip_detail_providers.dart';
import 'package:ridex/features/history/presentation/providers/rider_history_summary_provider.dart';
import 'package:ridex/features/history/presentation/screens/rider_history_runtime_screens.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

const _riderId = 'b5000000-0000-0000-0000-000000000001';
const _t1 = 'b5100000-0000-0000-0000-000000000001';
const _t2 = 'b5100000-0000-0000-0000-000000000002';
const _t3 = 'b5100000-0000-0000-0000-000000000003';
const _t4 = 'b5100000-0000-0000-0000-000000000004';
const _t5 = 'b5100000-0000-0000-0000-000000000005';

class _CaptureSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
        id: _riderId,
        name: 'Omar Ahmad',
        email: 'rider@example.invalid',
        role: RideRole.rider,
      ));
}

class _CaptureHistoryRepo implements RiderHistorySummaryReader {
  _CaptureHistoryRepo({
    required this.isArabic,
    this.empty = false,
    this.fail = false,
  });

  final bool isArabic;
  final bool empty;
  final bool fail;

  List<RiderHistorySummary> get _rows {
    final now = DateTime.now().toUtc();
    final yesterday = now.subtract(const Duration(days: 1));
    final earlier = DateTime.utc(now.year, 12, 14, 15, 15);
    return [
      RiderHistorySummary(
        tripId: _t1,
        version: 2,
        status: DriverTripLifecycleStatus.completed,
        createdAt: now,
        completedAt: now.add(const Duration(minutes: 21)),
        paymentId: 'b5200000-0000-0000-0000-000000000001',
        paymentVersion: 1,
        paymentMethod: PaymentMethod.cash,
        pickupLabel: isArabic
            ? 'شارع زيد بن ثابت 32'
            : 'Zaid Ben Thabet Street 32',
        destinationLabel: isArabic ? 'العبدلي مول' : 'Abdali Mall',
        fareFils: 3650,
        currency: 'JOD',
        routeDistanceMeters: 7900,
        routeDurationSeconds: 1260,
        vehicleTypeCode: 'comfort',
        stopLabels: [isArabic ? 'الدوار السابع' : '7th Circle'],
        fareBreakdown: const FareBreakdown(
          baseFareFils: 1000,
          distanceFils: 1550,
          durationFils: 500,
          stopsFils: 600,
          subtotalFils: 3650,
          minimumFareFils: 1000,
          roundingIncrementFils: 50,
          fixedFareFils: 3650,
        ),
      ),
      RiderHistorySummary(
        tripId: _t2,
        version: 2,
        status: DriverTripLifecycleStatus.completed,
        createdAt: now.subtract(const Duration(minutes: 45)),
        paymentId: 'b5200000-0000-0000-0000-000000000002',
        paymentVersion: 1,
        paymentMethod: PaymentMethod.cash,
        pickupLabel: isArabic ? 'شارع مكة' : 'Mecca Street',
        destinationLabel: isArabic ? 'مكة مول' : 'Mecca Mall',
        fareFils: 5200,
        currency: 'JOD',
      ),
      RiderHistorySummary(
        tripId: _t3,
        version: 2,
        status: DriverTripLifecycleStatus.completed,
        createdAt: yesterday,
        paymentId: 'b5200000-0000-0000-0000-000000000003',
        paymentVersion: 1,
        paymentMethod: PaymentMethod.cash,
        pickupLabel: isArabic ? 'عمّان' : 'Amman',
        destinationLabel: isArabic ? 'جبل عمّان' : 'Jabal Amman',
        fareFils: 3800,
        currency: 'JOD',
      ),
      RiderHistorySummary(
        tripId: _t4,
        version: 1,
        status: DriverTripLifecycleStatus.cancelledByRider,
        createdAt: earlier,
        paymentId: null,
        paymentVersion: null,
        paymentMethod: null,
        pickupLabel: isArabic ? 'العبدلي' : 'Al Abdali',
        destinationLabel: isArabic ? 'بوليفارد العبدلي' : 'Abdali Boulevard',
        vehicleTypeCode: 'economy',
      ),
      RiderHistorySummary(
        tripId: _t5,
        version: 2,
        status: DriverTripLifecycleStatus.completed,
        createdAt: earlier.subtract(const Duration(hours: 7)),
        paymentId: 'b5200000-0000-0000-0000-000000000005',
        paymentVersion: 1,
        paymentMethod: PaymentMethod.cash,
        pickupLabel: isArabic
            ? 'شارع الملك عبدالله الثاني'
            : 'King Abdullah II Street',
        destinationLabel: isArabic ? 'سيتي مول' : 'City Mall',
        fareFils: 5000,
        currency: 'JOD',
      ),
    ];
  }

  @override
  Future<RiderHistorySummaryPage> readPage({
    int limit = 20,
    RiderHistorySummaryCursor? cursor,
  }) async {
    if (fail) throw StateError('offline');
    if (empty) return RiderHistorySummaryPage(rows: const []);
    return RiderHistorySummaryPage(rows: _rows);
  }

  @override
  Future<RiderHistorySummary?> readExactTrip(String tripId) async {
    if (fail) throw StateError('offline');
    for (final row in _rows) {
      if (row.tripId == tripId) return row;
    }
    return null;
  }
}

Widget _appFor({
  required String initialLocation,
  required bool isArabic,
  required ThemeMode themeMode,
  required ValueKey<String> key,
  bool empty = false,
  bool fail = false,
}) {
  final repo = _CaptureHistoryRepo(
    isArabic: isArabic,
    empty: empty,
    fail: fail,
  );
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/history',
        builder: (_, __) => const RiderCanonicalHistoryScreen(),
      ),
      GoRoute(
        path: '/history/:tripId',
        builder: (_, state) => RiderCanonicalHistoryDetailScreen(
          tripId: state.pathParameters['tripId']!,
        ),
      ),
      GoRoute(path: '/rider/home', builder: (_, __) => const Scaffold()),
      GoRoute(path: '/rider/saved-places', builder: (_, __) => const Scaffold()),
      GoRoute(path: '/rider/profile', builder: (_, __) => const Scaffold()),
      GoRoute(path: '/rider/profile-help', builder: (_, __) => const Scaffold()),
    ],
  );

  return ProviderScope(
    key: key,
    overrides: [
      sessionControllerProvider.overrideWith(_CaptureSession.new),
      riderHistorySummaryRepositoryProvider.overrideWithValue(repo),
      riderExactCanonicalCashTripProvider(_t1)
          .overrideWith((ref) async => null),
    ],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      locale: Locale(isArabic ? 'ar' : 'en'),
      themeMode: themeMode,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  );
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capture Batch 5 final audit screenshots', (tester) async {
    await binding.convertFlutterSurfaceToImage();

    Future<void> snap(String name) async {
      await tester.pumpAndSettle(const Duration(milliseconds: 350));
      await binding.takeScreenshot(name);
    }

    // Activity 4 modes + empty + error
    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-act-light-en'),
      initialLocation: '/history',
      isArabic: false,
      themeMode: ThemeMode.light,
    ));
    await snap('audit-act-light-en');

    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-act-dark-en'),
      initialLocation: '/history',
      isArabic: false,
      themeMode: ThemeMode.dark,
    ));
    await snap('audit-act-dark-en');

    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-act-light-ar'),
      initialLocation: '/history',
      isArabic: true,
      themeMode: ThemeMode.light,
    ));
    await snap('audit-act-light-ar');

    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-act-dark-ar'),
      initialLocation: '/history',
      isArabic: true,
      themeMode: ThemeMode.dark,
    ));
    await snap('audit-act-dark-ar');

    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-act-empty'),
      initialLocation: '/history',
      isArabic: false,
      themeMode: ThemeMode.light,
      empty: true,
    ));
    await snap('audit-act-empty');

    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-act-error'),
      initialLocation: '/history',
      isArabic: false,
      themeMode: ThemeMode.light,
      fail: true,
    ));
    await snap('audit-act-error');

    // Trip Details 4 modes + breakdown + cancelled
    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-td-light-en'),
      initialLocation: '/history/$_t1',
      isArabic: false,
      themeMode: ThemeMode.light,
    ));
    await snap('audit-td-light-en');

    await tester.tap(find.byKey(const ValueKey('td-breakdown-toggle')));
    await snap('audit-td-breakdown');

    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-td-dark-en'),
      initialLocation: '/history/$_t1',
      isArabic: false,
      themeMode: ThemeMode.dark,
    ));
    await snap('audit-td-dark-en');

    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-td-light-ar'),
      initialLocation: '/history/$_t1',
      isArabic: true,
      themeMode: ThemeMode.light,
    ));
    await snap('audit-td-light-ar');

    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-td-dark-ar'),
      initialLocation: '/history/$_t1',
      isArabic: true,
      themeMode: ThemeMode.dark,
    ));
    await snap('audit-td-dark-ar');

    await tester.pumpWidget(_appFor(
      key: const ValueKey('audit-td-cancelled'),
      initialLocation: '/history/$_t4',
      isArabic: false,
      themeMode: ThemeMode.light,
    ));
    await snap('audit-td-cancelled');
  });
}
