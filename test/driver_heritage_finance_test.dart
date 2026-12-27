import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_finance/driver_earnings_screen.dart';
import 'package:ridex/features/driver_finance/driver_finance_providers.dart';
import 'package:ridex/features/driver_finance/driver_heritage_cash_screen.dart';
import 'package:ridex/features/history/data/driver_cash_records.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/history/presentation/screens/driver_canonical_history_screens.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

import 'helpers/driver_finance_fixture.dart';
import 'helpers/driver_journey_fixture.dart';
import 'helpers/fake_canonical_driver_port.dart' as ids;

Future<void> _route(
  WidgetTester tester,
  String path,
  DriverFinanceFixture fixture,
  Future<void> Function(ProviderContainer) verify, {
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
  JourneySession? session,
}) async {
  final container =
      ProviderContainer(overrides: fixture.overrides(session: session));
  final router = container.read(appRouterProvider);
  try {
    router.go(path);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        locale: locale,
        theme: brightness == Brightness.dark
            ? AppTheme.dark(locale: locale)
            : AppTheme.light(locale: locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await tester.pumpAndSettle();
    await verify(container);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    container.dispose();
    await tester.pump();
  }
}

class _DelayedReceiptFixture extends DriverFinanceFixture {
  final response = Completer<DriverCashReceipt?>();
  @override
  Future<DriverCashReceipt?> readCashReceipt(String tripId) => response.future;
}

class _MultiTripFinanceFixture extends DriverFinanceFixture {
  static const secondTripId = 'a8100000-0000-0000-0000-000000000099';

  DriverTripHistoryTrip secondCompletedTrip() {
    final created = driverFinanceNow.subtract(const Duration(hours: 2));
    return DriverTripHistoryTrip(
      tripId: secondTripId,
      driverId: ids.driverId,
      version: 4,
      status: DriverTripLifecycleStatus.completed,
      createdAt: created,
      updatedAt: created.add(const Duration(minutes: 15)),
      pickup: DriverFinanceFixture.pickup,
      destination: const DriverHistoryLocation(
          latitude: 31.97, longitude: 35.90, label: 'Taj Mall'),
      cashFareFils: 3800,
    );
  }

  @override
  Future<List<DriverCompletedCashTrip>> readCompletedCashPage(
    DriverEarningsWindow window, {
    String? afterTripId,
  }) async {
    dates.add(window);
    if (afterTripId != null) return [];
    final first = trip(driverFinanceCompletedId);
    final second = secondCompletedTrip();
    final rows = [
      DriverCompletedCashTrip(first, first.updatedAt),
      DriverCompletedCashTrip(second, second.updatedAt),
    ]..sort((a, b) => a.trip.tripId.compareTo(b.trip.tripId));
    return rows
        .where((r) =>
            !r.completedAt.isBefore(window.start) &&
            !r.completedAt.isAfter(window.asOf))
        .toList();
  }

  @override
  Future<DriverCashReceipt?> readCashReceipt(String tripId) async {
    if (tripId == driverFinanceCompletedId) {
      return DriverCashReceipt(
        tripId: tripId,
        number: 'RX-5200',
        amountFils: 5200,
        issuedAt: driverFinanceNow.subtract(const Duration(minutes: 39)),
      );
    }
    if (tripId == secondTripId) {
      return DriverCashReceipt(
        tripId: tripId,
        number: 'RX-3800',
        amountFils: 3800,
        issuedAt: driverFinanceNow.subtract(const Duration(hours: 1)),
      );
    }
    return null;
  }
}

class _FailingThenRecoveringFinanceFixture extends DriverFinanceFixture {
  bool shouldFail = true;
  int historyReads = 0;

  @override
  Future<DriverTripHistoryPage> readPage(
      {int limit = 20, DriverTripHistoryCursor? cursor}) async {
    historyReads++;
    if (shouldFail) throw StateError('temporary outage');
    return super.readPage(limit: limit, cursor: cursor);
  }

  @override
  Future<List<DriverCompletedCashTrip>> readCompletedCashPage(
    DriverEarningsWindow window, {
    String? afterTripId,
  }) async {
    if (shouldFail) throw StateError('temporary outage');
    return super.readCompletedCashPage(window, afterTripId: afterTripId);
  }
}

void main() {
  test('Jordan midnight, Saturday week and December month boundaries are UTC',
      () {
    final now = DateTime.utc(2026, 12, 18, 21);
    expect(DriverEarningsWindow(DriverEarningsPeriod.today, now).start, now);
    expect(DriverEarningsWindow(DriverEarningsPeriod.week, now).start, now);
    expect(DriverEarningsWindow(DriverEarningsPeriod.month, now).start,
        DateTime.utc(2026, 11, 30, 21));
  });

  testWidgets('production earnings sums verified fils and changes date ranges',
      (tester) async {
    final fixture = DriverFinanceFixture();
    await _route(tester, '/driver/earnings', fixture, (_) async {
      expect(find.byType(DriverEarningsScreen), findsOneWidget);
      expect(find.text('5.20 JOD'), findsWidgets);
      for (final label in ['Today', 'Month']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(fixture.dates.map((window) => window.period), [
        DriverEarningsPeriod.week,
        DriverEarningsPeriod.today,
        DriverEarningsPeriod.month,
      ]);
    });
  });

  testWidgets('missing receipt is unavailable without treating it as zero',
      (tester) async {
    await _route(
        tester, '/driver/earnings', DriverFinanceFixture(withReceipt: false),
        (_) async {
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('0.00 JOD'), findsNothing);
      expect(find.textContaining('Some receipts'), findsOneWidget);
    });
  });

  testWidgets('empty Cash period explicitly has no completed trips',
      (tester) async {
    await _route(tester, '/driver/earnings', DriverFinanceFixture(empty: true),
        (_) async {
      expect(
          find.text('No completed Cash trips in this period.'), findsOneWidget);
      expect(find.text('Go to Driver Home'), findsOneWidget);
    });
  });

  testWidgets('week view shows all 7 Jordan days Sat-Fri and month shows W1-W5',
      (tester) async {
    final fixture = DriverFinanceFixture();
    await _route(tester, '/driver/earnings', fixture, (_) async {
      for (final day in ['Sat', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri']) {
        expect(find.text(day), findsOneWidget);
      }
      await tester.ensureVisible(find.text('Sat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sat'));
      await tester.pumpAndSettle();
      expect(find.textContaining('0.00 JOD'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      for (final week in ['W1', 'W2', 'W3', 'W4', 'W5']) {
        expect(find.text(week), findsOneWidget);
      }
    });
  });

  testWidgets('production history filters and loads the next canonical page',
      (tester) async {
    final fixture = DriverFinanceFixture(paginate: true);
    await _route(tester, '/history', fixture, (_) async {
      expect(find.byType(DriverCanonicalHistoryScreen), findsOneWidget);
      expect(find.text('Abdali Mall'), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey('driver-history-filter-cancelled')));
      await tester.pumpAndSettle();
      expect(find.text('Abdali Mall'), findsNothing);
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(find.text('University of Jordan'), findsOneWidget);
      expect(fixture.pageReads, 2);
    });
  });

  testWidgets('completed status and owned detail use matching receipt evidence',
      (tester) async {
    final fixture = DriverFinanceFixture();
    await _route(
        tester, '/driver/completed?trip=$driverFinanceCompletedId', fixture,
        (_) async {
      expect(find.byType(DriverHeritageCashScreen), findsOneWidget);
      expect(find.text('Trip completed'), findsOneWidget);
      expect(find.textContaining('RX-5200'), findsOneWidget);
      expect(find.text('Confirm cash received'), findsNothing);
    });
    await _route(tester, '/history/$driverFinanceCancelledId', fixture,
        (_) async {
      expect(find.textContaining('RX-5200'), findsNothing);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('Get help with this ride'), findsNothing);
    });
  });

  test('late Cash receipt cannot publish across session replacement', () async {
    final fixture = _DelayedReceiptFixture();
    final session = JourneySession();
    final container = ProviderContainer(overrides: [
      ...fixture.overrides(session: session),
      driverCashRecordsProvider.overrideWith((ref) =>
          ref.watch(sessionControllerProvider).user?.id == ids.driverId
              ? fixture
              : null),
    ]);
    final provider = driverCashReceiptProvider(driverFinanceCompletedId);
    final subscription = container.listen(provider, (_, __) {});
    try {
      final old = container.read(provider.future);
      session.replace();
      fixture.response.complete(DriverCashReceipt(
        tripId: driverFinanceCompletedId,
        number: 'RX-5200',
        amountFils: 5200,
        issuedAt: driverFinanceNow,
      ));
      expect(await old, isNull);
    } finally {
      subscription.close();
      container.dispose();
    }
  });

  testWidgets('2+ completed trips sum cleanly and cancelled trips render',
      (tester) async {
    final fixture = _MultiTripFinanceFixture();
    await _route(tester, '/driver/earnings', fixture, (_) async {
      expect(find.byType(DriverEarningsScreen), findsOneWidget);
      expect(find.text('9.00 JOD'), findsOneWidget);
      expect(find.text('4.50 JOD'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Cancelled trips'), findsWidgets);
      await tester.ensureVisible(find.text('University of Jordan'));
      await tester.pumpAndSettle();
      expect(find.text('University of Jordan'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);
      await tester.tap(find.text('University of Jordan'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsOneWidget);
    });
  });

  testWidgets('Arabic RTL renders cancelled trips cleanly at 360dp',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await _route(tester, '/driver/earnings', _MultiTripFinanceFixture(),
        (_) async {
      expect(find.text('الرحلات الملغاة'), findsOneWidget);
      expect(find.text('ملغاة'), findsOneWidget);
      expect(find.text('9.00 د.أ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, locale: const Locale('ar'));
  });

  testWidgets('earnings retry invalidates both earnings and cancelled trips',
      (tester) async {
    final fixture = _FailingThenRecoveringFinanceFixture();
    await _route(tester, '/driver/earnings', fixture, (_) async {
      expect(find.text('Earnings could not be verified.'), findsOneWidget);
      final historyReadsBeforeRetry = fixture.historyReads;
      fixture.shouldFail = false;

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('5.20 JOD'), findsWidgets);
      expect(fixture.historyReads, greaterThan(historyReadsBeforeRetry));
    });
  });

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    for (final mode in Brightness.values) {
      testWidgets('production earnings ${locale.languageCode} ${mode.name}',
          (tester) async {
        await _route(tester, '/driver/earnings', DriverFinanceFixture(),
            (_) async {
          final localeArabic = locale.languageCode == 'ar';
          final ctx = tester
              .element(find.text(localeArabic ? 'الأرباح' : 'Earnings').first);
          expect(Directionality.of(ctx),
              localeArabic ? TextDirection.rtl : TextDirection.ltr);
          expect(Theme.of(ctx).brightness, mode);
        }, locale: locale, brightness: mode);
      });
    }
  }
}
