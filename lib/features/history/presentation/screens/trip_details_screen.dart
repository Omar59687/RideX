import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/providers/repositories_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/utils/money_utils.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_empty_view.dart';
import 'package:ridex/core/widgets/app_error_view.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/map_placeholder.dart';
import 'package:ridex/core/widgets/route_timeline.dart';
import 'package:ridex/core/widgets/status_chip.dart';
import 'package:ridex/features/history/presentation/widgets/rider_payment_status_card.dart';

class TripDetailsScreen extends ConsumerStatefulWidget {
  const TripDetailsScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripDetailsScreen> createState() => _TripDetailsScreenState();
}

class _TripDetailsScreenState extends ConsumerState<TripDetailsScreen> {
  late Future<MockTrip?> _trip;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant TripDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tripId != oldWidget.tripId) {
      _load();
    }
  }

  void _load() {
    _trip = ref.read(tripsRepositoryProvider).getTripById(widget.tripId);
  }

  void _retry() {
    setState(_load);
  }

  void _rebook(MockTrip trip) {
    final pickup = trip.booking.pickup;
    final destination = trip.booking.destination;
    if (pickup == null || destination == null) return;
    final booking = ref.read(bookingControllerProvider.notifier);
    booking.setPickup(pickup);
    booking.setDestination(destination);
    if (ref.read(bookingControllerProvider).isRoutingReady) {
      context.go('/rider/vehicle');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppScaffold(
      title: l10n.tripDetailsTitle,
      body: FutureBuilder<MockTrip?>(
        future: _trip,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: CircularProgressIndicator(key: Key('details-loading')),
            );
          }
          if (snapshot.hasError) {
            return AppErrorView(
              title: 'Trip details could not be loaded',
              message: 'Check your connection and try again.',
              onRetry: _retry,
            );
          }
          final trip = snapshot.data;
          if (trip == null) {
            return AppEmptyView(
              title: 'Trip not found',
              message: 'This trip is no longer available in your history.',
              icon: Icons.receipt_long_outlined,
              actionLabel: 'Back to ride history',
              onAction: () => context.go('/history'),
            );
          }
          return _TripDetailsContent(
            trip: trip,
            onRebook: () => _rebook(trip),
            onHelp: () => context.push(
              '/rider/profile-help?tripId=${Uri.encodeComponent(trip.id)}',
            ),
          );
        },
      ),
    );
  }
}

class _TripDetailsContent extends StatefulWidget {
  const _TripDetailsContent({
    required this.trip,
    required this.onRebook,
    required this.onHelp,
  });

  final MockTrip trip;
  final VoidCallback onRebook;
  final VoidCallback onHelp;

  @override
  State<_TripDetailsContent> createState() => _TripDetailsContentState();
}

class _TripDetailsContentState extends State<_TripDetailsContent> {
  bool _showBreakdown = false;

