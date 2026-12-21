import 'package:flutter/material.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/booking_draft.dart';

class SavedRecentPlaces extends StatelessWidget {
  const SavedRecentPlaces({
    super.key,
    required this.locations,
    required this.onPlaceTap,
    required this.onViewAll,
    this.isLoading = false,
    this.hasError = false,
    this.onRetry,
  });

  final List<RideLocation> locations;
  final ValueChanged<RideLocation> onPlaceTap;
  final VoidCallback onViewAll;
  final bool isLoading;
  final bool hasError;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _SectionHeader(
          title: 'Saved places',
          action: 'View all',
          onAction: onViewAll,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (isLoading)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Row(children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: AppSpacing.sm),
                Expanded(child: Text('Loading saved places...')),
              ]),
            ),
          )
        else if (hasError)
          Card(
            child: ListTile(
              title: const Text('Saved places unavailable'),
              subtitle: const Text('Your saved places could not be loaded.'),
              trailing:
                  TextButton(onPressed: onRetry, child: const Text('Retry')),
            ),
          )
        else if (locations.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.bookmark_border_rounded),
              title: Text('No saved places yet'),
              subtitle: Text('Save a destination while planning a ride.'),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final width = (constraints.maxWidth - AppSpacing.sm) / 2;
              return Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final location in locations.take(2))
                    SizedBox(
                      width: width,
                      child: Card(
                        margin: EdgeInsets.zero,
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => onPlaceTap(location),
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.location_on_outlined),
                                const SizedBox(height: AppSpacing.md),
                                Text(
                                  location.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                Text(
                                  location.address,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.action,
    required this.onAction,
  });

  final String title;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        TextButton(onPressed: onAction, child: Text(action)),
      ],
    );
  }
}
