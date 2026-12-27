import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/router/app_router.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/booking/application/rider_booking_integration_gate.dart';
import 'package:ridex/features/booking/presentation/screens/destination_selection_screen.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/presentation/screens/rider_home_screen.dart';
import 'package:ridex/features/trips/presentation/screens/canonical_rider_trip_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/helpers/fake_rider_trip_tracking_repository.dart';

class _CaptureSession extends SessionController {
  @override
  SessionState build() => SessionState.fromUser(const AppUser(
        id: riderIdFixture,
        name: 'Rider',
        email: 'rider@example.invalid',
        role: RideRole.rider,
      ));
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Phase A production-router captures with offline fixtures',
      (tester) async {
    expect(EnvConfig.hasBackendConfig, isTrue);
    expect(riderCashMatchingIntegrationEnabled, isTrue);
    SharedPreferences.setMockInitialValues({});
    await binding.convertFlutterSurfaceToImage();

    for (final (suffix, dark, locale) in [
      ('light_en', false, const Locale('en')),
      ('dark_en', true, const Locale('en')),
      ('light_ar', false, const Locale('ar')),
      ('dark_ar', true, const Locale('ar')),
    ]) {
      final repository = FakeRiderTripTrackingRepository(
        trip: riderAssignedTripFixture(
          status: DriverTripLifecycleStatus.completed,
        ),
      );
      final container = ProviderContainer(overrides: [
        supabaseClientProvider.overrideWithValue(null),
        sessionControllerProvider.overrideWith(_CaptureSession.new),
        savedPlacesStorageProvider
            .overrideWithValue(MemorySavedPlacesStorage()),
        riderTripTrackingRepositoryProvider.overrideWithValue(repository),
      ]);
      final router = container.read(appRouterProvider);
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });

      await tester.pumpWidget(UncontrolledProviderScope(
        key: ValueKey(suffix),
        container: container,
        child: MaterialApp.router(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: dark
              ? AppTheme.dark(locale: locale)
              : AppTheme.light(locale: locale),
          routerConfig: router,
          debugShowCheckedModeBanner: false,
        ),
      ));

      for (final (name, path, screen) in [
        ('home', '/rider/home', RiderHomeScreen),
        ('destination', '/rider/destination', DestinationSelectionScreen),
        (
          'completed',
          '/rider/canonical-trip?trip=$riderTripIdFixture&booking=$riderBookingIdFixture',
          CanonicalRiderTripScreen
        ),
      ]) {
        router.go(path);
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(screen), findsOneWidget);
        if (name == 'completed') {
          expect(find.byKey(const ValueKey('canonical-trip-rate')),
              findsOneWidget);
        }
        await binding.takeScreenshot('${name}_$suffix');
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