  bool get _cancelled =>
      widget.trip.status == TripStatus.cancelledByRider ||
      widget.trip.status == TripStatus.cancelledByDriver;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;
    final trip = widget.trip;
    final pickup = trip.booking.pickup?.address ?? 'Pickup';
    final destination = trip.booking.destination?.address ?? 'Destination';

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              Text(
                _formatTripDate(trip.occurredAt),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              StatusChip(
                label: _cancelled ? trip.status.label : 'Trip completed',
                tone:
                    _cancelled ? StatusChipTone.error : StatusChipTone.success,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(color: scheme.outline),
              boxShadow: rideX.cardShadows,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.card),
              child: MapPlaceholder(
                height: 184,
                showCars: false,
                semanticLabel: _cancelled
                    ? 'Stylized map of the requested route from $pickup to $destination'
                    : 'Stylized map of the completed route from $pickup to $destination',
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            l10n.yourJourney,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(color: scheme.outline),
              boxShadow: rideX.cardShadows,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RouteTimeline(
                    pickup: RouteTimelineStop(
                      title: pickup,
                      subtitle: 'Pickup',
                    ),
                    stops: [
                      for (final stop in trip.booking.stops)
                        RouteTimelineStop(
                          title: stop.address,
                          subtitle: stop.label,
                        ),
                    ],
                    destination: RouteTimelineStop(
                      title: destination,
                      subtitle:
                          _cancelled ? 'Requested destination' : 'Drop-off',
                    ),
                  ),
                  const Divider(height: AppSpacing.xl),
                  Row(
                    children: [
                      Expanded(
                        child: _MetricCell(
                          label: l10n.rideTypeLabel,
                          value: trip.booking.vehicleType?.name ?? 'Standard',
                        ),
                      ),
                      Expanded(
                        child: _MetricCell(
                          label: 'Trip fare',
                          value: formatMoney(trip.finalFare),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (!_cancelled) ...[
            const _SectionTitle('Driver & vehicle'),
            const SizedBox(height: AppSpacing.sm),
            _HistoricalDriverCard(trip: trip),
            const SizedBox(height: AppSpacing.lg),
            const _SectionTitle('Payment'),
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(AppRadii.card),
                border: Border.all(color: scheme.outline),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.payments_outlined,
                      color: rideX.routeLive,
                    ),
                    title: Text(l10n.cashPaymentLabel),
                    subtitle: Text(l10n.finalFare),
                    trailing: Text(
                      formatMoney(trip.finalFare),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  InkWell(
                    key: const ValueKey('trip-details-breakdown-toggle'),
                    onTap: () =>
                        setState(() => _showBreakdown = !_showBreakdown),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        0,
                        AppSpacing.md,
                        AppSpacing.md,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n.viewFareBreakdown,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: scheme.primary,
                              ),
                            ),
                          ),
                          Icon(
                            _showBreakdown
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            color: scheme.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showBreakdown)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        0,
                        AppSpacing.md,
                        AppSpacing.md,
                      ),
                      child: Column(
                        children: [
                          const Divider(height: AppSpacing.md),
                          _SummaryLine(
                            label: l10n.finalFare,
                            value: formatMoney(trip.finalFare),
                            emphasized: true,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            const RiderPaymentStatusCard(
              readState: RiderPaymentUnavailable(),
            ),
          ] else ...[
            const _SectionTitle('Cancellation summary'),
            const SizedBox(height: AppSpacing.sm),
            _CancelledFareCard(trip: trip),
          ],
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            key: const Key('rebook-route'),
            label: 'Book this route again',
            icon: Icons.refresh_rounded,
            onPressed:
                trip.booking.pickup != null && trip.booking.destination != null
                    ? widget.onRebook
                    : null,
          ),
          const SizedBox(height: AppSpacing.sm),
          Center(
            child: TextButton(
              key: const ValueKey('trip-details-get-help'),
              onPressed: widget.onHelp,
              child: Text(l10n.getHelpWithTrip),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _HistoricalDriverCard extends StatelessWidget {
  const _HistoricalDriverCard({required this.trip});

  final MockTrip trip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rideX = context.rideXTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: const Icon(Icons.person_rounded),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(trip.driver.name, style: theme.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    '${trip.driver.vehicleName} | ${trip.driver.plate}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.star_rounded, size: 18, color: rideX.warning),
            const SizedBox(width: AppSpacing.xxs),
            Text('${trip.driver.rating}', style: theme.textTheme.labelLarge),
          ],
        ),
      ),
    );
  }
}

class _CancelledFareCard extends StatelessWidget {
  const _CancelledFareCard({required this.trip});

  final MockTrip trip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SummaryLine(
              label: 'Trip fare (not charged)',
              value: formatMoney(trip.finalFare),
              emphasized: true,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'No driver, payment, or cancellation fee is recorded for this request.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final style = emphasized
        ? Theme.of(context).textTheme.titleMedium
        : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: AppSpacing.sm),
          Text(value, style: style),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
    );
  }
}

String _formatTripDate(DateTime? date) {
  if (date == null) return 'Date unavailable';
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}
