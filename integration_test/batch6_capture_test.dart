import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ridex/app/theme/app_theme.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/place_prediction.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/core/repositories/place_repository.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/presentation/screens/saved_places_screen.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';

const _captureRider = AppUser(
  id: 'capture-rider',
  name: 'Omar Al-Khaled',
  email: 'omar@ridex.jo',
  role: RideRole.rider,
);

class _CaptureAuthRepo implements AuthRepository {
  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();

  @override
  Future<AppUser> continueAsDemo() async => _captureRider;

  @override
  Future<AppUser?> restoreSession() async => _captureRider;

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async =>
      _captureRider;

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async =>
      _captureRider;

  @override
  Future<void> signOut() async {}
}

class _CapturePlaceRepo implements PlaceRepository {
  @override
  Future<List<PlacePrediction>> autocomplete({
    required String query,
    required String sessionToken,
    LocationPoint? bias,
  }) async =>
      const [
        PlacePrediction(
          placeId: 'p1',
          primaryText: 'Abdoun Circle',
          secondaryText: 'Cairo St, Abdoun, Amman',
        ),
      ];

  @override
  Future<RideLocation> resolvePrediction({
    required PlacePrediction prediction,
    required String sessionToken,
  }) async =>
      RideLocation(
        point: LocationPoint(latitude: 31.9462, longitude: 35.8871),
        label: prediction.primaryText,
        address: prediction.secondaryText,
        source: LocationSelectionSource.search,
      );

  @override
  Future<List<RideLocation>> forwardGeocode({
    required String address,
    LocationPoint? bias,
  }) async =>
      const [];

  @override
  Future<RideLocation?> reverseGeocode({
    required LocationPoint point,
    required LocationSelectionSource source,
  }) async =>
      RideLocation(
        point: point,
        label: 'Abdoun',
        address: 'Cairo St, Abdoun, Amman',
        source: source,
      );
}

class _CaptureNotifRepo implements EngagementNotificationRepository {
  _CaptureNotifRepo(this._items, {this.failure});

  final List<EngagementNotification> _items;
  final EngagementFailure? failure;

  @override
  Future<List<EngagementNotification>> listNotifications(
      EngagementRole role) async {
    if (failure != null) throw EngagementException(failure!);
    return _items;
  }

  @override
  Future<EngagementNotification> getNotification(
      EngagementRole role, String id) async {
    if (failure != null) throw EngagementException(failure!);
    return _items.firstWhere((e) => e.id == id);
  }

  @override
  Future<void> markRead(EngagementRole role, String id) async {}

  @override
  Future<void> markAllRead(EngagementRole role) async {}
}

List<SavedPlace> _samplePlaces(bool isArabic) {
  final base = DateTime.utc(2026, 12, 19);
  return [
    SavedPlace(
      id: 'home',
      label: isArabic ? 'المنزل' : 'Home',
      kind: SavedPlaceKind.home,
      location: RideLocation(
        point: LocationPoint(latitude: 31.9462, longitude: 35.8871),
        label: isArabic ? 'المنزل' : 'Home',
        address: isArabic
            ? 'عبدون، شارع القاهرة، بناية 14'
            : 'Abdoun, Cairo St, Bldg 14',
        source: LocationSelectionSource.search,
      ),
      updatedAt: base,
    ),
    SavedPlace(
      id: 'work',
      label: isArabic ? 'العمل' : 'Work',
      kind: SavedPlaceKind.work,
      location: RideLocation(
        point: LocationPoint(latitude: 31.9631, longitude: 35.9073),
        label: isArabic ? 'العمل' : 'Work',
        address: isArabic
            ? 'البوليفارد العبدلي، برج 3'
            : 'Abdali Boulevard, Tower 3',
        source: LocationSelectionSource.search,
      ),
      updatedAt: base.subtract(const Duration(minutes: 1)),
    ),
    SavedPlace(
      id: 'mall',
      label: isArabic ? 'العبدلي مول' : 'Abdali Mall',
      kind: SavedPlaceKind.shoppingBag,
      location: RideLocation(
        point: LocationPoint(latitude: 31.9638, longitude: 35.9096),
        label: isArabic ? 'العبدلي مول' : 'Abdali Mall',
        address: isArabic
            ? 'شارع الملك حسين، العبدلي'
            : 'King Hussein St, Al Abdali',
        source: LocationSelectionSource.search,
      ),
      updatedAt: base.subtract(const Duration(minutes: 2)),
    ),
    SavedPlace(
      id: 'ju',
      label: isArabic ? 'الجامعة الأردنية' : 'University of Jordan',
      kind: SavedPlaceKind.gradCap,
      location: RideLocation(
        point: LocationPoint(latitude: 32.0156, longitude: 35.8694),
        label: isArabic ? 'الجامعة الأردنية' : 'University of Jordan',
        address: isArabic
            ? 'شارع الملكة رانيا، البوابة الرئيسية'
            : 'Queen Rania St, Main Gate',
        source: LocationSelectionSource.search,
      ),
      updatedAt: base.subtract(const Duration(minutes: 3)),
    ),
  ];
}

