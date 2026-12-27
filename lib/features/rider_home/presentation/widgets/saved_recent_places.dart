import 'package:flutter/material.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

class SavedRecentPlaces extends StatelessWidget {
  const SavedRecentPlaces({
    super.key,
    required this.locations,
    required this.onPlaceTap,
    required this.onViewAll,
    this.savedPlaces,
    this.extraSavedPlaces = const [],
    this.showAddShortcuts = false,
    this.onAddSavedPlace,
  });

  final List<RideLocation> locations;
  final List<RideLocation?>? savedPlaces;
  final List<SavedPlace> extraSavedPlaces;
  final bool showAddShortcuts;
  final ValueChanged<RideLocation> onPlaceTap;
  final VoidCallback onViewAll;
  final VoidCallback? onAddSavedPlace;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final places = (savedPlaces ?? locations).take(2).toList();
    final recent = locations.take(2).toList();

    final sectionHeadingStyle = theme.textTheme.titleMedium?.copyWith(
      fontSize: 16.5,
      fontWeight: FontWeight.w800,
      height: 1.25,
      letterSpacing: isArabic ? 0 : -0.5,
      color: palette.ink,
    );

    final homePlace = places.isNotEmpty ? places[0] : null;
    final workPlace = places.length > 1 ? places[1] : null;
    final showHomeSlot = homePlace != null || showAddShortcuts;
    final showWorkSlot = workPlace != null || showAddShortcuts;
    final hasAnySavedSection =
        showHomeSlot || showWorkSlot || extraSavedPlaces.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasAnySavedSection) ...[
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Text(
              l10n.yourPlaces,
              style: sectionHeadingStyle,
            ),
          ),
          if (showHomeSlot || showWorkSlot)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showHomeSlot)
                  Expanded(
                    child: homePlace != null
                        ? _SavedPlaceTile(
                            key: const ValueKey('rider-home-place-home'),
                            icon: Icons.home_outlined,
                            title: l10n.placeHome,
                            subtitle:
                                localizedLocationAddress(homePlace, locale),
                            onTap: () => onPlaceTap(homePlace),
                            palette: palette,
                          )
                        : _AddSavedPlaceTile(
                            key: const ValueKey('rider-home-add-home'),
                            icon: Icons.home_outlined,
                            title: isArabic ? '+ إضافة المنزل' : '+ Add Home',
                            subtitle: isArabic ? 'حفظ العنوان' : 'Save address',
                            onTap: onAddSavedPlace ?? onViewAll,
                            palette: palette,
                          ),
                  ),
                if (showHomeSlot && showWorkSlot) const SizedBox(width: 11),
                if (showWorkSlot)
                  Expanded(
                    child: workPlace != null
                        ? _SavedPlaceTile(
                            key: const ValueKey('rider-home-place-work'),
                            icon: Icons.work_outline_rounded,
                            title: l10n.placeWork,
                            subtitle:
                                localizedLocationAddress(workPlace, locale),
                            onTap: () => onPlaceTap(workPlace),
                            palette: palette,
                          )
                        : _AddSavedPlaceTile(
                            key: const ValueKey('rider-home-add-work'),
                            icon: Icons.work_outline_rounded,
                            title: isArabic ? '+ إضافة العمل' : '+ Add Work',
                            subtitle: isArabic ? 'حفظ العنوان' : 'Save address',
                            onTap: onAddSavedPlace ?? onViewAll,
                            palette: palette,
                          ),
                  ),
              ],
            ),
          if (extraSavedPlaces.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final saved in extraSavedPlaces)
                  _ExtraSavedPlaceChip(
                    key: ValueKey('rider-home-place-${saved.id}'),
                    place: saved,
                    palette: palette,
                    onTap: () => onPlaceTap(saved.location),
                  ),
              ],
            ),
          ],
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

class _AddSavedPlaceTile extends StatelessWidget {
  const _AddSavedPlaceTile({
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
        side: BorderSide(color: palette.iris.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 92),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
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
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    color: palette.iris,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    height: 1.3,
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

class _ExtraSavedPlaceChip extends StatelessWidget {
  const _ExtraSavedPlaceChip({
    super.key,
    required this.place,
    required this.palette,
    required this.onTap,
  });

  final SavedPlace place;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  IconData _iconFor(SavedPlaceKind kind) => switch (kind) {
        SavedPlaceKind.home => Icons.home_outlined,
        SavedPlaceKind.work => Icons.work_outline_rounded,
        SavedPlaceKind.shoppingBag => Icons.shopping_bag_outlined,
        SavedPlaceKind.gradCap => Icons.school_outlined,
        SavedPlaceKind.bookmark => Icons.bookmark_outline_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_iconFor(place.kind), size: 16, color: palette.iris),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  place.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
              ),
            ],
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
