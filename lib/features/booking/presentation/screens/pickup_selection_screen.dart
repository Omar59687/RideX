import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/models/route_models.dart';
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

class PickupSelectionScreen extends ConsumerStatefulWidget {
  const PickupSelectionScreen({super.key});

  @override
  ConsumerState<PickupSelectionScreen> createState() =>
      _PickupSelectionScreenState();
}

class _PickupSelectionScreenState extends ConsumerState<PickupSelectionScreen> {
  final _search = TextEditingController();
  late final AppLifecycleListener _lifecycleListener;
  bool _sheetExpanded = true;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(onResume: () {
      if (!mounted) return;
      ref.read(currentLocationControllerProvider.notifier).refresh();
    });
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const endpoint = LocationEndpoint.pickup;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;
    final selection = ref.watch(placeSelectionControllerProvider(endpoint));
    final selectionController =
        ref.read(placeSelectionControllerProvider(endpoint).notifier);
    final draft = ref.watch(bookingControllerProvider);
    final route = ref.watch(routeControllerProvider);
    final current = ref.watch(currentLocationControllerProvider);
    final validationMessage = switch (draft.locationValidation) {
      BookingLocationValidation.sameLocation =>
        'Pickup and destination must be different locations.',
      BookingLocationValidation.missingDestination =>
        'Choose a destination before continuing.',
      _ => null,
    };

    return AppScaffold(
      title: l10n.choosePickup,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    border: Border.all(color: scheme.outline),
                    boxShadow: rideX.cardShadows,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    child: SizedBox(
                      height: 170,
                      child: RideLocationSelectionMap(
                        activeEndpoint: endpoint,
                        pickup: draft.pickup,
                        destination: draft.destination,
                        currentLocation: current.point,
                        routeGeometry:
                            route.resultFor(draft)?.geometry ?? const [],
                        onPointSelected: (point) =>
                            selectionController.selectPoint(
                          point,
                          source: LocationSelectionSource.map,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(AppRadii.sheet),
                    border: Border.all(color: scheme.outline),
                    boxShadow: rideX.sheetShadows,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: InkWell(
                            key: const ValueKey('pickup-sheet-toggle'),
                            onTap: () => setState(
                              () => _sheetExpanded = !_sheetExpanded,
                            ),
                            borderRadius: BorderRadius.circular(999),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 4,
                              ),
                              child: Container(
                                width: 40,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: scheme.outline,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          l10n.pickupLocation,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: rideX.pickup.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.location_on_rounded,
                                color: rideX.pickup,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    draft.pickup?.label ?? 'No pickup selected',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    draft.pickup?.address ??
                                        'Use GPS, search, or tap the map to choose pickup.',
                                    maxLines: 2,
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
                        if (draft.pickup?.providerName == 'google') ...[
                          const SizedBox(height: AppSpacing.xs),
                          const Align(
                            alignment: Alignment.centerRight,
                            child: GoogleMapsAttribution(),
                          ),
                        ],
                        if (_sheetExpanded) ...[
                          const SizedBox(height: AppSpacing.sm),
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
                          const SizedBox(height: AppSpacing.sm),
                          _CurrentLocationAction(
                            state: current,
                            onUse: current.point == null
                                ? null
                                : () => selectionController.selectPoint(
                                      current.point!,
                                      source: LocationSelectionSource.gps,
                                    ),
                            onRequest: () => ref
                                .read(
                                    currentLocationControllerProvider.notifier)
                                .requestPermission(),
                            onOpenAppSettings: () => ref
                                .read(
                                    currentLocationControllerProvider.notifier)
                                .openAppSettings(),
                            onOpenLocationSettings: () => ref
                                .read(
                                    currentLocationControllerProvider.notifier)
                                .openLocationSettings(),
                            onRetry: () => ref
                                .read(
                                    currentLocationControllerProvider.notifier)
                                .refresh(),
                          ),
                        ],
                        RouteStatusPanel(
                          state: route,
                          onRetry: () =>
                              ref.read(routeControllerProvider.notifier).retry(),
                        ),
                        if (validationMessage != null) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            validationMessage,
                            key: const ValueKey('booking-location-validation'),
                            style: TextStyle(color: scheme.error),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(
              top: AppSpacing.xs,
              bottom: AppSpacing.sm,
            ),
            child: AppButton(
              label: selection.isResolving
                  ? l10n.resolvingPickup
                  : route.status == RouteStatus.loading
                      ? l10n.calculatingRoute
                      : l10n.confirmPickupPoint,
              onPressed: !draft.isRoutingReady ||
                      !route.isReadyFor(draft) ||
                      selection.isResolving ||
                      selection.hasUncommittedQuery
                  ? null
                  : () => context.push('/rider/vehicle'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrentLocationAction extends StatelessWidget {
  const _CurrentLocationAction({
    required this.state,
    required this.onUse,
    required this.onRequest,
    required this.onOpenAppSettings,
    required this.onOpenLocationSettings,
    required this.onRetry,
  });

  final CurrentLocationState state;
  final VoidCallback? onUse;
  final VoidCallback onRequest;
  final VoidCallback onOpenAppSettings;
  final VoidCallback onOpenLocationSettings;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final isBusy = state.status == CurrentLocationStatus.checking ||
        state.status == CurrentLocationStatus.requestingPermission ||
        state.status == CurrentLocationStatus.loading;
    if (isBusy) {
      return const Row(
        children: [
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: AppSpacing.sm),
          Expanded(child: Text('Checking current location...')),
        ],
      );
    }
    if (state.point != null) {
      final current = state.status == CurrentLocationStatus.available;
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          key: const ValueKey('use-current-location'),
          onPressed: onUse,
          icon: const Icon(Icons.my_location_rounded),
          label: Text(
            current ? 'Use current GPS location' : 'Use last known location',
          ),
        ),
      );
    }
    final (message, action, actionLabel) = switch (state.status) {
      CurrentLocationStatus.serviceDisabled => (
          'Location services are disabled. Search still works.',
          onOpenLocationSettings,
          'Location settings',
        ),
      _ when state.permission == LocationPermissionStatus.permanentlyDenied => (
          'Location permission is blocked. Search still works.',
          onOpenAppSettings,
          'App settings',
        ),
      CurrentLocationStatus.unavailable => (
          state.failure == LocationFailure.locationNotFound
              ? 'Current location not found. Search or select manually.'
              : 'GPS is unavailable. Search or select manually.',
          onRetry,
          'Try again',
        ),
      _ => (
          'GPS unavailable? Search or select manually.',
          onRequest,
          'Allow location',
        ),
    };
    return Row(
      children: [
        Expanded(child: Text(message)),
        TextButton(onPressed: action, child: Text(actionLabel)),
      ],
    );
  }
}
