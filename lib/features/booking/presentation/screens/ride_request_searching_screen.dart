import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_motion.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_dialog.dart';
import 'package:ridex/core/widgets/app_error_view.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/map_placeholder.dart';
import 'package:ridex/core/widgets/trip_status_card.dart';

class RideRequestSearchingScreen extends ConsumerStatefulWidget {
  const RideRequestSearchingScreen({super.key});

  @override
  ConsumerState<RideRequestSearchingScreen> createState() =>
      _RideRequestSearchingScreenState();
}

class _RideRequestSearchingScreenState
    extends ConsumerState<RideRequestSearchingScreen> {
  Object? _creationError;
  bool _isCreating = true;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_validateAndCreateTrip);
  }

  Future<void> _validateAndCreateTrip() async {
    final draft = ref.read(bookingControllerProvider);
    if (!draft.isRoutingReady) {
      if (mounted) context.go('/rider/destination');
      return;
    }
    if (!ref.read(routeControllerProvider).isReadyFor(draft)) {
      if (mounted) context.go('/rider/pickup');
      return;
    }
    if (draft.vehicleType == null || draft.estimatedFare <= 0) {
      if (mounted) context.go('/rider/vehicle');
      return;
    }
    await _createTrip();
  }

  Future<void> _createTrip() async {
    if (mounted) {
      setState(() {
        _isCreating = true;
        _creationError = null;
      });
    }
    try {
      await ref.read(activeTripControllerProvider.notifier).createTrip();
    } catch (error) {
      if (mounted) _creationError = error;
    } finally {
      if (mounted) setState(() => _isCreating = false);
    }
  }

  void _driverFound() {
    final controller = ref.read(activeTripControllerProvider.notifier);
    controller.setStatus(TripStatus.accepted);
    if (!mounted ||
        ref.read(activeTripControllerProvider)?.status != TripStatus.accepted) {
      return;
    }
    context.go('/rider/trip');
  }

  Future<void> _cancelSearch() async {
    final confirmed = await showAppDialog(
      context: context,
      title: 'Cancel this request?',
      message: 'You will not be charged while RideX is still searching.',
      icon: Icons.close_rounded,
      confirmLabel: 'Cancel request',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    ref
        .read(activeTripControllerProvider.notifier)
        .setStatus(TripStatus.cancelledByRider);
    if (ref.read(activeTripControllerProvider)?.status ==
            TripStatus.cancelledByRider &&
        mounted) {
      context.go('/rider/home');
    }
  }

  void _noDriverFound() {
    ref
        .read(activeTripControllerProvider.notifier)
        .setStatus(TripStatus.noDriverFound);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rideX = context.rideXTheme;
    final trip = ref.watch(activeTripControllerProvider);
    final draft = ref.watch(bookingControllerProvider);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final status = trip?.status;
    final pickupLabel =
        trip?.booking.pickup?.label ?? draft.pickup?.label ?? 'Pickup';
    final destLabel = trip?.booking.destination?.label ??
        draft.destination?.label ??
        'Destination';
    final stopSuffix = draft.stops.isNotEmpty ? ' (+${draft.stops.length})' : '';

    return AppScaffold(
      title: null,
      showBack: false,
      padding: EdgeInsets.zero,
      maxContentWidth: 700,
      body: AnimatedSwitcher(
        duration: reduceMotion ? AppMotion.reduced : AppMotion.standard,
        child: _creationError != null
            ? Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: AppErrorView(
                  key: const ValueKey('creation-error'),
                  title: 'Request not created',
                  message: 'We could not start the search. Please try again.',
                  onRetry: _createTrip,
                ),
              )
            : status == TripStatus.noDriverFound
                ? Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: _NoDriverFound(
                      onReturnHome: () => context.go('/rider/home'),
                    ),
                  )
                : Stack(
                    key: const ValueKey('searching'),
                    children: [
                      const Positioned.fill(
                        child: MapPlaceholder(
                          borderRadius: 0,
                          liveState: MapLiveState.searching,
                          showRoute: false,
                          semanticLabel:
                              'Searching for deterministic demo drivers nearby',
                        ),
                      ),
                      SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            AppSpacing.md,
                            AppSpacing.md,
                            0,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: scheme.surface.withValues(alpha: 0.96),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: scheme.outline),
                              boxShadow: rideX.cardShadows,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 9,
                                    height: 9,
                                    decoration: BoxDecoration(
                                      color: rideX.pickup,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Expanded(
                                    child: Text(
                                      '$pickupLabel  →  $destLabel$stopSuffix',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelLarge,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.surface,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(AppRadii.sheet),
                            ),
                            border: Border(
                              top: BorderSide(color: scheme.outline),
                            ),
                            boxShadow: rideX.sheetShadows,
                          ),
                          child: SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.lg,
                                AppSpacing.lg,
                                AppSpacing.lg,
                                AppSpacing.md,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 22,
                                        height: 22,
                                        decoration: BoxDecoration(
                                          color: scheme.primary
                                              .withValues(alpha: 0.18),
                                          shape: BoxShape.circle,
                                        ),
                                        alignment: Alignment.center,
                                        child: Container(
                                          width: 11,
                                          height: 11,
                                          decoration: BoxDecoration(
                                            color: scheme.primary,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                      Expanded(
                                        child: Text(
                                          l10n.findingYourDriver,
                                          style: theme.textTheme.titleLarge
                                              ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      if (_isCreating)
                                        const SizedBox.square(
                                          dimension: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    _isCreating
                                        ? 'Creating your ride request safely.'
                                        : l10n.searchingNearPickup,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  const LinearProgressIndicator(),
                                  if (!_isCreating && trip != null) ...[
                                    const Divider(height: AppSpacing.lg),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                trip.booking.vehicleType
                                                        ?.name ??
                                                    'Ride',
                                                style: theme
                                                    .textTheme.titleMedium
                                                    ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                l10n.cashPaymentLabel,
                                                style: theme.textTheme.bodySmall
                                                    ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Text(
                                          '${trip.booking.estimatedFare.toStringAsFixed(2)} JOD',
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                  const SizedBox(height: AppSpacing.md),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: AppButton(
                                          key: const ValueKey(
                                              'cancel-search-button'),
                                          label: l10n.cancelRide,
                                          variant: AppButtonVariant.secondary,
                                          onPressed: !_isCreating &&
                                                  status == TripStatus.searching
                                              ? _cancelSearch
                                              : null,
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                      Expanded(
                                        child: AppButton(
                                          key: const ValueKey(
                                              'driver-found-button'),
                                          label: 'Demo: Driver found',
                                          onPressed: !_isCreating &&
                                                  status == TripStatus.searching
                                              ? _driverFound
                                              : null,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  AppButton(
                                    key: const ValueKey('no-driver-button'),
                                    label: 'Demo: No driver found',
                                    variant: AppButtonVariant.text,
                                    onPressed: !_isCreating &&
                                            status == TripStatus.searching
                                        ? _noDriverFound
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

class _NoDriverFound extends StatelessWidget {
  const _NoDriverFound({required this.onReturnHome});

  final VoidCallback onReturnHome;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      key: const ValueKey('no-driver-found'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TripStatusCard(
          status: TripStatus.noDriverFound,
          title: l10n.noDriverAvailable,
          message:
              'No nearby demo driver could take this request. Try again soon.',
        ),
        const SizedBox(height: AppSpacing.lg),
        AppButton(label: l10n.returnHome, onPressed: onReturnHome),
      ],
    );
  }
}
