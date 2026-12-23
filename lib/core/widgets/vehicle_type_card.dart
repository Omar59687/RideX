import 'package:flutter/material.dart';
import 'package:ridex/core/models/vehicle_type.dart';
import 'package:ridex/core/widgets/vehicle_silhouette.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

class VehicleTypeCard extends StatelessWidget {
  const VehicleTypeCard({
    super.key,
    required this.vehicle,
    required this.selected,
    this.compact = false,
    this.estimatedFareJod,
    this.onTap,
  });

  final VehicleType vehicle;
  final bool selected;
  final bool compact;
  final double? estimatedFareJod;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.25;
    final fareValue = estimatedFareJod;
    final fareLabel =
        fareValue == null ? null : '${fareValue.toStringAsFixed(2)} JOD';
    final luggageCount = _luggageFor(vehicle.id);
    final localizedDesc = _descriptionFor(vehicle, isArabic: isArabic);
    final type = switch (vehicle.id) {
      'taxi' => VehicleSilhouetteType.taxi,
      'suv' || 'premium' || 'xl' => VehicleSilhouetteType.suv,
      _ => VehicleSilhouetteType.car,
    };

    return Semantics(
      button: onTap != null,
      selected: selected,
      label: '${vehicle.name}, ${vehicle.capacity} seats'
          '${fareLabel == null ? '' : ', $fareLabel'}',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: selected ? palette.soft : palette.surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: selected ? palette.iris : palette.line,
            width: 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(15),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: compact ? 64 : 74),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: compact ? 8 : 10,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: compact ? 52 : 62,
                      height: compact ? 32 : 36,
                      child: Center(
                        child: VehicleSilhouette(
                          type: type,
                          width: compact ? 50 : 60,
                          height: compact ? 30 : 35,
                          color: selected
                              ? palette.iris
                              : palette.ink.withValues(alpha: 0.78),
                          semanticLabel: vehicle.name,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            vehicle.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                              color: palette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            localizedDesc,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              height: 1.25,
                              color: palette.secondary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.person_outline_rounded,
                                size: 12.5,
                                color: palette.secondary,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                '${vehicle.capacity} seats',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: palette.secondary,
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 5),
                                child: Text(
                                  '|',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: palette.line,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.luggage_outlined,
                                size: 12.5,
                                color: palette.secondary,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                '$luggageCount',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: palette.secondary,
                                ),
                              ),
                            ],
                          ),
                          if (largeText && fareLabel != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              fareLabel,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: palette.ink,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!largeText && fareLabel != null) ...[
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            fareLabel,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: palette.ink,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 9),
                          Container(
                            width: 19,
                            height: 19,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected ? palette.iris : palette.line,
                                width: 2,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: selected
                                ? Container(
                                    width: 9,
                                    height: 9,
                                    decoration: BoxDecoration(
                                      color: palette.iris,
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

  int _luggageFor(String id) => switch (id) {
        'economy' => 2,
        'standard' || 'comfort' => 3,
        'premium' || 'xl' || 'suv' => 4,
        _ => 2,
      };

  String _descriptionFor(VehicleType vehicle, {required bool isArabic}) {
    if (!isArabic) return vehicle.description;
    return switch (vehicle.id) {
      'economy' => 'قيمة ذكية للمشاوير اليومية.',
      'standard' || 'comfort' => 'راحة أكبر وسائقون بتقييم عالٍ.',
      'premium' || 'xl' => 'سيارات فسيحة وهادئة.',
      _ => vehicle.description,
    };
  }
}
