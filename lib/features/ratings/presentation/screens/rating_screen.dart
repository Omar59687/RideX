import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/utils/money_utils.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/driver_info_card.dart';
import 'package:ridex/core/widgets/rating_selector.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';

class RatingScreen extends ConsumerStatefulWidget {
  const RatingScreen({super.key});

  @override
  ConsumerState<RatingScreen> createState() => _RatingScreenState();
}

class _RatingScreenState extends ConsumerState<RatingScreen> {
  int rating = 4;
  final Set<String> _selectedTags = {};

  void _toggleTag(String id) {
    setState(() {
      if (!_selectedTags.remove(id)) {
        _selectedTags.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;
    final trip = ref.watch(activeTripControllerProvider);

    if (trip == null) {
      return AppScaffold(
        title: 'Rate your trip',
        body: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('Driver details are unavailable for this session.'),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Return home',
              onPressed: () => context.go('/rider/home'),
            ),
          ],
        ),
      );
    }

    final tags = [
      (id: 'professional', icon: Icons.thumb_up_outlined, label: l10n.tagProfessional),
      (id: 'on_time', icon: Icons.schedule_rounded, label: l10n.tagOnTime),
      (id: 'clean_car', icon: Icons.auto_awesome_outlined, label: l10n.tagCleanCar),
      (id: 'friendly', icon: Icons.groups_outlined, label: l10n.tagFriendly),
    ];

    return AppScaffold(
      title: 'Rate your trip',
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        child: Column(
          children: [
            const SizedBox(height: AppSpacing.sm),
            const RideXHeritageWordmark(fontSize: 22),
            const SizedBox(height: AppSpacing.lg),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: scheme.primary, width: 2.5),
                boxShadow: rideX.floatingShadows,
              ),
              child: CircleAvatar(
                radius: 40,
                backgroundColor: scheme.primaryContainer,
                foregroundColor: scheme.onPrimaryContainer,
                child: const Icon(Icons.person_rounded, size: 40),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'How was ${trip.driver.name}?',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.md),
            RatingSelector(
              rating: rating,
              label: 'Session rating for ${trip.driver.name}',
              onChanged: (value) => setState(() => rating = value),
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.center,
              children: [
                for (final tag in tags)
                  FilterChip(
                    selected: _selectedTags.contains(tag.id),
                    onSelected: (_) => _toggleTag(tag.id),
                    avatar: Icon(
                      tag.icon,
                      size: 16,
                      color: _selectedTags.contains(tag.id)
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                    label: Text(tag.label),
                    showCheckmark: false,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(AppRadii.card),
                border: Border.all(color: scheme.outline),
                boxShadow: rideX.cardShadows,
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: rideX.routeLive.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.payments_outlined,
                        color: rideX.routeLive,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.paymentLabel,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            l10n.cashToDriver,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          l10n.finalFare,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          formatMoney(trip.finalFare),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(AppRadii.card),
                border: Border.all(color: scheme.outline),
              ),
              child: ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: Text(l10n.viewTripReceipt),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push('/history/${trip.id}'),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            DriverInfoCard(driver: trip.driver),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Demo only: this rating stays in this session and is not saved.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Submit demo rating',
              onPressed: () => context.go('/history'),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: 'Skip and return home',
              variant: AppButtonVariant.text,
              onPressed: () => context.go('/rider/home'),
            ),
          ],
        ),
      ),
    );
  }
}
