import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/driver_application/presentation/screens/driver_application_submit_screen.dart';

void main() {
  testWidgets('submission requires vehicle, license and both private files',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [supabaseClientProvider.overrideWithValue(null)],
      child: const MaterialApp(home: DriverApplicationSubmitScreen()),
    ));
    expect(find.text('Apply to drive'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Upload Driver license'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Upload Driver license'), findsOneWidget);
    expect(find.text('Upload vehicle registration'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Submit application'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Submit application'));
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsWidgets);
  });
}
