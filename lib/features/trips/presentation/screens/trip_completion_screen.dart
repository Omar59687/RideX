import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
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
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

class TripCompletionScreen extends ConsumerWidget {
  const TripCompletionScreen({super.key, required this.isDriverView});

  final bool isDriverView;

  static final _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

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

    if (isDriverView) {
      return AppScaffold(
        title: 'Trip completed',
        body: SingleChildScrollView(
          child: Column(
            children: [
              const SizedBox(height: AppSpacing.md),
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
                'Ride finished successfully',
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                formatMoney(1.99),
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: AppSpacing.xl),
              AppButton(
                label: 'Open trip history',
                onPressed: () => context.go('/history'),
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
          ),
        ),
      );
    }

    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final completedTrip = trip!;

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            children: [
              const RideXHeritageWordmark(fontSize: 24),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.iris, width: 2.5),
                  boxShadow: [
                    BoxShadow(
                      color: palette.iris.withValues(alpha: 0.16),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: CircleAvatar(
                  radius: 38,
                  backgroundColor: palette.soft,
                  foregroundColor: palette.iris,
                  child: const Icon(Icons.check_rounded, size: 38),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isArabic
                    ? 'شكراً لاستخدامك RideX'
                    : 'Thanks for riding with RideX',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: palette.ink,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                formatMoney(completedTrip.finalFare),
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: palette.iris,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 18),
              FareSummaryCard(
                total: completedTrip.finalFare,
                title: isArabic ? 'الأجرة النهائية' : 'Final fare',
                note: 'Payment: Cash',
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: palette.line),
                ),
                child: RouteTimeline(
                  pickup: RouteTimelineStop(
                    title: completedTrip.booking.pickup?.address ?? 'Pickup',
                  ),
                  destination: RouteTimelineStop(
                    title: completedTrip.booking.destination?.address ??
                        'Destination',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              DriverInfoCard(driver: completedTrip.driver),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () {
                    final tripId = completedTrip.id.trim();
                    if (_uuidPattern.hasMatch(tripId)) {
                      context.go('/rider/rating/$tripId');
                    } else {
                      context.go('/rider/rating');
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: HeritageHomePalette.light.iris,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  child: Text(
                    isArabic ? 'تقييم السائق' : 'Rate driver',
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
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
