import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/place_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/core/widgets/route_status_panel.dart';
import 'package:ridex/core/widgets/google_maps_attribution.dart';
import 'package:ridex/features/booking/presentation/widgets/location_search_panel.dart';
import 'package:ridex/features/booking/presentation/widgets/stops_section.dart';
import 'package:ridex/features/rider_home/data/saved_places_store.dart';

class DestinationSelectionScreen extends ConsumerStatefulWidget {
  const DestinationSelectionScreen({super.key});

  @override
  ConsumerState<DestinationSelectionScreen> createState() =>
      _DestinationSelectionScreenState();
}

class _DestinationSelectionScreenState
    extends ConsumerState<DestinationSelectionScreen> {
  final _search = TextEditingController();
  var _savingPlace = false;

  Future<void> _toggleSavedPlace(
    String riderId,
    RideLocation place,
    bool alreadySaved,
  ) async {
    if (_savingPlace) return;
    setState(() => _savingPlace = true);
    try {
      final store = ref.read(savedPlacesStoreProvider);
      if (alreadySaved) {
        await store.remove(riderId, place);
      } else {
        await store.save(riderId, place);
      }
      if (!mounted) return;
      ref.invalidate(savedPlacesProvider(riderId));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(alreadySaved ? 'Saved place removed.' : 'Place saved.'),
        ),
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Saved place could not be updated. Retry.')),
      );
    } finally {
      if (mounted) setState(() => _savingPlace = false);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const endpoint = LocationEndpoint.destination;
    final selection = ref.watch(placeSelectionControllerProvider(endpoint));
    final selectionController =
        ref.read(placeSelectionControllerProvider(endpoint).notifier);
    final draft = ref.watch(bookingControllerProvider);
    final route = ref.watch(routeControllerProvider);
    final current = ref.watch(currentLocationControllerProvider).point;
    final riderId = ref.watch(sessionControllerProvider).user?.id ?? '';
    final savedPlaces = ref.watch(savedPlacesProvider(riderId));
    final selectedDestination = draft.destination;
    final destinationIsSaved = selectedDestination != null &&
        (savedPlaces.valueOrNull ?? const []).any((place) =>
            place.providerPlaceReference != null &&
                place.providerPlaceReference ==
                    selectedDestination.providerPlaceReference ||
            place.providerPlaceReference == null &&
                place.point == selectedDestination.point);
    return AppScaffold(
      title: 'Choose destination',
      body: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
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
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Or place the destination pin',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          RideLocationSelectionMap(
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
          RouteStatusPanel(
            state: route,
            onRetry: () => ref.read(routeControllerProvider.notifier).retry(),
          ),
          const SizedBox(height: AppSpacing.md),
          _SelectedLocation(location: draft.destination),
          if (selectedDestination != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('save-selected-destination'),
                onPressed: _savingPlace || savedPlaces.isLoading
                    ? null
                    : savedPlaces.hasError
                        ? () => ref.invalidate(savedPlacesProvider(riderId))
                        : () => _toggleSavedPlace(
                              riderId,
                              selectedDestination,
                              destinationIsSaved,
                            ),
                icon: Icon(destinationIsSaved
                    ? Icons.bookmark_added_outlined
                    : Icons.bookmark_add_outlined),
                label: Text(savedPlaces.hasError
                    ? 'Retry saved places'
                    : _savingPlace
                        ? 'Saving place...'
                        : destinationIsSaved
                            ? 'Remove saved place'
                            : 'Save this place'),
              ),
            ),
          ],
          if (draft.destination?.providerName == 'google') ...[
            const SizedBox(height: AppSpacing.xs),
            const Align(
              alignment: Alignment.centerRight,
              child: GoogleMapsAttribution(),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          const StopsSection(),
          const SizedBox(height: AppSpacing.md),
          if (draft.destination == null) ...[
            const Text(
              'Choose your final destination using Search destination above. '
              'Intermediate stops are optional visits along the way; '
              'they do not select your final destination.',
              key: ValueKey('destination-required-hint'),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          AppButton(
            label: selection.isResolving
                ? 'Resolving destination...'
                : 'Choose pickup',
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
    return Card(
      child: ListTile(
        leading: const Icon(Icons.flag_outlined),
        title: Text(location?.label ?? 'No destination selected'),
        subtitle: Text(
          location?.address ?? 'Search or tap the map to choose a destination.',
        ),
      ),
    );
  }
}
