import 'package:ridex/core/providers/rider_notification_preferences.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/services/supabase/rider_completed_ride_count.dart';
import 'package:ridex/features/history/data/rider_history_summary_repository.dart';
import 'package:ridex/features/history/presentation/providers/rider_history_summary_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/core/repositories/profile_repository.dart';
import 'package:ridex/core/repositories/trips_repository.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_rider/fake_rider_profile_help_repository.dart';
import 'package:ridex/features/p9_rider/heritage_help_support_screen.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_contract.dart';
import 'package:ridex/features/p9_rider/rider_workspace_controller.dart';
import 'package:ridex/features/profile/presentation/screens/rider_profile_screen.dart';
import 'package:ridex/features/settings/presentation/screens/settings_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

final _captureUser = AppUser(
  id: 'capture-rider-b7',
  name: 'Omar Ahmad',
  email: 'omar.ahmad@ridex.jo',
  role: RideRole.rider,
  createdAt: DateTime(2026, 12),
);

class _CapAuthRepo implements AuthRepository {
  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();
  @override
  Future<AppUser> continueAsDemo() async => _captureUser;
  @override
  Future<AppUser?> restoreSession() async => _captureUser;
  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async =>
      _captureUser;
  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async =>
      _captureUser;
  @override
  Future<void> signOut() async {}
}

class _CapProfileRepo implements ProfileRepository {
  @override
  Future<AppUser> getCurrentProfile() async => _captureUser;
  @override
  Future<AppUser> getProfile(String userId) async => _captureUser;
}

class _CapTripsRepo implements TripsRepository {
  _CapTripsRepo({required this.isArabic});
  final bool isArabic;

  List<MockTrip> _trips() {
    final dest = RideLocation(
      point: LocationPoint(latitude: 31.9638, longitude: 35.9096),
      label: isArabic ? 'العبدلي مول' : 'Abdali Mall',
      address:
          isArabic ? 'شارع الملك حسين، العبدلي' : 'King Hussein St, Al Abdali',
      source: LocationSelectionSource.search,
    );
    final pickup = RideLocation(
      point: LocationPoint(latitude: 31.9462, longitude: 35.8871),
      label: isArabic ? 'عبدون' : 'Abdoun',
      address: isArabic ? 'عبدون، عمان' : 'Abdoun, Amman',
      source: LocationSelectionSource.gps,
    );
    return List.generate(
      7,
      (i) => MockTrip(
        id: 'trip-b7-$i',
        booking: BookingDraft(
          pickup: pickup,
          destination: dest,
          vehicleType: MockData.vehicleTypes.first,
          distanceKm: 4.8,
          etaMinutes: 12,
          estimatedFare: 3.65,
        ),
        status: TripStatus.completed,
        driver: const DriverSummary(
          name: 'Tariq',
          rating: 4.9,
          vehicleName: 'Toyota Camry',
          plate: '652-UKW',
          etaMinutes: 4,
        ),
        finalFare: 3.65,
        occurredAt: DateTime(2026, 12, 18 - i),
      ),
    );
  }

  @override
  Future<MockTrip> createTrip(BookingDraft draft) =>
      Future.value(_trips().first);
  @override
  Future<List<MockTrip>> getTripHistory() async => _trips();
  @override
  Future<MockTrip?> getTripById(String id) async => _trips().first;
  @override
  Future<MockTrip> completeTrip(MockTrip trip) async => trip;
}

class _FixedThemeModeNotifier extends AppearanceThemeModeController {
  _FixedThemeModeNotifier(this._initial);
  final ThemeMode _initial;

  @override
  ThemeMode build() => _initial;
}

class _FixedLocaleNotifier extends AppLocaleController {
  _FixedLocaleNotifier(this._initial);
  final Locale _initial;

  @override
  Locale build() => _initial;
}

