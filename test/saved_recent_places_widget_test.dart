import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/features/rider_home/presentation/widgets/saved_recent_places.dart';

void main() {
  testWidgets('empty saved places offers a working destination action',
      (tester) async {
    var opened = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SavedRecentPlaces(
          locations: const [],
          onPlaceTap: (_) {},
          onViewAll: () => opened = true,
        ),
      ),
    ));

    expect(find.text('No saved places yet'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    await tester.tap(find.text('View all'));
    expect(opened, isTrue);
  });

  testWidgets('saved place card uses actual location labels in RTL',
      (tester) async {
    final location = RideLocation(
      point: LocationPoint(latitude: 31.95, longitude: 35.91),
      label: 'Home',
      address: 'Amman, Jordan',
      source: LocationSelectionSource.saved,
    );
    RideLocation? selected;
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: SavedRecentPlaces(
            locations: [location],
            onPlaceTap: (value) => selected = value,
            onViewAll: () {},
          ),
        ),
      ),
    ));

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Amman, Jordan'), findsOneWidget);
    await tester.tap(find.text('Home'));
    expect(selected, location);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading and retryable error states do not show sample places',
      (tester) async {
    var retries = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SavedRecentPlaces(
          locations: const [],
          isLoading: true,
          hasError: false,
          onPlaceTap: (_) {},
          onViewAll: () {},
          onRetry: () => retries++,
        ),
      ),
    ));
    expect(find.text('Loading saved places...'), findsOneWidget);
    expect(find.text('Home'), findsNothing);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SavedRecentPlaces(
          locations: const [],
          hasError: true,
          onPlaceTap: (_) {},
          onViewAll: () {},
          onRetry: () => retries++,
        ),
      ),
    ));
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
    expect(find.text('Home'), findsNothing);
  });
}
