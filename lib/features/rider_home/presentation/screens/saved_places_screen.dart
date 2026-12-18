import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/providers/place_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';

class SavedPlacesScreen extends ConsumerStatefulWidget {
  const SavedPlacesScreen({super.key});

  @override
  ConsumerState<SavedPlacesScreen> createState() => _SavedPlacesScreenState();
}

class _SavedPlacesScreenState extends ConsumerState<SavedPlacesScreen> {
  late final List<_SavedPlaceItem> _places;

  @override
  void initState() {
    super.initState();
    _places = [
      _SavedPlaceItem(
        id: 'home',
        icon: Icons.home_outlined,
        title: 'Home',
        location: MockData.locations[0],
      ),
      _SavedPlaceItem(
        id: 'work',
        icon: Icons.work_outline_rounded,
        title: 'Work',
        location: MockData.locations[1],
      ),
      _SavedPlaceItem(
        id: 'airport',
        icon: Icons.flight_outlined,
        title: MockData.locations[2].label,
        location: MockData.locations[2],
      ),
      if (MockData.locations.length > 3)
        _SavedPlaceItem(
          id: 'place-3',
          icon: Icons.school_outlined,
          title: MockData.locations[3].label,
          location: MockData.locations[3],
        ),
    ];
  }

  void _rideHere(RideLocation location) {
    ref.invalidate(placeSelectionControllerProvider);
    ref.invalidate(bookingControllerProvider);
    ref.read(bookingControllerProvider.notifier).setDestination(location);
    context.push('/rider/pickup');
  }

  void _showAddPlaceNotice() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Saved places backend sync is not connected yet. Choose any destination from Plan your ride.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;

    return AppScaffold(
      title: l10n.savedPlacesTitle,
      maxContentWidth: 640,
      bottomNavigationBar: const RideXBottomNavigation(currentIndex: 0),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.savedPlacesSubtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              itemCount: _places.length,
              separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.md),
              itemBuilder: (context, index) {
                final item = _places[index];
                return DecoratedBox(
                  key: ValueKey('saved-place-${item.id}'),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    border: Border.all(color: scheme.outline),
                    boxShadow: rideX.cardShadows,
                  ),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadii.card),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _rideHere(item.location),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: scheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(
                                    item.icon,
                                    color: scheme.primary,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        item.location.address,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.more_horiz_rounded,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Row(
                              children: [
                                Text(
                                  l10n.rideHere,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: scheme.primary,
                                  ),
                                ),
                                const Spacer(),
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 18,
                                  color: scheme.primary,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: AppButton(
              key: const ValueKey('saved-places-add-button'),
              label: l10n.addAPlace,
              icon: Icons.add_rounded,
              onPressed: _showAddPlaceNotice,
            ),
          ),
        ],
      ),
    );
  }
}

class _SavedPlaceItem {
  const _SavedPlaceItem({
    required this.id,
    required this.icon,
    required this.title,
    required this.location,
  });

  final String id;
  final IconData icon;
  final String title;
  final RideLocation location;
}
