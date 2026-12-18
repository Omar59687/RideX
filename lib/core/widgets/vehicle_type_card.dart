import 'package:flutter/material.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/vehicle_type.dart';
import 'package:ridex/core/utils/money_utils.dart';
import 'package:ridex/core/widgets/status_chip.dart';
import 'package:ridex/core/widgets/vehicle_silhouette.dart';

class VehicleTypeCard extends StatelessWidget {
  const VehicleTypeCard({
    super.key,
    required this.vehicle,
    required this.selected,
    this.onTap,
  });

  final VehicleType vehicle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideXTheme = context.rideXTheme;
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.2;
    final type = switch (vehicle.id) {
      'taxi' => VehicleSilhouetteType.taxi,
      'suv' || 'premium' => VehicleSilhouetteType.suv,
      _ => VehicleSilhouetteType.car,
    };

    return Semantics(
      button: onTap != null,
      selected: selected,
      label: '${vehicle.name}, ${vehicle.capacity} seats, '
          '${vehicle.arrivalMinutes} minutes away, '
          '${formatMoney(vehicle.baseFare)}',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primaryContainer.withValues(alpha: 0.55)
              : scheme.surface,
          borderRadius: BorderRadius.circular(AppRadii.card),
          border: Border.all(
            color: selected ? scheme.primary : scheme.outline,
            width: selected ? 1.8 : 1,
          ),
          boxShadow: rideXTheme.cardShadows,
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadii.card),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 74),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: selected
                            ? scheme.surface
                            : scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.xs),
                        child: VehicleSilhouette(
                          type: type,
                          width: 60,
                          height: 36,
                          semanticLabel: vehicle.name,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  vehicle.name,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (vehicle.isPopular)
                                const StatusChip(label: 'Popular'),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            vehicle.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${vehicle.capacity} seats | '
                            '${vehicle.arrivalMinutes} min',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (largeText) ...[
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              formatMoney(vehicle.baseFare),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!largeText) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatMoney(vehicle.baseFare),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? scheme.primary
                                    : scheme.outline,
                                width: selected ? 2 : 1.5,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: selected
                                ? Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: scheme.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
