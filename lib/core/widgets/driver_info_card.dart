import 'package:flutter/material.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/widgets/status_chip.dart';
import 'package:ridex/core/widgets/vehicle_silhouette.dart';

class DriverInfoCard extends StatelessWidget {
  const DriverInfoCard({
    super.key,
    required this.driver,
    this.onCall,
    this.onMessage,
    this.avatar,
  });

  final DriverSummary driver;
  final VoidCallback? onCall;
  final VoidCallback? onMessage;
  final Widget? avatar;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideXTheme = context.rideXTheme;

    return Semantics(
      container: true,
      label: '${driver.name}, rated ${driver.rating}, '
          '${driver.vehicleName}, plate ${driver.plate}, '
          '${driver.etaMinutes} minutes away',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(AppRadii.card),
          border: Border.all(color: scheme.outline),
          boxShadow: rideXTheme.cardShadows,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: scheme.primaryContainer,
                    foregroundColor: scheme.onPrimaryContainer,
                    child: avatar ?? const Icon(Icons.person_rounded, size: 26),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          driver.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.star_rounded,
                                  color: rideXTheme.warning,
                                  size: 16,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '${driver.rating}',
                                  style: theme.textTheme.labelLarge,
                                ),
                              ],
                            ),
                            StatusChip(
                              label: '${driver.etaMinutes} min away',
                              tone: StatusChipTone.information,
                              icon: Icons.access_time_rounded,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    flex: 0,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 112),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                      const VehicleSilhouette(
                        type: VehicleSilhouetteType.car,
                        width: 64,
                        height: 28,
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: scheme.onSurfaceVariant),
                        ),
                        child: Text(
                          driver.plate,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        driver.vehicleName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (onCall != null || onMessage != null) ...[
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    if (onCall != null)
                      Expanded(
                        child: Semantics(
                          label: 'Call driver',
                          button: true,
                          child: FilledButton.icon(
                            onPressed: onCall,
                            icon: const Icon(Icons.call_rounded, size: 18),
                            label: Text(l10n.callDriver),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(44),
                            ),
                          ),
                        ),
                      ),
                    if (onCall != null && onMessage != null)
                      const SizedBox(width: AppSpacing.sm),
                    if (onMessage != null)
                      Expanded(
                        child: Semantics(
                          label: 'Message driver',
                          button: true,
                          child: FilledButton.icon(
                            onPressed: onMessage,
                            icon: const Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 18,
                            ),
                            label: Text(l10n.messageDriver),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(44),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
