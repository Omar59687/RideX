import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/utils/money_utils.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/driver_info_card.dart';
import 'package:ridex/core/widgets/fare_summary_card.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/core/widgets/route_timeline.dart';

class TripCompletionScreen extends ConsumerWidget {
  const TripCompletionScreen({super.key, required this.isDriverView});

  final bool isDriverView;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(activeTripControllerProvider);
    if (!isDriverView && trip == null) {
      return AppScaffold(
        title: 'Trip completed',
        body: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('Trip details are unavailable.'),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Return home',
              onPressed: () => context.go('/rider/home'),
            ),
          ],
        ),
      );
    }

    return AppScaffold(
      title: 'Trip completed',
      body: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: AppSpacing.md),
            if (!isDriverView) ...[
              const RideXHeritageWordmark(fontSize: 22),
              const SizedBox(height: AppSpacing.lg),
            ],
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2.5,
                ),
                boxShadow: context.rideXTheme.floatingShadows,
              ),
              child: CircleAvatar(
                radius: 40,
                backgroundColor:
                    Theme.of(context).colorScheme.primaryContainer,
                foregroundColor: Theme.of(context).colorScheme.primary,
                child: const Icon(Icons.check_rounded, size: 40),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
                isDriverView
                    ? 'Ride finished successfully'
                    : 'Thanks for riding with RideX',
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.sm),
            Text(
              formatMoney(isDriverView ? 1.99 : trip!.finalFare),
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            if (!isDriverView) ...[
              const SizedBox(height: AppSpacing.lg),
              FareSummaryCard(
                total: trip!.finalFare,
                title: 'Final fare',
                note: 'Payment: Cash',
              ),
              const SizedBox(height: AppSpacing.md),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(AppRadii.card),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  boxShadow: context.rideXTheme.cardShadows,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: RouteTimeline(
                    pickup: RouteTimelineStop(
                      title: trip.booking.pickup?.address ?? 'Pickup',
                    ),
                    destination: RouteTimelineStop(
                      title: trip.booking.destination?.address ?? 'Destination',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              DriverInfoCard(driver: trip.driver),
            ],
            const SizedBox(height: AppSpacing.xl),
            AppButton(
              label: isDriverView ? 'Open trip history' : 'Rate driver',
              onPressed: () =>
                  context.go(isDriverView ? '/history' : '/rider/rating'),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
        ),
      ),
    );
  }
}
