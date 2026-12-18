import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/theme/app_colors.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/mock_bottom_nav_bar.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';
import 'package:ridex/core/widgets/settings_row.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  var _isSigningOut = false;

  Future<void> _signOut() async {
    setState(() => _isSigningOut = true);
    try {
      await ref.read(sessionControllerProvider.notifier).signOut();
      if (mounted) context.go('/sign-in');
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSigningOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sign out could not be completed. Try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(sessionControllerProvider).role ?? RideRole.rider;
    final themeMode = ref.watch(appearanceThemeModeProvider);
    if (role == RideRole.driver) {
      return _DriverSettingsScreen(
        onSignOut: _signOut,
        themeMode: themeMode,
        onAppearanceTap: _showAppearancePicker,
      );
    }

    final l10n = context.l10n;
    final locale = ref.watch(appLocaleProvider);
    final preferences = ref.watch(notificationPreferencesProvider);
    return AppScaffold(
      title: 'Settings',
      maxContentWidth: 600,
      bottomNavigationBar: const RideXBottomNavigation(currentIndex: 3),
      body: ListView(
        key: const Key('rider-settings-content'),
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Text(
            l10n.settingsSubtitle,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: AppSpacing.md),
          _SectionLabel(l10n.appearanceSection.toUpperCase()),
          const SizedBox(height: AppSpacing.sm),
          _SettingsGroup(
            children: [
              _AppearanceSettingsRow(
                themeMode: themeMode,
                onTap: _showAppearancePicker,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          _HeritageAppearanceStrip(
            selectedMode: themeMode,
            onSelected: _saveThemeMode,
          ),
          const SizedBox(height: AppSpacing.lg),
          const _SectionLabel('NOTIFICATIONS'),
          const SizedBox(height: AppSpacing.sm),
          _SettingsGroup(
            children: [
              _PreferenceRow(
                icon: Icons.notifications_active_outlined,
                title: 'Push notifications',
                subtitle: 'Driver arrival and trip updates',
                value: preferences.push,
                onChanged: (value) => ref
                    .read(notificationPreferencesProvider.notifier)
                    .state = preferences.copyWith(push: value),
                controlKey: const Key('settings-push'),
              ),
              const Divider(height: 1),
              _PreferenceRow(
                icon: Icons.sms_outlined,
                title: 'SMS notifications',
                subtitle: 'Important booking updates',
                value: preferences.sms,
                onChanged: (value) => ref
                    .read(notificationPreferencesProvider.notifier)
                    .state = preferences.copyWith(sms: value),
                controlKey: const Key('settings-sms'),
              ),
              const Divider(height: 1),
              _PreferenceRow(
                icon: Icons.alternate_email_rounded,
                title: 'Email notifications',
                subtitle: 'Receipts and RideX news',
                value: preferences.email,
                onChanged: (value) => ref
                    .read(notificationPreferencesProvider.notifier)
                    .state = preferences.copyWith(email: value),
                controlKey: const Key('settings-email'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Preferences are saved for this session. Notification delivery is not connected yet.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const _SectionLabel('ACCOUNT & EXPERIENCE'),
          const SizedBox(height: AppSpacing.sm),
          _SettingsGroup(
            children: [
              SettingsRow(
                key: const Key('settings-language-toggle'),
                icon: Icons.language_rounded,
                title: l10n.languageLabel,
                subtitle: locale.languageCode == 'ar'
                    ? l10n.languageArabic
                    : l10n.languageEnglish,
                onTap: () => ref
                    .read(appLocaleProvider.notifier)
                    .setLocale(
                      locale.languageCode == 'ar'
                          ? const Locale('en')
                          : const Locale('ar'),
                    ),
              ),
              const Divider(height: 1),
              SettingsRow(
                key: const Key('settings-become-driver'),
                icon: Icons.directions_car_outlined,
                title: l10n.becomeADriver,
                subtitle: l10n.becomeADriverPhase5Note,
                onTap: _showBecomeDriverSheet,
              ),
              const Divider(height: 1),
              const SettingsRow(
                icon: Icons.shield_outlined,
                title: 'Security',
                subtitle: 'Password and trusted devices',
                enabled: false,
                trailing: _ComingSoonLabel(),
              ),
              const Divider(height: 1),
              const SettingsRow(
                icon: Icons.privacy_tip_outlined,
                title: 'Privacy policy',
                subtitle: 'Data handling and terms',
                enabled: false,
                trailing: _ComingSoonLabel(),
              ),
              const Divider(height: 1),
              const SettingsRow(
                icon: Icons.support_agent_rounded,
                title: 'Contact & support',
                subtitle: 'Help with your rides',
                enabled: false,
                trailing: _ComingSoonLabel(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: context.rideXTheme.surfaceLive,
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.accessibility_new_rounded),
                SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Motion & accessibility\nRideX follows your device text size and reduced-motion preference.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            key: const Key('settings-sign-out'),
            label: 'Sign out',
            icon: Icons.logout_rounded,
            variant: AppButtonVariant.secondary,
            destructive: true,
            isLoading: _isSigningOut,
            onPressed: _isSigningOut ? null : _signOut,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'RideX · Version 1.0',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  void _showBecomeDriverSheet() {
    final l10n = context.l10n;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.becomeADriver,
              style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.becomeADriverPhase5Note,
              style: Theme.of(sheetContext).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: l10n.done,
              onPressed: () => Navigator.of(sheetContext).pop(),
            ),
          ],
        ),
      ),
    );
  }

  void _showAppearancePicker() {
    final selectedMode = ref.read(appearanceThemeModeProvider);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              child: Text(
                'Appearance',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
            ),
            for (final mode in ThemeMode.values)
              RadioListTile<ThemeMode>(
                title: Text(_themeModeLabel(mode)),
                value: mode,
                // Keep compatibility with the project's Flutter 3.27 baseline;
                // RadioGroup replaced these parameters in later Flutter versions.
                // ignore: deprecated_member_use
                groupValue: selectedMode,
                // ignore: deprecated_member_use
                onChanged: (value) {
                  if (value == null) return;
                  Navigator.of(sheetContext).pop();
                  _saveThemeMode(value);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveThemeMode(ThemeMode mode) async {
    try {
      await ref.read(appearanceThemeModeProvider.notifier).setThemeMode(mode);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Appearance changed, but could not be saved.'),
        ),
      );
    }
  }
}

String _themeModeLabel(ThemeMode mode) => switch (mode) {
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
      ThemeMode.system => 'System default',
    };

class _HeritageAppearanceStrip extends StatelessWidget {
  const _HeritageAppearanceStrip({
    required this.selectedMode,
    required this.onSelected,
  });

  final ThemeMode selectedMode;
  final ValueChanged<ThemeMode> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final options = [
      (
        mode: ThemeMode.light,
        label: '${l10n.themeLight} UI',
        icon: Icons.light_mode_outlined,
      ),
      (
        mode: ThemeMode.dark,
        label: '${l10n.themeDark} UI',
        icon: Icons.dark_mode_outlined,
      ),
      (
        mode: ThemeMode.system,
        label: l10n.themeSystem,
        icon: Icons.brightness_auto_outlined,
      ),
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: scheme.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Row(
          children: [
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0) const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: InkWell(
                  key: ValueKey('settings-theme-card-${options[i].mode.name}'),
                  onTap: () => onSelected(options[i].mode),
                  borderRadius: BorderRadius.circular(14),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: selectedMode == options[i].mode
                          ? scheme.primaryContainer.withValues(alpha: 0.6)
                          : scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selectedMode == options[i].mode
                            ? scheme.primary
                            : scheme.outline.withValues(alpha: 0.5),
                        width: selectedMode == options[i].mode ? 1.6 : 1,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          options[i].icon,
                          size: 20,
                          color: selectedMode == options[i].mode
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          options[i].label,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: selectedMode == options[i].mode
                                ? scheme.primary
                                : scheme.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            letterSpacing: 1.1,
          ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        child: Column(children: children),
      ),
    );
  }
}

class _PreferenceRow extends StatelessWidget {
  const _PreferenceRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    required this.controlKey,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Key controlKey;

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: Switch.adaptive(
        key: controlKey,
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

class _ComingSoonLabel extends StatelessWidget {
  const _ComingSoonLabel();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: context.rideXTheme.disabledBackground,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Text(
        'Coming soon',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: context.rideXTheme.disabledContent,
            ),
      ),
    );
  }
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
            _themeModeLabel(themeMode),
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
