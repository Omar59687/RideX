import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/driver_application/presentation/screens/driver_application_submit_screen.dart';

void main() {
  testWidgets(
      'compatibility entry point uses the single Heritage application form',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [supabaseClientProvider.overrideWithValue(null)],
      child: const MaterialApp(home: DriverApplicationSubmitScreen()),
    ));
    expect(find.text('STEP 1 OF 3'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('become-driver-national-id')),
      '9981023456',
    );
    await tester.enterText(
      find.byKey(const ValueKey('become-driver-license')),
      'DL-2026-8841',
    );
    await tester.tap(find.byKey(const ValueKey('become-driver-next-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('become-driver-upload-license')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('become-driver-upload-registration')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('become-driver-next-button')));
    await tester.pumpAndSettle();
    expect(find.text('STEP 2 OF 3'), findsOneWidget);
  });
}
