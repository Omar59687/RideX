import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/fare_quote.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/rider_history_summary_repository.dart';
import 'package:ridex/features/history/data/trip_receipt_pdf_service.dart';
import 'package:ridex/features/history/presentation/providers/rider_canonical_trip_detail_providers.dart';
import 'package:ridex/features/history/presentation/providers/rider_history_summary_provider.dart';
import 'package:ridex/features/history/presentation/screens/rider_history_runtime_screens.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_trip_details_map.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

const _riderId = 'b5000000-0000-0000-0000-000000000001';
const _tripCompletedId = 'b5100000-0000-0000-0000-000000000001';
const _tripCancelledId = 'b5100000-0000-0000-0000-000000000002';

class _Batch5Session extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
        id: _riderId,
        name: 'Omar Ahmad',
        email: 'rider@example.invalid',
        role: RideRole.rider,
      ));
}

class _BlockedRiderSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
        id: _riderId,
        name: 'Blocked Rider',
        email: 'blocked@example.invalid',
        role: RideRole.rider,
        isBlocked: true,
      ));
}

class _Batch5FakeHistory implements RiderHistorySummaryReader {
  _Batch5FakeHistory({
    this.empty = false,
    this.failFirst = false,
    this.withNextCursor = false,
  });

  final bool empty;
  bool failFirst;
  final bool withNextCursor;
  int loadCalls = 0;

  final List<RiderHistorySummary> rows = [
    RiderHistorySummary(
      tripId: _tripCompletedId,
      version: 2,
      status: DriverTripLifecycleStatus.completed,
      createdAt: DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 1, minutes: 21)),
      completedAt: DateTime.now().toUtc().subtract(const Duration(days: 1)),
      paymentId: 'b5200000-0000-0000-0000-000000000001',
      paymentVersion: 1,
      paymentMethod: PaymentMethod.cash,
      pickupLabel: 'Zaid Ben Thabet Street 32',
      destinationLabel: 'Abdali Mall',
      fareFils: 3650,
      currency: 'JOD',
      routeDistanceMeters: 7900,
      routeDurationSeconds: 1260,
      vehicleTypeCode: 'comfort',
      stopLabels: const ['7th Circle'],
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
      tripId: _tripCancelledId,
      version: 1,
      status: DriverTripLifecycleStatus.cancelledByRider,
      createdAt: DateTime.utc(2026, 12, 14, 15, 15),
      paymentId: null,
      paymentVersion: null,
      paymentMethod: null,
      pickupLabel: 'Shmeisani',
      destinationLabel: 'Abdali Boulevard',
    ),
  ];

  @override
  Future<RiderHistorySummaryPage> readPage({
    int limit = 20,
    RiderHistorySummaryCursor? cursor,
  }) async {
    loadCalls++;
    if (failFirst) {
      failFirst = false;
      throw StateError('temporary network failure');
    }
    if (empty) {
      return RiderHistorySummaryPage(rows: const []);
    }
    if (withNextCursor && cursor == null) {
      return RiderHistorySummaryPage(
        rows: [rows.first],
        nextCursor: RiderHistorySummaryCursor(
          createdAt: rows.first.createdAt,
          tripId: rows.first.tripId,
        ),
      );
    }
    if (withNextCursor && cursor != null) {
      return RiderHistorySummaryPage(rows: [rows.last]);
    }
    return RiderHistorySummaryPage(rows: rows);
  }

  @override
  Future<RiderHistorySummary?> readExactTrip(String tripId) async {
    for (final row in rows) {
      if (row.tripId == tripId) return row;
    }
    return null;
  }
}

Future<ByteData> _diskFontLoader(String assetPath) async {
  final bytes = File(assetPath).readAsBytesSync();
  return ByteData.sublistView(bytes);
}

Widget _wrapRouter(
  GoRouter router, {
  Key? scopeKey,
  required List<Override> overrides,
  Locale locale = const Locale('en'),
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
}) {
  return ProviderScope(
    key: scopeKey,
    overrides: overrides,
    child: MaterialApp.router(
      locale: locale,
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
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ),
  );
}

