import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';

import 'helpers/empty_canonical_rider_home.dart';
import 'helpers/test_app.dart';

void main() {
  testWidgets('system Back from destination selection returns to Rider Home',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      buildTestApp(overrides: emptyCanonicalRiderHomeOverrides()),
    );
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pumpAndSettle();
    await _continueAsDemo(tester);

    await tester.ensureVisible(find.text('Where to?'));
    await tester.tap(find.text('Where to?'));
    await tester.pumpAndSettle();
    expect(find.text('Choose destination'), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(RiderHomeScreen), findsOneWidget);
    expect(find.text('Where to?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo session cannot fabricate a Rider booking or Trip',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pumpAndSettle();
    await _continueAsDemo(tester);

    expect(find.text('Restoring your ride'), findsOneWidget);
    expect(find.text('Where to?'), findsNothing);
    expect(find.text('Demo: Driver found'), findsNothing);
    expect(find.text('Driver found'), findsNothing);
    expect(
        find.textContaining('Matching you with a nearby driver'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _continueAsDemo(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Skip'));
  await tester.tap(find.text('Skip'));
  await tester.pumpAndSettle();
  final demo = find.text('Continue as Demo Rider');
  await tester.ensureVisible(demo);
  await tester.tap(demo);
  await tester.pumpAndSettle();
}
