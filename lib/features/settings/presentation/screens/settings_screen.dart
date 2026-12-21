import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_colors.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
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
    final session = ref.watch(sessionControllerProvider);
    final role = session.role ?? RideRole.rider;
    final themeMode = ref.watch(appearanceThemeModeProvider);
    if (role == RideRole.driver) {
      return _DriverSettingsScreen(
        onSignOut: _signOut,
        themeMode: themeMode,
        onAppearanceTap: _showAppearancePicker,
        user: session.user,
      );
    }

    return AppScaffold(
      title: 'Settings',
      maxContentWidth: 600,
      bottomNavigationBar: const RideXBottomNavigation(currentIndex: 3),
      body: ListView(
        key: const Key('rider-settings-content'),
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          const SizedBox(height: AppSpacing.sm),
          const _SectionLabel('NOTIFICATIONS'),
          const SizedBox(height: AppSpacing.sm),
          Card(
            child: ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: const Text('Stored in-app notifications'),
              subtitle: const Text(
                'Ride updates appear in Notification Center. Push, SMS and email delivery are unavailable.',
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Stored notifications are separate from push delivery.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const _SectionLabel('ACCOUNT & EXPERIENCE'),
          const SizedBox(height: AppSpacing.sm),
          _SettingsGroup(
            children: [
              _AppearanceSettingsRow(
                themeMode: themeMode,
                onTap: _showAppearancePicker,
              ),
              const Divider(height: 1),
              SettingsRow(
                icon: Icons.shield_outlined,
                title: 'Security',
                subtitle: 'Security settings are unavailable in this build.',
                enabled: false,
                trailing: _UnavailableLabel(),
              ),
              Divider(height: 1),
              SettingsRow(
                icon: Icons.language_rounded,
                title: 'Language',
                subtitle: 'Language switching is unavailable in this build.',
                enabled: false,
                trailing: _UnavailableLabel(),
              ),
              Divider(height: 1),
              SettingsRow(
                icon: Icons.support_agent_rounded,
                title: 'Contact & support',
                subtitle: 'Support contact is unavailable in this build.',
                enabled: false,
                trailing: _UnavailableLabel(),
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
            'RideX V2 · Urban Aurora',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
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

class _UnavailableLabel extends StatelessWidget {
  const _UnavailableLabel();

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
        'Unavailable',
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
    required this.user,
  });

  final VoidCallback onSignOut;
  final ThemeMode themeMode;
  final VoidCallback onAppearanceTap;
  final AppUser? user;

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Settings',
      bottomNavigationBar: const RideXBottomNavigation(
        currentIndex: 3,
        role: RideRole.driver,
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
                        user?.name ?? 'Driver profile unavailable',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              color: context.rideXTheme.brandedPanelForeground,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        user?.email ?? 'Authenticated Driver account',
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
          _DriverSettingsTile(
            title: 'Notifications',
            subtitle:
                'Stored updates are in Notification Center. Push delivery is unavailable.',
            icon: Icons.notifications_none_rounded,
            onTap: () => context.push('/driver/notifications'),
          ),
          const SizedBox(height: AppSpacing.sm),
          const _DriverSettingsTile(
            title: 'Security',
            subtitle: 'Security settings are unavailable in this build.',
            icon: Icons.shield_outlined,
          ),
          const SizedBox(height: AppSpacing.sm),
          const _DriverSettingsTile(
            title: 'Language',
            subtitle: 'Language switching is unavailable in this build.',
            icon: Icons.language_rounded,
          ),
          const SizedBox(height: AppSpacing.sm),
          const _DriverSettingsTile(
            title: 'Contact us',
            subtitle: 'Support contact is unavailable in this build.',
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
    this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;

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
        trailing:
            onTap == null ? null : const Icon(Icons.chevron_right_rounded),
        enabled: onTap != null,
        onTap: onTap,
      ),
    );
  }
}