void main() {
  test(
      'TripReceiptPdfService generates valid Unicode PDF in English and Arabic RTL and dispatches native open/share',
      () async {
    final tempDir = Directory.systemTemp.createTempSync('ridex_pdf_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final invoked = <String>[];
    final service = TripReceiptPdfService(
      directoryProvider: () async => tempDir,
      fontLoader: _diskFontLoader,
      platformAction: (method, path, title) async {
        invoked.add('$method:${File(path).existsSync()}');
        return 'ok';
      },
    );

    const enData = TripReceiptData(
      tripId: _tripCompletedId,
      dateTimeLabel: '18 December · 10:24 AM',
      statusLabel: 'Completed',
      pickupLabel: 'Zaid Ben Thabet Street 32',
      destinationLabel: 'Abdali Mall',
      paymentMethodLabel: 'Cash',
      totalFareLabel: '3.65 JOD',
      receiptStatusLabel: 'Verified canonical receipt issued',
      receiptNumber: 'RX-2026-0001',
      stops: ['7th Circle'],
      durationLabel: '21 min',
      distanceLabel: '7.9 km',
      rideTypeLabel: 'Comfort',
      breakdownLines: [
        (label: 'Base fare', amount: '1.00 JOD'),
        (label: 'Distance & time', amount: '2.05 JOD'),
        (label: 'Stops fee (1)', amount: '0.60 JOD'),
      ],
    );
    final enFile = await service.saveReceiptPdf(enData);
    expect(enFile.existsSync(), isTrue);
    final enBytes = enFile.readAsBytesSync();
    expect(String.fromCharCodes(enBytes.take(8)), startsWith('%PDF-1.'));
    expect(enBytes.length, greaterThan(2000));

    const arData = TripReceiptData(
      tripId: _tripCompletedId,
      dateTimeLabel: '18 ديسمبر · 10:24 ص',
      statusLabel: 'مكتملة',
      pickupLabel: 'شارع زيد بن ثابت 32',
      destinationLabel: 'العبدلي مول',
      paymentMethodLabel: 'نقدي',
      totalFareLabel: '3.65 د.أ',
      receiptStatusLabel: 'تم التحقق من إصدار الإيصال',
      receiptNumber: 'RX-2026-0001',
      isArabic: true,
      stops: ['الدوار السابع'],
      durationLabel: '21 د',
      distanceLabel: '7.9 كم',
      rideTypeLabel: 'مريح',
    );
    final arFile = await service.saveReceiptPdf(arData);
    expect(arFile.existsSync(), isTrue);
    final arBytes = arFile.readAsBytesSync();
    expect(String.fromCharCodes(arBytes.take(8)), startsWith('%PDF-1.'));
    expect(arBytes.length, greaterThan(2000));

    await service.openReceiptPdf(arFile);
    await service.shareReceiptPdf(arFile);
    expect(invoked, ['openPdf:true', 'sharePdf:true']);
  });

  testWidgets(
    'Activity Option A verifies Light/Dark EN & AR RTL, Arabic months, fares, empty, pagination, error recovery, and 2x scale',
    (tester) async {
      final history = _Batch5FakeHistory(failFirst: true, withNextCursor: true);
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
        ],
      );
      addTearDown(router.dispose);

      // Error recovery first
      await tester.pumpWidget(
        _wrapRouter(
          router,
          overrides: [
            sessionControllerProvider.overrideWith(_Batch5Session.new),
            riderHistorySummaryRepositoryProvider.overrideWithValue(history),
          ],
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Trip history could not be verified.'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      // Page 1 loaded with real fare + Load more button
      expect(find.text('Abdali Mall'), findsOneWidget);
      expect(find.text('3.65 JOD'), findsOneWidget);
      expect(find.text('Load more'), findsOneWidget);

      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(find.text('Abdali Boulevard'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);

      // Dark Arabic RTL: localized month names (ديسمبر), no English December
      await tester.pumpWidget(
        _wrapRouter(
          router,
          overrides: [
            sessionControllerProvider.overrideWith(_Batch5Session.new),
            riderHistorySummaryRepositoryProvider.overrideWithValue(history),
          ],
          locale: const Locale('ar'),
          themeMode: ThemeMode.dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('النشاط'), findsAtLeastNWidgets(1));
      expect(find.text('أمس'), findsOneWidget);
      expect(find.text('14 ديسمبر'), findsOneWidget);
      expect(find.textContaining('December'), findsNothing);
      expect(find.text('3.65 د.أ'), findsOneWidget);

      // Empty history state
      final emptyRepo = _Batch5FakeHistory(empty: true);
      await tester.pumpWidget(
        _wrapRouter(
          router,
          overrides: [
            sessionControllerProvider.overrideWith(_Batch5Session.new),
            riderHistorySummaryRepositoryProvider.overrideWithValue(emptyRepo),
          ],
          locale: const Locale('ar'),
          themeMode: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('لا توجد رحلات بعد'), findsOneWidget);

      // Authorization boundary: blocked rider sees localized denial
      await tester.pumpWidget(
        _wrapRouter(
          router,
          scopeKey: const ValueKey('blocked-rider-scope'),
          overrides: [
            sessionControllerProvider.overrideWith(_BlockedRiderSession.new),
            riderHistorySummaryRepositoryProvider.overrideWithValue(history),
          ],
          locale: const Locale('ar'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('سجّل الدخول كراكب لعرض رحلاتك.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Trip Details Option B displays real stops, metrics, itemized breakdown, complete Arabic localization, and guards unverified PDF',
    (tester) async {
      final history = _Batch5FakeHistory();
      final tempDir = Directory.systemTemp.createTempSync('ridex_td_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final router = GoRouter(
        initialLocation: '/history/$_tripCompletedId',
        routes: [
          GoRoute(
            path: '/history',
            builder: (_, __) => const RoleAwareHistoryRoute(),
          ),
          GoRoute(
            path: '/history/:tripId',
            builder: (_, state) => RiderCanonicalHistoryDetailScreen(
              tripId: state.pathParameters['tripId']!,
              pdfService: TripReceiptPdfService(
                directoryProvider: () async => tempDir,
                fontLoader: _diskFontLoader,
              ),
            ),
          ),
          GoRoute(
            path: '/rider/profile-help',
            builder: (_, __) => const Scaffold(body: Text('Help & Support')),
          ),
        ],
      );
      addTearDown(router.dispose);

      // Light English: real stops, metrics, breakdown
      await tester.pumpWidget(
        _wrapRouter(
          router,
          overrides: [
            sessionControllerProvider.overrideWith(_Batch5Session.new),
            riderHistorySummaryRepositoryProvider.overrideWithValue(history),
            riderExactCanonicalCashTripProvider(_tripCompletedId)
                .overrideWith((ref) async => null),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Trip details'), findsOneWidget);
      expect(find.byType(HeritageTripDetailsMap), findsOneWidget);
      expect(find.text('Zaid Ben Thabet Street 32'), findsOneWidget);
      expect(find.text('7th Circle'), findsOneWidget);
      expect(find.text('Stop 1'), findsOneWidget);
      expect(find.text('Abdali Mall'), findsOneWidget);
      expect(find.text('21 min'), findsOneWidget);
      expect(find.text('7.9 km'), findsOneWidget);
      expect(find.text('Comfort'), findsOneWidget);
      expect(find.text('3.65 JOD'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('td-breakdown-toggle')),
      );
      await tester.tap(find.byKey(const ValueKey('td-breakdown-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Base fare'), findsOneWidget);
      expect(find.text('1.00 JOD'), findsOneWidget);
      expect(find.text('Distance & time'), findsOneWidget);
      expect(find.text('2.05 JOD'), findsOneWidget);
      expect(find.text('Stops fee (1)'), findsOneWidget);
      expect(find.text('0.60 JOD'), findsOneWidget);

      // Dark Arabic RTL: full localization, zero English verification leakage
      await tester.pumpWidget(
        _wrapRouter(
          router,
          overrides: [
            sessionControllerProvider.overrideWith(_Batch5Session.new),
            riderHistorySummaryRepositoryProvider.overrideWithValue(history),
            riderExactCanonicalCashTripProvider(_tripCompletedId)
                .overrideWith((ref) async => null),
          ],
          locale: const Locale('ar'),
          themeMode: ThemeMode.dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('تفاصيل الرحلة'), findsOneWidget);
      expect(find.textContaining('ديسمبر'), findsOneWidget);
      expect(find.textContaining('December'), findsNothing);
      expect(find.text('21 د'), findsOneWidget);
      expect(find.text('7.9 كم'), findsOneWidget);
      expect(find.text('مريح'), findsOneWidget);
      expect(
          find.text('تعذر التحقق من الدفع النقدي والإيصال.'), findsOneWidget);
      expect(
        find.text('Cash payment and receipt could not be verified.'),
        findsNothing,
      );
      expect(find.text('إعادة التحقق من تفاصيل الدفع النقدي'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
