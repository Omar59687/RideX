import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/place_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/google_maps_attribution.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/core/widgets/route_status_panel.dart';
import 'package:ridex/features/booking/presentation/widgets/location_search_panel.dart';
import 'package:ridex/features/booking/presentation/widgets/stops_section.dart';

class DestinationSelectionScreen extends ConsumerStatefulWidget {
  const DestinationSelectionScreen({super.key});

  @override
  ConsumerState<DestinationSelectionScreen> createState() =>
      _DestinationSelectionScreenState();
}

class _DestinationSelectionScreenState
    extends ConsumerState<DestinationSelectionScreen> {
  final _search = TextEditingController();
  bool _showMap = true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _selectQuickPlace(RideLocation location) {
    _search.text = location.label;
    ref.read(bookingControllerProvider.notifier).setDestination(location);
  }

  @override
  Widget build(BuildContext context) {
    const endpoint = LocationEndpoint.destination;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;
    final selection = ref.watch(placeSelectionControllerProvider(endpoint));
    final selectionController =
        ref.read(placeSelectionControllerProvider(endpoint).notifier);
    final draft = ref.watch(bookingControllerProvider);
    final route = ref.watch(routeControllerProvider);
    final current = ref.watch(currentLocationControllerProvider).point;
    final quickPlaces = MockData.locations.skip(1).take(2).toList();

    return AppScaffold(
      title: l10n.chooseDestination,
      body: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        children: [
          Text(
            l10n.whereTo,
            style: theme.textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            l10n.planYourRideSubtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(color: scheme.outline),
              boxShadow: rideX.cardShadows,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LocationSearchPanel(
                    endpoint: endpoint,
                    state: selection,
                    controller: _search,
                    onChanged: selectionController.search,
                    onSubmitted: selectionController.submitAddress,
                    onPredictionSelected: (index) => selectionController
                        .selectPrediction(selection.predictions[index]),
                    onRetry: selectionController.retrySearch,
                    onRetryAddress: selectionController.retryAddress,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _SelectedLocation(location: draft.destination),
                  if (draft.destination?.providerName == 'google') ...[
                    const SizedBox(height: AppSpacing.xs),
                    const Align(
                      alignment: Alignment.centerRight,
                      child: GoogleMapsAttribution(),
                    ),
                  ],
                  const Divider(height: AppSpacing.xl),
                  const StopsSection(),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            l10n.yourPlaces,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              for (var i = 0; i < quickPlaces.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _QuickPlaceChip(
                    icon: i == 0
                        ? Icons.home_outlined
                        : Icons.work_outline_rounded,
                    title: i == 0 ? l10n.placeHome : l10n.placeWork,
                    subtitle: quickPlaces[i].label,
                    onTap: () => _selectQuickPlace(quickPlaces[i]),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.chooseOnMap,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton.icon(
                key: const ValueKey('destination-toggle-map'),
                onPressed: () => setState(() => _showMap = !_showMap),
                icon: Icon(
                  _showMap
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.map_outlined,
                  size: 18,
                ),
                label: Text(_showMap ? l10n.collapseMap : l10n.expandMap),
              ),
            ],
          ),
          if (_showMap) ...[
            const SizedBox(height: AppSpacing.xs),
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadii.card),
                border: Border.all(color: scheme.outline),
                boxShadow: rideX.cardShadows,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.card),
                child: RideLocationSelectionMap(
                  activeEndpoint: endpoint,
                  pickup: draft.pickup,
                  destination: draft.destination,
                  currentLocation: current,
                  routeGeometry: route.resultFor(draft)?.geometry ?? const [],
                  onPointSelected: (point) => selectionController.selectPoint(
                    point,
                    source: LocationSelectionSource.map,
                  ),
                ),
              ),
            ),
          ],
          RouteStatusPanel(
            state: route,
            onRetry: () => ref.read(routeControllerProvider.notifier).retry(),
          ),
          const SizedBox(height: AppSpacing.md),
          if (draft.destination == null) ...[
            Text(
              'Choose your final destination using Search destination above. '
              'Intermediate stops are optional visits along the way; '
              'they do not select your final destination.',
              key: const ValueKey('destination-required-hint'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          AppButton(
            label: selection.isResolving
                ? l10n.resolvingDestination
                : l10n.choosePickup,
            onPressed: draft.destination == null ||
                    selection.isResolving ||
                    selection.hasUncommittedQuery
                ? null
                : () => context.push('/rider/pickup'),
          ),
        ],
      ),
    );
  }
}

class _SelectedLocation extends StatelessWidget {
  const _SelectedLocation({required this.location});

  final RideLocation? location;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outline.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: rideX.routeLive.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.flag_outlined,
              size: 18,
              color: rideX.routeLive,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  location?.label ?? 'No destination selected',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  location?.address ??
                      'Search or tap the map to choose a destination.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickPlaceChip extends StatelessWidget {
  const _QuickPlaceChip({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outline),
        boxShadow: rideX.cardShadows,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: scheme.primary),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
