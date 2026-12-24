import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/vehicle_type.dart';
import 'package:ridex/core/models/ride_category_catalog.dart';
import 'package:ridex/core/widgets/vehicle_type_card.dart';

void main() {
  test('production category ids match supported backend category codes', () {
    expect(
      RideCategoryCatalog.supported.map((category) => category.id),
      ['economy', 'comfort', 'xl'],
    );
    expect(
      RideCategoryCatalog.supported.every(
          (category) => category.baseFare == 0 && category.arrivalMinutes == 0),
      isTrue,
    );
  });

  testWidgets('ride category does not present client placeholder ETA or fare',
      (tester) async {
    const category = VehicleType(
      id: 'economy',
      name: 'Economy',
      capacity: 4,
      arrivalMinutes: 3,
      baseFare: 4.20,
      description: 'Everyday rides',
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: const Scaffold(
        body: VehicleTypeCard(vehicle: category, selected: false),
      ),
    ));

    expect(find.text('Economy'), findsOneWidget);
    expect(find.text('4 seats'), findsOneWidget);
    expect(find.text('3 min'), findsNothing);
    expect(find.text('4.20 JOD'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
