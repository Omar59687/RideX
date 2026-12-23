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
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF231F3D) : const Color(0xFFFFFFFF);
    final line = isDark ? const Color(0xFF3C365C) : const Color(0xFFE4E0EB);
    final iris = isDark ? const Color(0xFF7C76FF) : const Color(0xFF625BF6);
    final secondary =
        isDark ? const Color(0xFFBDB9CF) : const Color(0xFF686578);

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
    final rider = role == RideRole.rider;
    final paths = rider
        ? [homePath, '/history', '/rider/saved-places', profilePath]
        : [homePath, '/history', profilePath, '/settings'];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: surface,
        border: Border(
          top: BorderSide(color: line),
        ),
      ),
      child: SafeArea(
        top: false,
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            height: 62,
            backgroundColor: surface,
            surfaceTintColor: Colors.transparent,
            indicatorColor: Colors.transparent,
            overlayColor: WidgetStatePropertyAll(iris.withValues(alpha: 0.08)),
            iconTheme: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return IconThemeData(
                size: 23,
                color: selected ? iris : secondary,
              );
            }),
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return theme.textTheme.labelSmall?.copyWith(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                letterSpacing: 0,
                height: 1.15,
                color: selected ? iris : secondary,
              );
            }),
          ),
          child: NavigationBar(
            elevation: 0,
            selectedIndex: currentIndex.clamp(0, paths.length - 1),
            onDestinationSelected: (index) {
              if (index == currentIndex) return;
              context.go(paths[index]);
            },
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: const Icon(Icons.home_outlined),
                label: l10n.navHome,
              ),
              NavigationDestination(
                icon: Icon(
                  rider ? Icons.access_time_rounded : Icons.history_rounded,
                ),
                selectedIcon: Icon(
                  rider ? Icons.access_time_rounded : Icons.history_rounded,
                ),
                label: rider ? l10n.navActivity : l10n.navHistory,
              ),
              NavigationDestination(
                icon: Icon(
                  rider
                      ? Icons.bookmark_border_rounded
                      : Icons.person_outline_rounded,
                ),
                selectedIcon: Icon(
                  rider
                      ? Icons.bookmark_border_rounded
                      : Icons.person_outline_rounded,
                ),
                label: rider ? l10n.navSaved : l10n.navProfile,
              ),
              NavigationDestination(
                icon: Icon(
                  rider
                      ? Icons.person_outline_rounded
                      : Icons.settings_outlined,
                ),
                selectedIcon: Icon(
                  rider
                      ? Icons.person_outline_rounded
                      : Icons.settings_outlined,
                ),
                label: rider ? l10n.navAccount : l10n.navSettings,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
