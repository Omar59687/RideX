import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/driver_finance/driver_finance_widgets.dart';

import 'driver_account_widgets.dart';
import 'driver_notification_preferences.dart';

class DriverSettingsScreen extends ConsumerStatefulWidget {
  const DriverSettingsScreen({super.key});

  @override
  ConsumerState<DriverSettingsScreen> createState() => _DriverSettingsState();
}

class _DriverSettingsState extends ConsumerState<DriverSettingsScreen>
    with WidgetsBindingObserver {
  bool _savingBadge = false;
  String t(String en, String ar) => driverText(context, en, ar);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(currentLocationControllerProvider.notifier).refresh();
    }
  }

  Future<void> _save(Future<void> Function() action) async {
    try {
      await action();
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text(t('The setting could not be saved.', 'تعذر حفظ الإعداد.')),
      ));
    }
  }

  Future<void> _language() async {
    final current = ref.read(appLocaleProvider);
    final selected = await showModalBottomSheet<Locale>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('English'),
              trailing:
                  current.languageCode == 'en' ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(sheet, const Locale('en')),
            ),
            ListTile(
              title: const Text('العربية'),
              trailing:
                  current.languageCode == 'ar' ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(sheet, const Locale('ar')),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        selected == null ||
        selected.languageCode == current.languageCode) {
      return;
    }
    await _save(() => ref.read(appLocaleProvider.notifier).setLocale(selected));
  }

  Future<void> _setBadge(String id, bool enabled) async {
    if (_savingBadge) return;
    final session = ref.read(sessionControllerProvider);
    if (session.user?.id != id) return;
    setState(() => _savingBadge = true);
    try {
      await _save(() async {
        await ref
            .read(appearancePreferencesProvider)
            .setBool(driverBadgePreferenceKey(id), enabled);
        if (!mounted ||
            !identical(ref.read(sessionControllerProvider), session)) {
          return;
        }
        ref.invalidate(driverInboxBadgePreferenceProvider(id));
      });
    } finally {
      if (mounted) setState(() => _savingBadge = false);
    }
  }

  Future<void> _inbox() async {
    await context.push('/driver/notifications');
    if (mounted) ref.invalidate(driverUnreadCountProvider);
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(appLocaleProvider);
    final theme = ref.watch(appearanceThemeModeProvider);
    final owner = ref.watch(sessionControllerProvider).user?.id;
    final location = ref.watch(currentLocationControllerProvider);
    final badge = owner == null
        ? null
        : ref.watch(driverInboxBadgePreferenceProvider(owner));
    final label = Theme.of(context).textTheme.titleMedium;
    final permission = switch (location.permission) {
      LocationPermissionStatus.granted => t('Allowed', 'مسموح'),
      LocationPermissionStatus.denied ||
      LocationPermissionStatus.permanentlyDenied =>
        t('Denied', 'مرفوض'),
      LocationPermissionStatus.notRequested => t('Not determined', 'غير محدد'),
    };
    return DriverAccountPage(
      key: const Key('driver-settings-content'),
      title: t('Settings', 'الإعدادات'),
      backPath: '/driver/profile',
      children: [
        Text(t('Make RideX work for you.', 'اضبط RideX بما يناسبك.')),
        const SizedBox(height: 18),
        Text(t('Appearance', 'المظهر'), style: label),
        const SizedBox(height: 8),
        DriverFinanceCard(
            child: Wrap(spacing: 8, children: [
          for (final (mode, title, icon) in [
            (ThemeMode.light, t('Light', 'فاتح'), Icons.light_mode_outlined),
            (ThemeMode.dark, t('Dark', 'داكن'), Icons.dark_mode_outlined),
            (
              ThemeMode.system,
              t('System', 'النظام'),
              Icons.settings_brightness
            ),
          ])
            ChoiceChip(
              label: Text(title),
              avatar: Icon(icon, size: 18),
              selected: mode == theme,
              onSelected: (_) {
                if (mode == theme) return;
                _save(() => ref
                    .read(appearanceThemeModeProvider.notifier)
                    .setThemeMode(mode));
              },
            ),
        ])),
        Text(t('Preferences', 'التفضيلات'), style: label),
        const SizedBox(height: 8),
        DriverFinanceCard(
            child: Column(children: [
          DriverAccountRow(t('Language', 'اللغة'), Icons.language,
              subtitle: locale.languageCode == 'ar' ? 'العربية' : 'English',
              onTap: _language),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t('Unread inbox badge', 'شارة الرسائل غير المقروءة')),
            subtitle: Text(t('In-app indicator only', 'مؤشر داخل التطبيق فقط')),
            value: badge?.valueOrNull == true,
            onChanged: owner != null && badge?.hasValue == true && !_savingBadge
                ? (value) => _setBadge(owner, value)
                : null,
          ),
          if (badge?.hasError == true)
            TextButton(
                onPressed: () =>
                    ref.invalidate(driverInboxBadgePreferenceProvider(owner!)),
                child: Text(t('Retry notification preference',
                    'إعادة قراءة تفضيل الإشعارات'))),
        ])),
        Text(t('Permissions & security', 'الأذونات والأمان'), style: label),
        const SizedBox(height: 8),
        DriverFinanceCard(
            child: Column(children: [
          DriverAccountRow(t('Location access', 'الوصول إلى الموقع'),
              Icons.location_on_outlined,
              subtitle: permission,
              onTap: () => _save(ref
                  .read(currentLocationControllerProvider.notifier)
                  .openAppSettings)),
          if (location.status == CurrentLocationStatus.serviceDisabled)
            DriverAccountRow(
                t('Device location settings', 'إعدادات الموقع في الجهاز'),
                Icons.gps_off,
                onTap: () => _save(ref
                    .read(currentLocationControllerProvider.notifier)
                    .openLocationSettings)),
          DriverAccountRow(
              t('Notifications', 'الإشعارات'), Icons.notifications_outlined,
              onTap: _inbox),
          DriverAccountRow(t('Help & support', 'المساعدة والدعم'),
              Icons.headset_mic_outlined,
              onTap: () => context.push('/driver/support')),
          DriverAccountRow(t('Sign out', 'تسجيل الخروج'), Icons.logout,
              onTap: () => confirmDriverSignOut(context, ref)),
        ])),
      ],
    );
  }
}