Widget _shell({
  required Widget child,
  required Locale locale,
  required ThemeMode themeMode,
  List<Override> overrides = const [],
}) {
  final isAr = locale.languageCode == 'ar';
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      authRepositoryProvider.overrideWithValue(_CapAuthRepo()),
      profileRepositoryProvider.overrideWithValue(_CapProfileRepo()),
      tripsRepositoryProvider.overrideWithValue(_CapTripsRepo(isArabic: isAr)),
      appearanceThemeModeProvider
          .overrideWith(() => _FixedThemeModeNotifier(themeMode)),
      appLocaleProvider.overrideWith(() => _FixedLocaleNotifier(locale)),
      riderCompletedRideCountProvider.overrideWith((ref) => 7),
      riderNotificationBadgeProvider.overrideWith((ref) => true),
      latestRiderHistorySummaryProvider
          .overrideWith((ref) => RiderHistorySummary(
                tripId: '11111111-1111-4111-8111-111111111111',
                version: 1,
                status: DriverTripLifecycleStatus.completed,
                createdAt: DateTime(2026, 12, 18),
                paymentId: null,
                paymentVersion: null,
                paymentMethod: null,
                destinationLabel: isAr ? 'العبدلي مول' : 'Abdali Mall',
                fareFils: 3650,
                currency: 'JOD',
                vehicleTypeCode: 'comfort',
              )),
      ...overrides,
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      themeMode: themeMode,
      theme: AppTheme.light(locale: locale),
      darkTheme: AppTheme.dark(locale: locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    ),
  );
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> snap(WidgetTester tester, String name) async {
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await binding.takeScreenshot(name);
  }

  testWidgets('Batch 7 native screenshots', (tester) async {
    await binding.convertFlutterSurfaceToImage();

    // 1. Account (Option B) — 4 modes
    for (final entry in <(String, Locale, ThemeMode)>[
      ('account_light_en', const Locale('en'), ThemeMode.light),
      ('account_dark_en', const Locale('en'), ThemeMode.dark),
      ('account_light_ar', const Locale('ar'), ThemeMode.light),
      ('account_dark_ar', const Locale('ar'), ThemeMode.dark),
    ]) {
      final p9Fake = FakeRiderProfileHelpRepository(riders: [_captureUser]);
      await tester.pumpWidget(
        _shell(
          locale: entry.$2,
          themeMode: entry.$3,
          overrides: [
            p9RiderProfileRepositoryProvider.overrideWithValue(p9Fake)
          ],
          child: const RiderProfileScreen(),
        ),
      );
      await snap(tester, entry.$1);
    }

    // 1b. Account — Edit Profile sheet
    final p9FakeEdit = FakeRiderProfileHelpRepository(riders: [_captureUser]);
    await tester.pumpWidget(
      _shell(
        locale: const Locale('en'),
        themeMode: ThemeMode.light,
        overrides: [
          p9RiderProfileRepositoryProvider.overrideWithValue(p9FakeEdit)
        ],
        child: const RiderProfileScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-edit')));
    await snap(tester, 'account_edit_en');
    Navigator.of(tester
            .element(find.byKey(const ValueKey('account-edit-name-field'))))
        .pop();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.byKey(const Key('profile-sign-out')), 160);
    await tester.tap(find.byKey(const Key('profile-sign-out')));
    await snap(tester, 'account_sign_out_en');

    // 2. Settings (Option A) — 4 modes
    for (final entry in <(String, Locale, ThemeMode)>[
      ('settings_light_en', const Locale('en'), ThemeMode.light),
      ('settings_dark_en', const Locale('en'), ThemeMode.dark),
      ('settings_light_ar', const Locale('ar'), ThemeMode.light),
      ('settings_dark_ar', const Locale('ar'), ThemeMode.dark),
    ]) {
      await tester.pumpWidget(
        _shell(
          locale: entry.$2,
          themeMode: entry.$3,
          child: const SettingsScreen(),
        ),
      );
      await snap(tester, entry.$1);
    }

    await tester.tap(find.byKey(const Key('settings-notifications-row')));
    await snap(tester, 'settings_badge_dark_ar');
    Navigator.of(tester
            .element(find.byKey(const Key('settings-notification-badge'))))
        .pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-language-toggle')));
    await snap(tester, 'settings_language_dark_ar');
    Navigator.of(tester.element(find.byKey(const ValueKey('settings-lang-ar'))))
        .pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-location-permissions')));
    await snap(tester, 'settings_permission_dark_ar');

    // 3. Help & Support (Option A) — 4 modes
    for (final entry in <(String, Locale, ThemeMode)>[
      ('help_light_en', const Locale('en'), ThemeMode.light),
      ('help_dark_en', const Locale('en'), ThemeMode.dark),
      ('help_light_ar', const Locale('ar'), ThemeMode.light),
      ('help_dark_ar', const Locale('ar'), ThemeMode.dark),
    ]) {
      final p9Fake = FakeRiderProfileHelpRepository(riders: [_captureUser]);
      await tester.pumpWidget(
        _shell(
          locale: entry.$2,
          themeMode: entry.$3,
          overrides: [
            riderWorkspaceSessionProvider
                .overrideWith((ref) => _captureUser.id),
            riderProfileHelpRepositoryProvider.overrideWith((ref) => p9Fake),
          ],
          child: const HeritageHelpSupportScreen(),
        ),
      );
      await snap(tester, entry.$1);
    }

    // 3b. Help — FAQ Expanded
    final p9FakeFaq = FakeRiderProfileHelpRepository(riders: [_captureUser]);
    await tester.pumpWidget(
      _shell(
        locale: const Locale('en'),
        themeMode: ThemeMode.light,
        overrides: [
          riderWorkspaceSessionProvider.overrideWith((ref) => _captureUser.id),
          riderProfileHelpRepositoryProvider.overrideWith((ref) => p9FakeFaq),
        ],
        child: const HeritageHelpSupportScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('help-topic-trip')));
    await snap(tester, 'help_faq_expanded_en');

    // 3c. Help — Contact Support Sheet
    await tester.tap(find.byKey(const Key('help-contact-support-button')));
    await snap(tester, 'help_contact_sheet_en');
    await tester.tap(find.byKey(const Key('help-submit-button')));
    await snap(tester, 'help_validation_en');
    Navigator.of(tester.element(find.byKey(const Key('help-submit-button'))))
        .pop();
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('help-latest-ride-action')));
    await tester.tap(find.byKey(const ValueKey('help-latest-ride-action')));
    await snap(tester, 'help_trip_support_en');

    // 3d. Help — Error / Retry state
    final p9FakeErr = FakeRiderProfileHelpRepository(riders: [_captureUser])
      ..failures[_captureUser.id] = RiderFeatureFailure.unavailable;
    await tester.pumpWidget(
      _shell(
        locale: const Locale('en'),
        themeMode: ThemeMode.light,
        overrides: [
          riderWorkspaceSessionProvider.overrideWith((ref) => _captureUser.id),
          riderProfileHelpRepositoryProvider.overrideWith((ref) => p9FakeErr),
        ],
        child: const HeritageHelpSupportScreen(),
      ),
    );
    await snap(tester, 'help_error_en');
  });
}
