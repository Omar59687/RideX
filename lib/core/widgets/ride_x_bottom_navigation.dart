import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/core/models/ride_role.dart';

class RideXBottomNavigation extends StatelessWidget {
  const RideXBottomNavigation({
    super.key,
    required this.currentIndex,
    this.role = RideRole.rider,
  });

  final int currentIndex;
  final RideRole role;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final homePath = switch (role) {
      RideRole.rider => '/rider/home',
      RideRole.driver => '/driver/home',
      RideRole.admin => '/admin',
    };
    final profilePath = switch (role) {
      RideRole.rider => '/rider/profile',
      RideRole.driver => '/driver/profile',
      RideRole.admin => '/admin',
    };
    final paths = [homePath, '/history', profilePath, '/settings'];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(color: scheme.outline.withValues(alpha: 0.7)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: NavigationBar(
          height: 68,
          elevation: 0,
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          indicatorColor: scheme.primary.withValues(alpha: 0.12),
          selectedIndex: currentIndex.clamp(0, paths.length - 1),
          onDestinationSelected: (index) => context.go(paths[index]),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home_rounded),
              label: l10n.navHome,
            ),
            NavigationDestination(
              icon: const Icon(Icons.history_rounded),
              selectedIcon: const Icon(Icons.history_rounded),
              label: l10n.navHistory,
            ),
            NavigationDestination(
              icon: const Icon(Icons.person_outline_rounded),
              selectedIcon: const Icon(Icons.person_rounded),
              label: l10n.navProfile,
            ),
            NavigationDestination(
              icon: const Icon(Icons.tune_outlined),
              selectedIcon: const Icon(Icons.tune_rounded),
              label: l10n.navSettings,
            ),
          ],
        ),
      ),
    );
  }
}
