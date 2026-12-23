import 'package:flutter/material.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/widgets/ride_current_location_map.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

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
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final pickupText = pickup == null
        ? l10n.pickupNotSelected
        : localizedLocationLabel(pickup!, locale);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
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
                  child: RideXHeritageWordmark(fontSize: 27),
                ),
              ),
              const SizedBox(width: 12),
              _NotificationButton(
                count: unreadCount,
                palette: palette,
                onPressed: onNotifications,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            l10n.goodMorning(firstName),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineLarge?.copyWith(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              height: 1.15,
              letterSpacing: isArabic ? 0 : -1.04,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onChangePickup,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: palette.aqua,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            pickupText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                              color: palette.secondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (onChangePickup != null) ...[
                const SizedBox(width: 8),
                InkWell(
                  key: const ValueKey('rider-home-change-pickup'),
                  onTap: onChangePickup,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                    child: Text(
                      l10n.change,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                        color: palette.iris,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: palette.iris,
              borderRadius: BorderRadius.circular(17),
              boxShadow: palette.shadowIris,
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(17),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('rider-destination-search-card'),
                onTap: onPlanRide,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 58),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.search_rounded,
                          color: Colors.white,
                          size: 21,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            l10n.whereTo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTextStyles.fontFamilyFor(locale),
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 16.5,
                              height: 1.2,
                              letterSpacing: isArabic ? 0 : -0.25,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.white.withValues(alpha: 0.92),
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (showCompactMap) ...[
            const SizedBox(height: 14),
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
  const _NotificationButton({
    required this.count,
    required this.palette,
    required this.onPressed,
  });

  final int count;
  final HeritageHomePalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Notifications',
      child: Semantics(
        button: true,
        label: count > 0 ? 'Notifications, $count unread' : 'Notifications',
        child: Material(
          color: palette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
            side: BorderSide(color: palette.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('rider-home-notifications'),
            onTap: onPressed,
            child: SizedBox(
              width: 42,
              height: 42,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(
                    Icons.notifications_none_rounded,
                    size: 20,
                    color: palette.ink,
                  ),
                  if (count > 0)
                    PositionedDirectional(
                      top: 8,
                      end: 9,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: palette.coral,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: palette.surface,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
