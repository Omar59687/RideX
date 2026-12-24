import 'package:flutter/material.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

class SavedRecentPlaces extends StatelessWidget {
  const SavedRecentPlaces({
    super.key,
    required this.locations,
    required this.onPlaceTap,
    required this.onViewAll,
    this.savedPlaces,
    this.isLoading = false,
    this.hasError = false,
    this.onRetry,
  });

  final List<RideLocation> locations;
  final List<RideLocation?>? savedPlaces;
  final ValueChanged<RideLocation> onPlaceTap;
  final VoidCallback onViewAll;
  final bool isLoading;
  final bool hasError;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final places = (savedPlaces ?? locations).take(2).toList();
    final recent = locations
        .where(
          (location) => !places.any(
            (place) =>
                place != null &&
                place.point.latitude == location.point.latitude &&
                place.point.longitude == location.point.longitude &&
                place.address == location.address,
          ),
        )
        .take(2)
        .toList();

    final sectionHeadingStyle = theme.textTheme.titleMedium?.copyWith(
      fontSize: 16.5,
      fontWeight: FontWeight.w800,
      height: 1.25,
      letterSpacing: isArabic ? 0 : -0.5,
      color: palette.ink,
    );

    final hasSavedPlaces = places.any((place) => place != null);

    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              Text('Loading saved places...')
            ],
          ),
        ),
      );
    }
    if (hasError) {
      return Center(
        child: TextButton(onPressed: onRetry, child: const Text('Retry')),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!hasSavedPlaces && recent.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'No saved places yet',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: palette.secondary),
                ),
                TextButton(
                  key: const ValueKey('rider-home-see-all'),
                  onPressed: onViewAll,
                  child: Text(l10n.viewAll),
                ),
              ],
            ),
          ),
        if (hasSavedPlaces) ...[
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Text(
              l10n.yourPlaces,
              style: sectionHeadingStyle,
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < places.length; i++)
                if (places[i] case final place?) ...[
                  if (i > 0 && places.first != null) const SizedBox(width: 11),
                  Expanded(
                    child: _SavedPlaceTile(
                      key: ValueKey(
                        i == 0
                            ? 'rider-home-place-home'
                            : 'rider-home-place-work',
                      ),
                      icon: i == 0
                          ? Icons.home_outlined
                          : Icons.work_outline_rounded,
                      title: i == 0 ? l10n.placeHome : l10n.placeWork,
                      subtitle: localizedLocationAddress(place, locale),
                      onTap: () => onPlaceTap(place),
                      palette: palette,
                    ),
                  ),
                ],
            ],
          ),
        ],
        if (recent.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                children: [
                  Text(
                    l10n.recentDestinations,
                    style: sectionHeadingStyle,
                  ),
                  InkWell(
                    key: const ValueKey('rider-home-see-all'),
                    onTap: onViewAll,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 2, vertical: 6),
                      child: Text(
                        l10n.viewAll,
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
              ),
            ),
          ),
        for (final location in recent)
          _RecentDestinationRow(
            title: localizedLocationLabel(location, locale),
            subtitle: localizedLocationAddress(location, locale),
            palette: palette,
            onTap: () => onPlaceTap(location),
          ),
      ],
    );
  }
}

class _SavedPlaceTile extends StatelessWidget {
  const _SavedPlaceTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.palette,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 98),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: palette.soft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: palette.iris),
                ),
                const SizedBox(height: 9),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    height: 1.35,
                    color: palette.secondary,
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

class _RecentDestinationRow extends StatelessWidget {
  const _RecentDestinationRow({
    required this.title,
    required this.subtitle,
    required this.palette,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: palette.line),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 9),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: palette.chipBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.access_time_rounded,
                      size: 19,
                      color: palette.chipInk,
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                            letterSpacing: 0,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            height: 1.35,
                            color: palette.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 17,
                    color: palette.secondary.withValues(alpha: 0.72),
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
