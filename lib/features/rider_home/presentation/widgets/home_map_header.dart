import 'package:flutter/material.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/widgets/ride_current_location_map.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';

class HomeMapHeader extends StatelessWidget {
  const HomeMapHeader({
    super.key,
    required this.firstName,
    this.pickup,
    required this.unreadCount,
    required this.onNotifications,
    required this.onPlanRide,
    this.onChangePickup,
    this.showCompactMap = true,
  });

  final String firstName;
  final RideLocation? pickup;
  final int unreadCount;
  final VoidCallback onNotifications;
  final VoidCallback onPlanRide;
  final VoidCallback? onChangePickup;
  final bool showCompactMap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: RideXHeritageWordmark(fontSize: 24),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _NotificationButton(
                count: unreadCount,
                onPressed: onNotifications,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            l10n.goodMorning(firstName),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: rideX.routeLive,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  pickup?.address ?? l10n.pickupNotSelected,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (onChangePickup != null)
                TextButton(
                  key: const ValueKey('rider-home-change-pickup'),
                  onPressed: onChangePickup,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 34),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    l10n.change,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: rideX.brandGradient,
              borderRadius: BorderRadius.circular(AppRadii.card),
              boxShadow: rideX.floatingShadows,
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadii.card),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('rider-destination-search-card'),
                onTap: onPlanRide,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: 18,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.search_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          l10n.whereTo,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (showCompactMap) ...[
            const SizedBox(height: AppSpacing.md),
            const RideCurrentLocationMap(
              height: 120,
              borderRadius: AppRadii.card,
              semanticLabel: 'Rider map showing current location',
            ),
          ],
        ],
      ),
    );
  }
}

class _NotificationButton extends StatelessWidget {
  const _NotificationButton({required this.count, required this.onPressed});

  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rideX = context.rideXTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outline),
        boxShadow: rideX.cardShadows,
      ),
      child: Badge(
        isLabelVisible: count > 0,
        smallSize: 8,
        backgroundColor: rideX.pickup,
        offset: const Offset(-6, 6),
        child: IconButton(
          tooltip: 'Notifications',
          onPressed: onPressed,
          icon: Icon(
            Icons.notifications_none_rounded,
            color: scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
