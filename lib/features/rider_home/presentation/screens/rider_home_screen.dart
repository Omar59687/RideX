import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/providers/place_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/ride_current_location_map.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';
import 'package:ridex/features/rider_home/presentation/widgets/home_map_header.dart';
import 'package:ridex/features/rider_home/presentation/widgets/saved_recent_places.dart';

class RiderHomeScreen extends ConsumerStatefulWidget {
  const RiderHomeScreen({super.key});

  @override
  ConsumerState<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends ConsumerState<RiderHomeScreen> {
  bool _mapExpanded = false;

  void _startNewBooking() {
    ref.invalidate(placeSelectionControllerProvider);
    ref.invalidate(bookingControllerProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;
    final session = ref.watch(sessionControllerProvider);
    final booking = ref.watch(bookingControllerProvider);
    final notifications = ref.watch(notificationsControllerProvider);
    final name = session.user?.name.trim();
    final firstName = name == null || name.isEmpty
        ? 'Rider'
        : name.split(RegExp(r'\s+')).first;
    final unreadCount = notifications.where((item) => !item.isRead).length;

    return AppScaffold(
      showBack: false,
      padding: EdgeInsets.zero,
      maxContentWidth: 720,
      bottomNavigationBar: const RideXBottomNavigation(currentIndex: 0),
      body: SingleChildScrollView(
        key: const ValueKey('rider-home-scroll'),
        padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          HomeMapHeader(
            firstName: firstName,
            pickup: booking.pickup,
            unreadCount: unreadCount,
            onNotifications: () => context.push('/notifications'),
            onChangePickup: () => context.push('/rider/pickup'),
            showCompactMap: false,
            onPlanRide: () {
              _startNewBooking();
              context.push('/rider/destination');
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xl,
              AppSpacing.lg,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SavedRecentPlaces(
                  locations: MockData.locations.skip(1).toList(),
                  onPlaceTap: (location) {
                    _startNewBooking();
                    ref
                        .read(bookingControllerProvider.notifier)
                        .setDestination(location);
                    context.push('/rider/pickup');
                  },
                  onViewAll: () {
                    _startNewBooking();
                    context.push('/rider/destination');
                  },
                ),
                const SizedBox(height: AppSpacing.xl),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  children: [
                    Text(
                      l10n.aroundYou,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('rider-home-expand-map'),
                      onPressed: () =>
                          setState(() => _mapExpanded = !_mapExpanded),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        _mapExpanded ? l10n.collapseMap : l10n.expandMap,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  height: _mapExpanded ? 320 : 176,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    border: Border.all(color: scheme.outline),
                    boxShadow: rideX.cardShadows,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      const Positioned.fill(
                        child: RideCurrentLocationMap(
                          borderRadius: AppRadii.card,
                          semanticLabel: 'Rider map showing current location',
                        ),
                      ),
                      PositionedDirectional(
                        top: 12,
                        start: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: scheme.outline),
                          ),
                          child: Text(
                            l10n.yourArea,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                _QuickAccessCard(
                  onCanonicalPayment: () =>
                      context.push('/rider/canonical-payment'),
                  onNotifications: () => context.push('/rider/notifications'),
                  onRatings: () => context.push('/rider/ratings'),
                ),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }
}

class _QuickAccessCard extends StatelessWidget {
  const _QuickAccessCard({
    required this.onCanonicalPayment,
    required this.onNotifications,
    required this.onRatings,
  });

  final VoidCallback onCanonicalPayment;
  final VoidCallback onNotifications;
  final VoidCallback onRatings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rideX = context.rideXTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: scheme.outline),
        boxShadow: rideX.cardShadows,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('rider-canonical-payment-entry'),
              onPressed: onCanonicalPayment,
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Latest completed Cash Trip payment'),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              key: const ValueKey('rider-p9-notifications-entry'),
              onPressed: onNotifications,
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Persistent notifications'),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              key: const ValueKey('rider-p9-rating-history-entry'),
              onPressed: onRatings,
              icon: const Icon(Icons.star_outline),
              label: const Text('Trip rating history'),
            ),
          ],
        ),
      ),
    );
  }
}
