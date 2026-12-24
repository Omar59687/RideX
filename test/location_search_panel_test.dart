import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/place_prediction.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/features/booking/presentation/widgets/location_search_panel.dart';

void main() {
  testWidgets('new results scroll above the visible keyboard area',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetViewInsets();
    });
    final state = ValueNotifier(const PlaceSelectionState());
    final controller = TextEditingController();
    addTearDown(state.dispose);
    addTearDown(controller.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          const SizedBox(height: 560),
          ValueListenableBuilder<PlaceSelectionState>(
            valueListenable: state,
            builder: (context, value, _) => LocationSearchPanel(
              endpoint: LocationEndpoint.destination,
              state: value,
              controller: controller,
              onChanged: (_) {},
              onSubmitted: () {},
              onPredictionSelected: (_) {},
              onRetry: () {},
              onRetryAddress: () {},
            ),
          ),
        ]),
      ),
    ));

    state.value = const PlaceSelectionState(
      query: 'Amman',
      status: PlaceSearchStatus.results,
      predictions: [
        PlacePrediction(
          placeId: 'place-1',
          primaryText: 'Amman Citadel',
          secondaryText: 'Amman',
        ),
      ],
    );
    await tester.pumpAndSettle();

    final resultRect = tester.getRect(find.byKey(
      const ValueKey('destination-prediction-0'),
    ));
    expect(resultRect.top, greaterThanOrEqualTo(0));
    expect(resultRect.bottom, lessThanOrEqualTo(500));
    final semantics = tester.getSemantics(find.byKey(
      const ValueKey('destination-prediction-0'),
    ));
    final semanticsData = semantics.getSemanticsData();
    expect(semanticsData.flagsCollection.isButton, isTrue);
    expect(semanticsData.hasAction(SemanticsAction.tap), isTrue);
    expect(semanticsData.label, contains('Amman Citadel'));
  });
}
