// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/theme/app_colors.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/rider_notification_preferences.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/mock_bottom_nav_bar.dart';
import 'package:ridex/core/widgets/settings_row.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_history_icons.dart';
import 'package:ridex/features/profile/presentation/widgets/heritage_account_icons.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_saved_place_icons.dart';

/// Approved RideX Heritage Settings — Option A for Riders, preserving the
/// existing Driver settings view untouched.
///
/// Consumes shared [appearanceThemeModeProvider], [appLocaleProvider],
/// [riderNotificationBadgeProvider], and [currentLocationControllerProvider]
/// without duplicating preference controllers.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  Future<void> _signOut() async {
    try {
      await ref.read(sessionControllerProvider.notifier).signOut();
      if (mounted) context.go('/sign-in');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sign out could not be completed. Try again.'),
        ),
      );
    }
  }

  Future<void> _saveThemeMode(ThemeMode mode) async {
    await ref.read(appearanceThemeModeProvider.notifier).setThemeMode(mode);
  }

  Future<void> _showDriverAppearancePicker() async {
    final selected = await showModalBottomSheet<ThemeMode>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final current = ref.read(appearanceThemeModeProvider);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final mode in ThemeMode.values)
                RadioListTile<ThemeMode>(
                  value: mode,
                  groupValue: current,
                  title: Text(_themeModeLabel(mode, isArabic: false)),
                  onChanged: (value) => Navigator.of(sheetContext).pop(value),
                ),
            ],
          ),
        );
      },
    );
    if (selected != null) {
      await _saveThemeMode(selected);
    }
  }

  Future<void> _showLanguageSheet(Locale currentLocale) async {
    final palette = HeritageHomePalette.of(context);
    final isArabic = currentLocale.languageCode == 'ar';

    final picked = await showModalBottomSheet<Locale>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.line,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isArabic ? 'اختر اللغة' : 'Choose language',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 12),
              _LanguageOptionTile(
                key: const ValueKey('settings-lang-en'),
                title: 'English',
                subtitle: 'English (LTR)',
                selected: currentLocale.languageCode == 'en',
                palette: palette,
                onTap: () => Navigator.of(sheetContext).pop(const Locale('en')),
              ),
              const SizedBox(height: 8),
              _LanguageOptionTile(
                key: const ValueKey('settings-lang-ar'),
                title: 'العربية',
                subtitle: 'Arabic (RTL)',
                selected: currentLocale.languageCode == 'ar',
                palette: palette,
                onTap: () => Navigator.of(sheetContext).pop(const Locale('ar')),
              ),
            ],
          ),
        ),
      ),
    );

    if (picked != null && mounted) {
      await ref.read(appLocaleProvider.notifier).setLocale(picked);
    }
  }

  Future<void> _showNotificationsSheet() async {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Consumer(
        builder: (sheetContext, sheetRef, _) {
          final badge = sheetRef.watch(riderNotificationBadgeProvider);
          final owner = sheetRef
              .watch(sessionControllerProvider.select((s) => s.user?.id));
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: palette.line,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isArabic ? 'تفضيلات الإشعارات' : 'Notification preferences',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isArabic
                        ? 'يُحفظ هذا الخيار لهذا الحساب على هذا الجهاز. تبقى جميع الإشعارات متاحة في صندوق الوارد.'
                        : 'This setting is saved for this account on this device. All notifications remain in your inbox.',
                    style: TextStyle(
                        fontSize: 13, height: 1.4, color: palette.secondary),
                  ),
                  const SizedBox(height: 12),
                  if (badge.isLoading) const LinearProgressIndicator(),
                  if (badge.hasError)
                    TextButton(
                      onPressed: () =>
                          sheetRef.invalidate(riderNotificationBadgeProvider),
                      child: Text(isArabic ? 'إعادة المحاولة' : 'Retry'),
                    ),
                  if (owner != null &&
                      !badge.isLoading &&
                      badge.valueOrNull != null)
                    SwitchListTile(
                      key: const Key('settings-notification-badge'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(isArabic
                          ? 'شارة الإشعارات في الرئيسية'
                          : 'Home notification badge'),
                      value: badge.requireValue!,
                      onChanged: (value) async {
                        final store = sheetRef
                            .read(riderNotificationPreferenceStoreProvider);
                        final scope = ProviderScope.containerOf(sheetContext,
                            listen: false);
                        try {
                          await store.setBadge(owner, value);
                          scope.invalidate(riderNotificationBadgeProvider);
                        } catch (_) {
                          if (!sheetContext.mounted) return;
                          ScaffoldMessenger.of(sheetContext)
                              .showSnackBar(SnackBar(
                            content: Text(isArabic
                                ? 'تعذر حفظ التفضيل.'
                                : 'Could not save preference.'),
                          ));
                        }
                      },
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showLocationPermissionsSheet() async {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Consumer(
        builder: (sheetContext, sheetRef, _) {
          final locState = sheetRef.watch(currentLocationControllerProvider);
          final statusText = _locationPermissionLabel(
            locState,
            isArabic: isArabic,
          );
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: palette.line,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isArabic ? 'أذونات الموقع' : 'Location permissions',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isArabic
                        ? 'الحالة الحالية على الجهاز: $statusText'
                        : 'Current device status: $statusText',
                    key: const ValueKey('settings-location-status-detail'),
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isArabic
                        ? 'يستخدم RideX موقعك فقط أثناء استخدام التطبيق لتحديد نقطة الانطلاق ومتابعة الرحلة.'
                        : 'RideX uses your location while in use to detect pickup points and show nearby map context.',
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: palette.secondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () {
                      sheetRef
                          .read(currentLocationControllerProvider.notifier)
                          .refresh();
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 48),
                      side: BorderSide(color: palette.line),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      isArabic
                          ? 'تحديث حالة الإذن'
                          : 'Refresh permission status',
                      style: TextStyle(
                        color: palette.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: () async {
                      await sheetRef
                          .read(currentLocationControllerProvider.notifier)
                          .openAppSettings();
                    },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(double.infinity, 50),
                      backgroundColor: const Color(0xFF625BF6),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      isArabic ? 'فتح إعدادات الجهاز' : 'Open device settings',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showBecomeDriverSheet() {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final email = ref.read(sessionControllerProvider).user?.email;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.line,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isArabic ? 'كن سائقاً' : 'Become a driver',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isArabic
                    ? 'التقديم للقيادة غير متاح حالياً. التقديم باستخدام حسابك الحالي${email != null ? ' ($email)' : ''} سيحتفظ بصلاحيات الراكب أثناء المراجعة. تفعيل تقديم الوثائق والموافقة الإدارية قيد الإعداد في المرحلة القادمة.'
                    : 'Driver applications are not open yet. Applying with your account${email != null ? ' ($email)' : ''} will preserve Rider access during review. Driver document submission and admin promotion are planned for the cross-role backend phase.',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: palette.secondary,
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => Navigator.of(sheetContext).pop(),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  backgroundColor: const Color(0xFF625BF6),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(isArabic ? 'تم' : 'Done'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showInfoDialog({required String title, required String body}) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text(
          title,
          style: TextStyle(color: palette.ink, fontWeight: FontWeight.w800),
        ),
        content: Text(body, style: TextStyle(color: palette.secondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(isArabic ? 'إغلاق' : 'Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(sessionControllerProvider).role ?? RideRole.rider;
    final themeMode = ref.watch(appearanceThemeModeProvider);
    if (role == RideRole.driver) {
      return _DriverSettingsScreen(
        onSignOut: _signOut,
        themeMode: themeMode,
        onAppearanceTap: _showDriverAppearancePicker,
      );
    }

    final palette = HeritageHomePalette.of(context);
    final locale = ref.watch(appLocaleProvider);
    final isArabic = (Localizations.maybeLocaleOf(context)?.languageCode ??
            locale.languageCode) ==
        'ar';
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final preferences = ref.watch(riderNotificationBadgeProvider);
    final badge = preferences.isLoading ? null : preferences.valueOrNull;
    final notifLabel = badge == null
        ? null
        : badge
            ? (isArabic ? 'مفعّل' : 'On')
            : (isArabic ? 'متوقف' : 'Off');
    final langLabel = locale.languageCode == 'ar' ? 'العربية' : 'English';

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: ListView(
          key: const Key('rider-settings-content'),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
          children: [
            // Header row (.ntf-header / back arrow flush -8px)
            Row(
              children: [
                Transform.translate(
                  offset: Offset(isRtl ? 8 : -8, 0),
                  child: Semantics(
                    button: true,
                    label: isArabic ? 'رجوع' : 'Back',
                    child: InkWell(
                      key: const ValueKey('settings-back-button'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else {
                          context.go('/rider/profile');
                        }
                      },
                      child: SizedBox(
                        width: 38,
                        height: 38,
                        child: Center(
                          child: HeritageHistoryIcon.backArrow(
                            size: 22,
                            color: palette.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Text(
                    isArabic ? 'الإعدادات' : 'Settings',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: isArabic ? 0 : -0.6,
                      color: palette.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              isArabic
                  ? 'اضبط RideX بالطريقة التي تناسبك.'
                  : 'Make RideX work your way.',
              style: TextStyle(
                fontSize: 14,
                color: palette.secondary,
              ),
            ),
            const SizedBox(height: 20),

            // Appearance section
            Text(
              isArabic ? 'المظهر' : 'Appearance',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: palette.line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _ThemePreviewOption(
                      key: const ValueKey('settings-theme-light'),
                      mode: ThemeMode.light,
                      label: isArabic ? 'فاتح' : 'Light',
                      selected: themeMode == ThemeMode.light,
                      palette: palette,
                      onTap: () => _saveThemeMode(ThemeMode.light),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ThemePreviewOption(
                      key: const ValueKey('settings-theme-dark'),
                      mode: ThemeMode.dark,
                      label: isArabic ? 'داكن' : 'Dark',
                      selected: themeMode == ThemeMode.dark,
                      palette: palette,
                      onTap: () => _saveThemeMode(ThemeMode.dark),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ThemePreviewOption(
                      key: const ValueKey('settings-theme-system'),
                      mode: ThemeMode.system,
                      label: isArabic ? 'النظام' : 'System',
                      selected: themeMode == ThemeMode.system,
                      palette: palette,
                      onTap: () => _saveThemeMode(ThemeMode.system),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Preferences section
            Text(
              isArabic ? 'التفضيلات' : 'Preferences',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 6),
            _HeritageSettingsRow(
              key: const Key('settings-language-toggle'),
              icon: HeritageAccountIcon.globe(size: 19, color: palette.iris),
              title: isArabic ? 'اللغة' : 'Language',
              trailingValue: langLabel,
              palette: palette,
              onTap: () => _showLanguageSheet(locale),
            ),
            _HeritageSettingsRow(
              key: const Key('settings-notifications-row'),
              icon: HeritageBatch6Icon.bell(size: 19, color: palette.iris),
              title: isArabic ? 'الإشعارات' : 'Notifications',
              trailingValue: notifLabel,
              palette: palette,
              onTap: _showNotificationsSheet,
            ),
            _HeritageSettingsRow(
              key: const Key('settings-become-driver'),
              icon: HeritageBatch6Icon.car(size: 19, color: palette.iris),
              title: isArabic ? 'كن سائقاً' : 'Become a driver',
              palette: palette,
              showDivider: false,
              onTap: _showBecomeDriverSheet,
            ),
            const SizedBox(height: 22),

            // Privacy & security section
            Text(
              isArabic ? 'الخصوصية والأمان' : 'Privacy & security',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 6),
            _HeritageSettingsRow(
              key: const Key('settings-location-permissions'),
              icon:
                  HeritageAccountIcon.crosshair(size: 19, color: palette.iris),
              title: isArabic ? 'أذونات الموقع' : 'Location permissions',
              palette: palette,
              onTap: _showLocationPermissionsSheet,
            ),
            _HeritageSettingsRow(
              key: const Key('settings-change-password'),
              icon: HeritageAccountIcon.lock(size: 19, color: palette.iris),
              title: isArabic ? 'تغيير كلمة المرور' : 'Change password',
              palette: palette,
              onTap: () => _showInfoDialog(
                title: isArabic ? 'تغيير كلمة المرور' : 'Change password',
                body: isArabic
                    ? 'لإعادة تعيين كلمة المرور بشكل آمن، استخدم خيار "نسيت كلمة المرور" في شاشة تسجيل الدخول.'
                    : 'To securely reset your password, use the password recovery option on the Sign in screen.',
              ),
            ),
            _HeritageSettingsRow(
              key: const Key('settings-privacy-policy'),
              icon: HeritageAccountIcon.policy(size: 19, color: palette.iris),
              title: isArabic ? 'سياسة الخصوصية' : 'Privacy policy',
              palette: palette,
              showDivider: false,
              onTap: () => _showInfoDialog(
                title: isArabic ? 'سياسة الخصوصية' : 'Privacy policy',
                body: isArabic
                    ? 'يجمع RideX فقط بيانات الحساب والموقع اللازمة لإتمام رحلاتك وحماية سلامتك في الأردن.'
                    : 'RideX only collects account and location data required to complete your rides and protect trip safety in Jordan.',
              ),
            ),
            const SizedBox(height: 28),
            Text(
              isArabic ? 'RideX · الإصدار 1.0' : 'RideX · Version 1.0',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: palette.secondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemePreviewOption extends StatelessWidget {
  const _ThemePreviewOption({
    super.key,
    required this.mode,
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final ThemeMode mode;
  final String label;
  final bool selected;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tileBg = selected ? palette.soft : palette.bg;
    final borderColor = selected ? palette.iris : palette.line;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: tileBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
          side: BorderSide(
            color: borderColor,
            width: 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 36,
                  height: 44,
                  child: CustomPaint(
                    painter: _ThemeMiniCardPainter(mode: mode),
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected ? palette.iris : palette.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeMiniCardPainter extends CustomPainter {
  const _ThemeMiniCardPainter({required this.mode});

  final ThemeMode mode;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    canvas.save();
    canvas.clipRRect(rrect);

    if (mode == ThemeMode.light) {
      _paintCard(canvas, size, isDark: false);
    } else if (mode == ThemeMode.dark) {
      _paintCard(canvas, size, isDark: true);
    } else {
      // System diagonal split: light top-left, dark bottom-right
      _paintCard(canvas, size, isDark: false);
      final darkHalf = Path()
        ..moveTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.save();
      canvas.clipPath(darkHalf);
      _paintCard(canvas, size, isDark: true);
      canvas.restore();
    }

    canvas.restore();

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = mode == ThemeMode.dark
          ? const Color(0xFF353052)
          : const Color(0x1F242233);
    canvas.drawRRect(rrect, borderPaint);
  }

  void _paintCard(Canvas canvas, Size size, {required bool isDark}) {
    final bg = isDark ? const Color(0xFF1D1A2E) : const Color(0xFFFFFFFF);
    const accent = Color(0xFF625BF6);
    const line = Color(0x6B78768C);

    canvas.drawRect(Offset.zero & size, Paint()..color = bg);

    // Top Iris pill bar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(6, 7, size.width - 12, 6),
        const Radius.circular(3),
      ),
      Paint()..color = accent,
    );
    // Two muted skeleton lines
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(6, 17, (size.width - 12) * 0.82, 4),
        const Radius.circular(2),
      ),
      Paint()..color = line,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(6, 25, (size.width - 12) * 0.60, 4),
        const Radius.circular(2),
      ),
      Paint()..color = line,
    );
  }

  @override
  bool shouldRepaint(covariant _ThemeMiniCardPainter oldDelegate) =>
      oldDelegate.mode != mode;
}

class _HeritageSettingsRow extends StatelessWidget {
  const _HeritageSettingsRow({
    super.key,
    required this.icon,
    required this.title,
    required this.palette,
    required this.onTap,
    this.trailingValue,
    this.showDivider = true,
  });

  final Widget icon;
  final String title;
  final HeritageHomePalette palette;
  final VoidCallback onTap;
  final String? trailingValue;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: palette.soft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: icon,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                ),
                if (trailingValue != null && trailingValue!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    trailingValue!,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: palette.secondary,
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                HeritageAccountIcon.chevron(
                  size: 16,
                  color: palette.secondary.withValues(alpha: 0.7),
                ),
              ],
            ),
          ),
        ),
        if (showDivider) Divider(height: 1, color: palette.line),
      ],
    );
  }
}

class _LanguageOptionTile extends StatelessWidget {
  const _LanguageOptionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? palette.soft : palette.bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? palette.iris : palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                    Text(
                      subtitle,
                      style:
                          TextStyle(fontSize: 12.5, color: palette.secondary),
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_circle_rounded, color: palette.iris, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

String _themeModeLabel(ThemeMode mode, {required bool isArabic}) =>
    switch (mode) {
      ThemeMode.light => isArabic ? 'فاتح' : 'Light',
      ThemeMode.dark => isArabic ? 'داكن' : 'Dark',
      ThemeMode.system => isArabic ? 'النظام' : 'System default',
    };

String _locationPermissionLabel(
  CurrentLocationState state, {
  required bool isArabic,
}) {
  if (state.status == CurrentLocationStatus.serviceDisabled) {
    return isArabic
        ? 'خدمات الموقع متوقفة على الجهاز'
        : 'Location services disabled';
  }
  return switch (state.permission) {
    LocationPermissionStatus.granted =>
      isArabic ? 'مسموح أثناء استخدام التطبيق' : 'Allowed while using the app',
    LocationPermissionStatus.denied =>
      isArabic ? 'تم رفض الإذن' : 'Permission denied',
    LocationPermissionStatus.permanentlyDenied => isArabic
        ? 'مرفوض نهائياً (عدّله من إعدادات الجهاز)'
        : 'Permanently denied (update in device settings)',
    LocationPermissionStatus.notRequested =>
      isArabic ? 'لم يُطلب بعد' : 'Not requested yet',
  };
}

class _AppearanceSettingsRow extends StatelessWidget {
  const _AppearanceSettingsRow({
    required this.themeMode,
    required this.onTap,
  });

  final ThemeMode themeMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      icon: Icons.palette_outlined,
      title: 'Appearance',
      subtitle: 'Light, dark, or follow system settings',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _themeModeLabel(themeMode, isArabic: false),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Icon(
            Icons.chevron_right_rounded,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _DriverSettingsScreen extends StatelessWidget {
  const _DriverSettingsScreen({
    required this.onSignOut,
    required this.themeMode,
    required this.onAppearanceTap,
  });

  final VoidCallback onSignOut;
  final ThemeMode themeMode;
  final VoidCallback onAppearanceTap;

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Settings',
      bottomNavigationBar: const MockBottomNavBar(
        currentIndex: 3,
        profilePath: '/driver/profile',
      ),
      body: ListView(
        key: const Key('driver-settings-content'),
        children: [
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: context.rideXTheme.brandedPanel,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: context.rideXTheme.brandedPanelSubtle,
                  child: Icon(
                    Icons.person,
                    color: context.rideXTheme.brandedPanelForeground,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ahmed Yaser',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              color: context.rideXTheme.brandedPanelForeground,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Cash payment · Demo account',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: context.rideXTheme.brandedPanelMuted,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          _AppearanceSettingsRow(
            themeMode: themeMode,
            onTap: onAppearanceTap,
          ),
          const SizedBox(height: AppSpacing.sm),
          const _DriverSettingsTile(
            title: 'Notifications',
            subtitle: 'Mock notification preferences',
            icon: Icons.notifications_none_rounded,
          ),
          const SizedBox(height: AppSpacing.sm),
          const _DriverSettingsTile(
            title: 'Security',
            subtitle: 'Backend is not connected in this phase',
            icon: Icons.shield_outlined,
          ),
          const SizedBox(height: AppSpacing.sm),
          const _DriverSettingsTile(
            title: 'Language',
            subtitle: 'English',
            icon: Icons.language_rounded,
          ),
          const SizedBox(height: AppSpacing.sm),
          const _DriverSettingsTile(
            title: 'Contact us',
            subtitle: 'Support is mocked in this phase',
            icon: Icons.support_agent_rounded,
          ),
          const SizedBox(height: AppSpacing.xl),
          AppButton(
            label: 'Sign out',
            variant: AppButtonVariant.secondary,
            onPressed: onSignOut,
          ),
          const SizedBox(height: 92),
        ],
      ),
    );
  }
}

class _DriverSettingsTile extends StatelessWidget {
  const _DriverSettingsTile({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: CircleAvatar(
          backgroundColor: AppColors.cloud,
          child: Icon(icon, color: AppColors.ink),
        ),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}
