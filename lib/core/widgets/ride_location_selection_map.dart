import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/widgets/map_placeholder.dart';

class RideLocationSelectionMap extends ConsumerWidget {
  const RideLocationSelectionMap({
    super.key,
    required this.activeEndpoint,
    required this.pickup,
    required this.destination,
    required this.currentLocation,
    required this.onPointSelected,
    this.stops = const [],
    this.routeGeometry = const [],
    this.height = 280,
    this.borderRadius = 20,
    this.fallbackBuilder,
    this.showUnavailableBanner = true,
    this.selectOnCameraIdle = false,
    this.onCameraDragStart,
    this.onCameraDragEnd,
    this.routeColor,
    this.interactive = true,
    this.mapPadding = EdgeInsets.zero,
  });

  final LocationEndpoint activeEndpoint;
  final RideLocation? pickup;
  final RideLocation? destination;
  final LocationPoint? currentLocation;
  final List<RideLocation> stops;
  final List<LocationPoint> routeGeometry;
  final ValueChanged<LocationPoint> onPointSelected;
  final double height;
  final double borderRadius;
  final WidgetBuilder? fallbackBuilder;
  final bool showUnavailableBanner;
  final bool selectOnCameraIdle;
  final VoidCallback? onCameraDragStart;
  final VoidCallback? onCameraDragEnd;
  final Color? routeColor;
  final bool interactive;
  final EdgeInsets mapPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(mapConfigurationProvider);
    final supported = ref.watch(mapPlatformSupportedProvider);
    final mapAvailable = supported && configured.valueOrNull == true;
    return SizedBox(
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: mapAvailable
            ? ref.watch(locationSelectionMapBuilderProvider)(
                context,
                activeEndpoint: activeEndpoint,
                pickup: pickup,
                destination: destination,
                currentLocation: currentLocation,
                stops: stops,
                routeGeometry: routeGeometry,
                onPointSelected: onPointSelected,
                selectOnCameraIdle: selectOnCameraIdle,
                onCameraDragStart: onCameraDragStart,
                onCameraDragEnd: onCameraDragEnd,
                routeColor: routeColor,
                interactive: interactive,
                mapPadding: mapPadding,
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  if (fallbackBuilder != null)
                    fallbackBuilder!(context)
                  else
                    const MapPlaceholder(
                      semanticLabel: 'Map unavailable for manual pin selection',
                    ),
                  if (showUnavailableBanner)
                    PositionedDirectional(
                      start: 12,
                      bottom: 12,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surface
                              .withValues(alpha: .94),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                        ),
                        child: const Padding(
                          padding:
                              EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.info_outline_rounded, size: 14),
                              SizedBox(width: 6),
                              Text(
                                'Map unavailable · Search still works',
                                style: TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
