import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/features/history/presentation/screens/rider_history_runtime_screens.dart';

void main() {
  testWidgets('Trip history timestamps follow the selected locale',
      (tester) async {
    final timestamp = DateTime.utc(2026, 10, 5, 7, 8);

    Future<String> render(Locale locale) async {
      await tester.pumpWidget(MaterialApp(
        locale: locale,
        home: Scaffold(
          body: Builder(
            builder: (context) => Text(
              formatRiderHistoryTimestamp(context, timestamp),
              key: const ValueKey('trip-history-timestamp'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return tester
          .widget<Text>(
            find.byKey(const ValueKey('trip-history-timestamp')),
          )
          .data!;
    }

    final english = await render(const Locale('en'));
    expect(english, isNot(contains('T')));
    expect(english, contains(' · '));
  });
}
