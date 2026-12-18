import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/utils/money_utils.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/coming_soon_dialog.dart';
import 'package:ridex/core/widgets/google_maps_attribution.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/core/widgets/route_status_panel.dart';
import 'package:ridex/core/widgets/route_timeline.dart';
import 'package:ridex/core/widgets/vehicle_type_card.dart';
import 'package:ridex/features/booking/presentation/providers/rider_payment_selection_provider.dart';

class VehicleTypeSelectionScreen extends ConsumerStatefulWidget {
  const VehicleTypeSelectionScreen({super.key});

  @override
  ConsumerState<VehicleTypeSelectionScreen> createState() =>
      _VehicleTypeSelectionScreenState();
}

class _VehicleTypeSelectionScreenState
    extends ConsumerState<VehicleTypeSelectionScreen> {
  bool _mapExpanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;
    final draft = ref.watch(bookingControllerProvider);
    final route = ref.watch(routeControllerProvider);
    final current =
        _mapExpanded ? ref.watch(currentLocationControllerProvider).point : null;
    final routeResult = route.resultFor(draft);
    final vehicle = draft.vehicleType;
    // P6-05: feature-local method selection. Defaults to cash; Card is
    // selectable as a method only. The fare screen derives from this state
    // instead of an unrelated hardcoded display value, and a selection change
    // re-quotes through the normal draft-update path.
    final paymentSelection = ref.watch(riderPaymentSelectionProvider);

    return AppScaffold(
      title: l10n.chooseYourRide,
      body: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        children: [
          if (_mapExpanded) ...[
            Container(
              height: 200,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadii.card),
                border: Border.all(color: scheme.outline),
                boxShadow: rideX.cardShadows,
              ),
              clipBehavior: Clip.antiAlias,
              child: RideLocationSelectionMap(
                activeEndpoint: LocationEndpoint.destination,
                pickup: draft.pickup,
                destination: draft.destination,
                currentLocation: current,
                routeGeometry: routeResult?.geometry ?? const [],
                onPointSelected: (_) {},
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(color: scheme.outline),
              boxShadow: rideX.cardShadows,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: RouteTimeline(
                          compact: true,
                          pickup: RouteTimelineStop(
                            title:
                                draft.pickup?.address ?? 'Pickup not selected',
                          ),
                          destination: RouteTimelineStop(
                            title: draft.destination?.address ??
                                'Destination not selected',
                          ),
                          stops: [
                            for (final stop in draft.stops)
                              RouteTimelineStop(
                                title: stop.address,
                                subtitle: stop.label,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (routeResult != null) ...[
                            Text(
                              '${(routeResult.distanceMeters / 1000).toStringAsFixed(1)} km',
                              style: theme.textTheme.labelLarge,
                            ),
                            Text(
                              '~ ${(routeResult.durationSeconds / 60).ceil()} min',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () =>
                                    context.go('/rider/destination'),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(44, 30),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(l10n.change),
                              ),
                              IconButton(
                                key: const ValueKey('vehicle-map-toggle'),
                                tooltip: _mapExpanded
                                    ? l10n.collapseMap
                                    : l10n.expandMap,
                                onPressed: () => setState(
                                  () => _mapExpanded = !_mapExpanded,
                                ),
                                icon: Icon(
                                  _mapExpanded
                                      ? Icons.map_rounded
                                      : Icons.map_outlined,
                                  size: 20,
                                  color: scheme.primary,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (draft.pickup?.providerName == 'google' ||
              draft.destination?.providerName == 'google')
            const Align(
              alignment: Alignment.centerRight,
              child: GoogleMapsAttribution(),
            ),
          const SizedBox(height: AppSpacing.sm),
          RouteStatusPanel(
            state: route,
            onRetry: () => ref.read(routeControllerProvider.notifier).retry(),
          ),
          const SizedBox(height: AppSpacing.md),
          for (final option in MockData.vehicleTypes) ...[
            VehicleTypeCard(
              key: ValueKey('vehicle-${option.id}'),
              vehicle: option,
              selected: vehicle?.id == option.id,
              onTap: () => ref
                  .read(bookingControllerProvider.notifier)
                  .setVehicleType(option),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  key: const ValueKey('cash-payment-option'),
                  selected: paymentSelection == PaymentMethod.cash,
                  label: paymentSelection == PaymentMethod.cash
                      ? 'Cash, selected payment method'
                      : 'Cash',
                  child: _OptionButton(
                    icon: Icons.payments_outlined,
                    label: l10n.cashLabel,
                    selected: paymentSelection == PaymentMethod.cash,
                    supporting: paymentSelection == PaymentMethod.cash
                        ? 'Selected'
                        : null,
                    onTap: () => ref
                        .read(riderPaymentSelectionProvider.notifier)
                        .selectCash(),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Semantics(
                  key: const ValueKey('card-payment-option'),
                  selected: paymentSelection == PaymentMethod.card,
                  label: paymentSelection == PaymentMethod.card
                      ? 'Card, selected payment method'
                      : 'Card',
                  child: _OptionButton(
                    icon: Icons.credit_card_rounded,
                    label: l10n.cardLabel,
                    selected: paymentSelection == PaymentMethod.card,
                    supporting: paymentSelection == PaymentMethod.card
                        ? 'Selected'
                        : null,
                    onTap: () => ref
                        .read(riderPaymentSelectionProvider.notifier)
                        .selectCard(),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _OptionButton(
                  icon: Icons.local_offer_outlined,
                  label: l10n.promoLabel,
                  selected: false,
                  onTap: () => showComingSoonDialog(
                    context,
                    feature: 'Promo codes',
                  ),
                ),
              ),
            ],
          ),
          if (paymentSelection == PaymentMethod.card) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Card selected as a method only. Real card payment processing '
              'is not available yet.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.noSurgeNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (vehicle != null)
                Text(
                  formatMoney(vehicle.baseFare),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            label: vehicle == null ? 'Choose a ride' : 'Choose ${vehicle.name}',
            onPressed: vehicle == null ||
                    !draft.isRoutingReady ||
                    !route.isReadyFor(draft)
                ? null
                : () async {
                    await ref
                        .read(bookingControllerProvider.notifier)
                        .estimateFare();
                    if (context.mounted) context.push('/rider/fare');
                  },
          ),
        ],
      ),
    );
  }
}

class _OptionButton extends StatelessWidget {
  const _OptionButton({
    required this.icon,
    required this.label,
    required this.selected,
    this.onTap,
    this.supporting,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final String? supporting;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        backgroundColor: selected
            ? scheme.primaryContainer.withValues(alpha: 0.6)
            : scheme.surface,
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outline,
          width: selected ? 1.6 : 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 20,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: selected ? scheme.primary : scheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (supporting != null)
            Text(
              supporting!,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.primary,
              ),
            ),
        ],
      ),
    );
  }
}
