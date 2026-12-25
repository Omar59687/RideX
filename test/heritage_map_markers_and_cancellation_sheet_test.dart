import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/widgets/google_driver_trip_journey_map.dart';
import 'package:ridex/core/widgets/heritage_cancellation_sheet.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

Widget _wrap({
  required Widget child,
  ThemeMode themeMode = ThemeMode.light,
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    themeMode: themeMode,
    locale: locale,
    home: Directionality(
      textDirection:
          locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  group('HeritageMapMarkers', () {
    test('stopPin clamps safely and fallback bundle never throws', () {
      final fallback = HeritageMapMarkerBundle.fallback;
      expect(fallback.stopPins, hasLength(5));
      expect(fallback.stopPin(0), same(fallback.stopPins[0]));
      expect(fallback.stopPin(1), same(fallback.stopPins[0]));
      expect(fallback.stopPin(3), same(fallback.stopPins[2]));
      expect(fallback.stopPin(99), same(fallback.stopPins[4]));
    });

    test('load returns a valid bundle and caches by rounded DPR and theme',
        () async {
      final lightBundle = await HeritageMapMarkers.load(2.0, isDark: false);
      final lightCached = await HeritageMapMarkers.load(2.1, isDark: false);
      final darkBundle = await HeritageMapMarkers.load(2.0, isDark: true);

      expect(lightBundle.stopPins, hasLength(5));
      expect(darkBundle.stopPins, hasLength(5));
      expect(lightBundle.pickupPin, isA<BitmapDescriptor>());
      expect(lightBundle.destinationPin, isA<BitmapDescriptor>());
      expect(lightBundle.driverCar, isA<BitmapDescriptor>());
      expect(lightBundle.driverIdleCar, isA<BitmapDescriptor>());
      expect(lightCached.stopPins, hasLength(5));
    });

    test('buildHeritageRoutePolylines creates halo and iris lines', () {
      expect(
        buildHeritageRoutePolylines(
          geometry: const [],
          routeColor: HeritageHomePalette.light.iris,
        ),
        isEmpty,
      );

      final polylines = buildHeritageRoutePolylines(
        geometry: [
          LocationPoint(latitude: 31.95, longitude: 35.91),
          LocationPoint(latitude: 31.96, longitude: 35.92),
        ],
        routeColor: HeritageHomePalette.light.iris,
        polylineIdPrefix: 'test-route',
      );
      expect(polylines, hasLength(2));
      expect(
        polylines.map((p) => p.polylineId.value),
        containsAll(['test-route-halo', 'test-route']),
      );
    });

    test('GoogleDriverTripJourneyMap accepts optional pickup and destination',
        () {
      final map = GoogleDriverTripJourneyMap(
        tripId: 'trip-1',
        active: true,
        driverPoint: LocationPoint(latitude: 31.95, longitude: 35.91),
        headingDegrees: 90,
        targetPoint: LocationPoint(latitude: 31.97, longitude: 35.93),
        targetLabel: 'Abdali Mall',
        pickupPoint: LocationPoint(latitude: 31.955, longitude: 35.915),
        destinationPoint: LocationPoint(latitude: 31.97, longitude: 35.93),
        stops: const [],
        routeGeometry: const [],
        routeColor: HeritageHomePalette.light.iris,
        myLocationEnabled: false,
        recenterTrigger: 0,
      );
      expect(map.pickupPoint, isNotNull);
      expect(map.destinationPoint, isNotNull);
    });
  });

  group('HeritageRoutePointDot', () {
    testWidgets(
        'uses coral circle for pickup and teal rounded square for destination',
        (tester) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        final palette = mode == ThemeMode.dark
            ? HeritageHomePalette.dark
            : HeritageHomePalette.light;
        await tester.pumpWidget(
          _wrap(
            themeMode: mode,
            child: Row(
              key: ValueKey('dot-row-${mode.name}'),
              children: const [
                HeritageRoutePointDot(
                  key: ValueKey('pickup-dot'),
                  isDestination: false,
                  size: 12,
                ),
                HeritageRoutePointDot(
                  key: ValueKey('dest-dot'),
                  isDestination: true,
                  size: 12,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final pickupContainers = tester
            .widgetList<Container>(find.descendant(
              of: find.byKey(const ValueKey('pickup-dot')),
              matching: find.byType(Container),
            ))
            .toList();
        final destContainers = tester
            .widgetList<Container>(find.descendant(
              of: find.byKey(const ValueKey('dest-dot')),
              matching: find.byType(Container),
            ))
            .toList();

        final pickupInner = pickupContainers.last.decoration! as BoxDecoration;
        final destInner = destContainers.last.decoration! as BoxDecoration;
        expect(pickupInner.shape, BoxShape.circle);
        expect(pickupInner.color, palette.coral);
        expect(destInner.shape, BoxShape.rectangle);
        expect(destInner.borderRadius, isNotNull);
        expect(destInner.color, palette.aqua);
      }
    });
  });

  group('HeritageRouteSummaryCard', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final locale in [const Locale('en'), const Locale('ar')]) {
        testWidgets(
            'renders pickup, numbered stops, destination and badge (${mode.name}, ${locale.languageCode})',
            (tester) async {
          final isAr = locale.languageCode == 'ar';
          await tester.pumpWidget(
            _wrap(
              themeMode: mode,
              locale: locale,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: HeritageRouteSummaryCard(
                  pickupLabel:
                      isAr ? 'الجامعة الهاشمية' : 'Hashemite University',
                  stopLabels: [
                    isAr ? 'الدوار السابع' : '7th Circle',
                    isAr ? 'الشميساني' : 'Shmeisani',
                  ],
                  destinationLabel: isAr ? 'العبدلي مول' : 'Abdali Mall',
                  trailingBadge: isAr ? '٣.٥ د.أ' : '3.50 JOD',
                  highlightDestination: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text(isAr ? 'الجامعة الهاشمية' : 'Hashemite University'),
              findsOneWidget);
          expect(
              find.text(isAr ? 'العبدلي مول' : 'Abdali Mall'), findsOneWidget);
          expect(find.text('1'), findsOneWidget);
          expect(find.text('2'), findsOneWidget);
          expect(find.text(isAr ? '٣.٥ د.أ' : '3.50 JOD'), findsOneWidget);
        });
      }
    }
  });

  group('showHeritageCancellationSheet', () {
    testWidgets('selects localized reason, preserves keys, and returns choice',
        (tester) async {
      String? result;
      var openedCount = 0;
      var closingCount = 0;
      const reasons = ['changed_mind', 'driver_too_far'];

      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.dark,
          locale: const Locale('ar'),
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showHeritageCancellationSheet(
                  context: context,
                  title: 'إلغاء الرحلة؟',
                  message: 'اختر سبب الإلغاء للمتابعة.',
                  confirmLabel: 'تأكيد الإلغاء',
                  keepLabel: 'الإبقاء',
                  reasons: reasons,
                  localizedReasonLabels: const {
                    'changed_mind': 'تغيرت خططي',
                    'driver_too_far': 'السائق بعيد جداً',
                  },
                  onOpened: (_) => openedCount++,
                  onClosing: () => closingCount++,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(openedCount, 1);
      expect(
        find.byKey(const ValueKey('cancellation-reason-changed_mind')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('cancellation-reason-driver_too_far')),
        findsOneWidget,
      );
      expect(find.text('تغيرت خططي'), findsOneWidget);
      expect(find.text('السائق بعيد جداً'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('cancellation-reason-driver_too_far')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('تأكيد الإلغاء'));
      await tester.pumpAndSettle();

      expect(result, 'driver_too_far');
      expect(closingCount, 1);
    });

    testWidgets('keep button dismisses sheet and returns null', (tester) async {
      String? result = 'unset';
      await tester.pumpWidget(
        _wrap(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showHeritageCancellationSheet(
                  context: context,
                  title: 'Cancel ride?',
                  message: 'Are you sure you want to cancel?',
                  confirmLabel: 'Cancel ride',
                  keepLabel: 'Keep ride',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep ride'));
      await tester.pumpAndSettle();

      expect(result, isNull);
    });

    testWidgets('confirm without reasons returns confirmed sentinel',
        (tester) async {
      String? result;
      await tester.pumpWidget(
        _wrap(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showHeritageCancellationSheet(
                  context: context,
                  title: 'Cancel trip?',
                  message: 'This trip will end immediately.',
                  confirmLabel: 'Cancel trip',
                  keepLabel: 'Keep trip',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel trip'));
      await tester.pumpAndSettle();

      expect(result, 'confirmed');
    });
  });

  group('HeritageTripEndedView', () {
    testWidgets(
        'renders cancelled state with wordmark, route card, and actions',
        (tester) async {
      var primaryCalls = 0;
      var secondaryCalls = 0;
      var linkCalls = 0;

      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.light,
          child: HeritageTripEndedView(
            title: 'Trip cancelled',
            message: 'No cancellation fee was charged.',
            primaryLabel: 'Book another ride',
            onPrimary: () => primaryCalls++,
            secondaryLabel: 'View trips',
            onSecondary: () => secondaryCalls++,
            linkLabel: 'Need help?',
            onLink: () => linkCalls++,
            pickupLabel: '7th Circle',
            destinationLabel: 'Abdali Mall',
            verifiedKey: const ValueKey('cancelled-verified-card'),
            isCancelled: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(RideXHeritageWordmark), findsOneWidget);
      expect(find.byKey(const ValueKey('cancelled-verified-card')),
          findsOneWidget);
      expect(find.byType(HeritageRouteSummaryCard), findsOneWidget);
      expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);

      await tester.tap(find.text('Book another ride'));
      await tester.tap(find.text('View trips'));
      await tester.tap(find.text('Need help?'));
      expect(primaryCalls, 1);
      expect(secondaryCalls, 1);
      expect(linkCalls, 1);
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final locale in [const Locale('en'), const Locale('ar')]) {
        testWidgets(
            'renders completed state cleanly (${mode.name}, ${locale.languageCode})',
            (tester) async {
          final isAr = locale.languageCode == 'ar';
          await tester.pumpWidget(
            _wrap(
              themeMode: mode,
              locale: locale,
              child: HeritageTripEndedView(
                title: isAr ? 'اكتملت الرحلة' : 'Trip completed',
                message: isAr
                    ? 'شكراً لاختيارك رايد إكس.'
                    : 'Thanks for riding with RideX.',
                primaryLabel: isAr ? 'العودة للرئيسية' : 'Back to home',
                onPrimary: () {},
                pickupLabel: isAr ? 'الجامعة' : 'University',
                destinationLabel: isAr ? 'المطار' : 'Airport',
                routeBadge: isAr ? '٢١ د.أ' : '21.00 JOD',
                isCancelled: false,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(
              find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
          expect(find.byType(HeritageRouteSummaryCard), findsOneWidget);
        });
      }
    }
  });
}