List<EngagementNotification> _sampleNotifs(bool isArabic) {
  final now = DateTime.now();
  return [
    EngagementNotification(
      id: 'n1',
      role: EngagementRole.rider,
      title: isArabic ? 'طارق في طريقه إليك' : 'Tariq is on the way',
      body: isArabic
          ? 'سيصل خلال 4 دقائق إلى نقطة الانطلاق في شارع مكة.'
          : 'Arriving in 4 minutes at your Mecca Street pickup.',
      createdAt: now.subtract(const Duration(minutes: 2)),
      isRead: false,
    ),
    EngagementNotification(
      id: 'n2',
      role: EngagementRole.rider,
      title: isArabic ? 'ميزة جديدة: الدفع المرن' : 'Flexible cashless ready',
      body: isArabic
          ? 'يمكنك الآن حفظ بطاقتك المفضلة للدفع التلقائي بعد كل رحلة.'
          : 'Save your preferred card for automatic checkout after every ride.',
      createdAt: now.subtract(const Duration(hours: 2)),
      isRead: false,
    ),
    EngagementNotification(
      id: 'n3',
      role: EngagementRole.rider,
      title: isArabic ? 'اكتملت رحلتك إلى عبدون' : 'Trip to Abdoun completed',
      body: isArabic
          ? 'الإجمالي 4.20 د.أ — يمكنك تحميل الإيصال من سجل الرحلات.'
          : 'Total JOD 4.20 — download your verified receipt from Activity.',
      createdAt: now.subtract(const Duration(days: 1, hours: 3)),
      isRead: true,
    ),
    EngagementNotification(
      id: 'n4',
      role: EngagementRole.rider,
      title: isArabic ? 'تأكيد فحص السلامة' : 'Safety check verified',
      body: isArabic
          ? 'مشاركة الرحلة المباشرة مفعّلة لجهات الاتصال الموثوقة.'
          : 'Live trip sharing is active for your trusted contacts.',
      createdAt: now.subtract(const Duration(days: 3)),
      isRead: true,
    ),
  ];
}

Widget _shell({
  required Widget child,
  required Locale locale,
  required ThemeMode themeMode,
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      authRepositoryProvider.overrideWithValue(_CaptureAuthRepo()),
      placeRepositoryProvider.overrideWithValue(_CapturePlaceRepo()),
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

  testWidgets('Batch 6 native screenshots', (tester) async {
    await binding.convertFlutterSurfaceToImage();

    // 1. Saved Places — 4 modes
    for (final entry in <(String, Locale, ThemeMode)>[
      ('saved_light_en', const Locale('en'), ThemeMode.light),
      ('saved_dark_en', const Locale('en'), ThemeMode.dark),
      ('saved_light_ar', const Locale('ar'), ThemeMode.light),
      ('saved_dark_ar', const Locale('ar'), ThemeMode.dark),
    ]) {
      final isAr = entry.$2.languageCode == 'ar';
      final storage = MemorySavedPlacesStorage({
        _captureRider.id: _samplePlaces(isAr),
      });
      await tester.pumpWidget(
        _shell(
          locale: entry.$2,
          themeMode: entry.$3,
          overrides: [savedPlacesStorageProvider.overrideWithValue(storage)],
          child: const SavedPlacesScreen(),
        ),
      );
      await snap(tester, entry.$1);
    }

    // 2. Saved Places — Empty state
    await tester.pumpWidget(
      _shell(
        locale: const Locale('en'),
        themeMode: ThemeMode.light,
        overrides: [
          savedPlacesStorageProvider
              .overrideWithValue(MemorySavedPlacesStorage()),
        ],
        child: const SavedPlacesScreen(),
      ),
    );
    await snap(tester, 'saved_empty_en');

    // 3. Saved Places — Add/Edit Place modal sheet
    await tester.tap(find.byKey(const ValueKey('saved-places-add-button')));
    await snap(tester, 'saved_editor_en');

    // 3b. Saved Places — Interactive Map Picker
    await tester.tap(find.text('Choose on map'));
    await snap(tester, 'saved_map_picker_en');

    // 4. Notifications — 4 modes
    for (final entry in <(String, Locale, ThemeMode)>[
      ('notif_light_en', const Locale('en'), ThemeMode.light),
      ('notif_dark_en', const Locale('en'), ThemeMode.dark),
      ('notif_light_ar', const Locale('ar'), ThemeMode.light),
      ('notif_dark_ar', const Locale('ar'), ThemeMode.dark),
    ]) {
      final isAr = entry.$2.languageCode == 'ar';
      final items = _sampleNotifs(isAr);
      final controller = EngagementNotificationController(
        repository: _CaptureNotifRepo(items),
        role: EngagementRole.rider,
        totalUnreadCountLoader: (_) async =>
            items.where((e) => !e.isRead).length,
      );
      await controller.load();
      await tester.pumpWidget(
        _shell(
          locale: entry.$2,
          themeMode: entry.$3,
          child: EngagementNotificationsScreen(controller: controller),
        ),
      );
      await snap(tester, entry.$1);
      controller.dispose();
    }

    // 5. Notifications — Empty state
    final emptyCtrl = EngagementNotificationController(
      repository: _CaptureNotifRepo(const []),
      role: EngagementRole.rider,
    );
    await emptyCtrl.load();
    await tester.pumpWidget(
      _shell(
        locale: const Locale('en'),
        themeMode: ThemeMode.light,
        child: EngagementNotificationsScreen(controller: emptyCtrl),
      ),
    );
    await snap(tester, 'notif_empty_en');
    emptyCtrl.dispose();

    // 6. Notifications — Error/retry state
    final errCtrl = EngagementNotificationController(
      repository: _CaptureNotifRepo(
        const [],
        failure: EngagementFailure.unavailable,
      ),
      role: EngagementRole.rider,
    );
    await errCtrl.load();
    await tester.pumpWidget(
      _shell(
        locale: const Locale('en'),
        themeMode: ThemeMode.light,
        child: EngagementNotificationsScreen(controller: errCtrl),
      ),
    );
    await snap(tester, 'notif_error_en');
    errCtrl.dispose();
  });
}
