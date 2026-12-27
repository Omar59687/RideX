import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/current_location_state.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/place_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/google_maps_attribution.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/core/widgets/route_status_panel.dart';
import 'package:ridex/features/booking/presentation/widgets/heritage_pickup_map.dart';
import 'package:ridex/features/booking/presentation/widgets/location_search_panel.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

class PickupSelectionScreen extends ConsumerStatefulWidget {
  const PickupSelectionScreen({super.key});

  @override
  ConsumerState<PickupSelectionScreen> createState() =>
      _PickupSelectionScreenState();
}

class _PickupSelectionScreenState extends ConsumerState<PickupSelectionScreen> {
  final TextEditingController _search = TextEditingController();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  final TransformationController _mapTransform = TransformationController();
  late final AppLifecycleListener _lifecycleListener;

  bool _sheetExpanded = false;
  bool _draggingMap = false;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(onResume: () {
      if (!mounted) return;
      ref.read(currentLocationControllerProvider.notifier).refresh();
    });
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _sheetController.dispose();
    _mapTransform.dispose();
    _search.dispose();
    super.dispose();
  }

  void _toggleSheet([bool? expand]) {
    final next = expand ?? !_sheetExpanded;
    setState(() => _sheetExpanded = next);
    if (_sheetController.isAttached) {
      _sheetController.animateTo(
        next ? 0.72 : 0.31,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _handleGpsRecenter() async {
    _mapTransform.value = Matrix4.identity();
    final locController = ref.read(currentLocationControllerProvider.notifier);
    await locController.refresh();
    if (!mounted) return;
    final current = ref.read(currentLocationControllerProvider);
    if (current.point != null) {
      await ref
          .read(placeSelectionControllerProvider(LocationEndpoint.pickup)
              .notifier)
          .selectPoint(
            current.point!,
            source: LocationSelectionSource.gps,
          );
    } else if (current.status != CurrentLocationStatus.available) {
      _toggleSheet(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    const endpoint = LocationEndpoint.pickup;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final screenSize = MediaQuery.sizeOf(context);
    final safePadding = MediaQuery.paddingOf(context);

    final selection = ref.watch(placeSelectionControllerProvider(endpoint));
    final selectionController =
        ref.read(placeSelectionControllerProvider(endpoint).notifier);
    final draft = ref.watch(bookingControllerProvider);
    final route = ref.watch(routeControllerProvider);
    final current = ref.watch(currentLocationControllerProvider);

    final validationMessage = switch (draft.locationValidation) {
      BookingLocationValidation.sameLocation =>
        'Pickup and destination must be different locations.',
      BookingLocationValidation.missingDestination =>
        'Choose a destination before continuing.',
      _ => null,
    };

    final pickupPrimary = draft.pickup == null
        ? (isArabic ? 'لم يتم تحديد موقع الانطلاق' : 'No pickup selected')
        : localizedLocationLabel(draft.pickup!, locale);
    final pickupSecondary = draft.pickup == null
        ? (isArabic
            ? 'استخدم GPS أو ابحث لتحديد موقع الانطلاق.'
            : 'Use GPS or search to choose pickup.')
        : localizedLocationAddress(draft.pickup!, locale);

    final canConfirm = draft.isRoutingReady &&
        route.isReadyFor(draft) &&
        !selection.isResolving &&
        !selection.hasUncommittedQuery;

    final mapAreaHeight = screenSize.height * 0.72;

    return Scaffold(
      backgroundColor: palette.bg,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: mapAreaHeight,
            child: Stack(
              children: [
                Positioned.fill(
                  child: RideLocationSelectionMap(
                    activeEndpoint: endpoint,
                    pickup: draft.pickup,
                    destination: draft.destination,
                    stops: draft.stops,
                    currentLocation: current.point,
                    routeGeometry: route.resultFor(draft)?.geometry ?? const [],
                    height: mapAreaHeight,
                    borderRadius: 0,
                    showUnavailableBanner: false,
                    selectOnCameraIdle: true,
                    onCameraDragStart: () {
                      if (mounted) setState(() => _draggingMap = true);
                    },
                    onCameraDragEnd: () {
                      if (mounted) setState(() => _draggingMap = false);
                    },
                    fallbackBuilder: (_) => InteractiveViewer(
                      transformationController: _mapTransform,
                      minScale: 0.85,
                      maxScale: 2.2,
                      onInteractionStart: (_) =>
                          setState(() => _draggingMap = true),
                      onInteractionEnd: (_) =>
                          setState(() => _draggingMap = false),
                      child: HeritagePickupMap(
                        currentLocation: current.point,
                        pickupPoint: draft.pickup?.point,
                      ),
                    ),
                    onPointSelected: (point) => selectionController.selectPoint(
                      point,
                      source: LocationSelectionSource.map,
                    ),
                  ),
                ),
                // Centered Coral Teardrop Pickup Pin — tip sits right above
                // center so an overlapping blue GPS dot remains fully visible.
                Center(
                  child: IgnorePointer(
                    child: Transform.translate(
                      offset: const Offset(0, -28),
                      child: AnimatedSlide(
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        offset:
                            _draggingMap ? const Offset(0, -0.18) : Offset.zero,
                        child: _CoralPickupPin(palette: palette),
                      ),
                    ),
                  ),
                ),
                // Top-start circular Back button
                PositionedDirectional(
                  top: safePadding.top + 14,
                  start: 16,
                  child: _PickupCircleButton(
                    key: const ValueKey('pickup-back-button'),
                    size: 44,
                    palette: palette,
                    tooltip: l10n.back,
                    onTap: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/rider/home');
                      }
                    },
                    child: Icon(
                      isArabic
                          ? Icons.chevron_right_rounded
                          : Icons.chevron_left_rounded,
                      size: 24,
                      color: palette.ink,
                    ),
                  ),
                ),
                // Bottom-end circular GPS Recenter button above sheet
                PositionedDirectional(
                  bottom: 34,
                  end: 16,
                  child: _PickupCircleButton(
                    key: const ValueKey('pickup-gps-recenter'),
                    size: 48,
                    palette: palette,
                    tooltip: 'Recenter to GPS',
                    onTap: _handleGpsRecenter,
                    child: Icon(
                      Icons.near_me_rounded,
                      size: 22,
                      color: palette.iris,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Rounded Pearl / Midnight Bottom Sheet (~30% initial, expandable to 72%)
          DraggableScrollableSheet(
            controller: _sheetController,
            initialChildSize: 0.31,
            minChildSize: 0.27,
            maxChildSize: 0.85,
            snap: true,
            snapSizes: const [0.31, 0.72],
            builder: (context, scrollController) => Container(
              decoration: BoxDecoration(
                color: palette.bg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1A242233),
                    offset: Offset(0, -10),
                    blurRadius: 30,
                  ),
                ],
              ),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(22, 10, 22, 10),
                      children: [
                        Center(
                          child: InkWell(
                            key: const ValueKey('pickup-sheet-toggle'),
                            onTap: () => _toggleSheet(),
                            borderRadius: BorderRadius.circular(99),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 4,
                                horizontal: 28,
                              ),
                              child: Container(
                                width: 38,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: palette.line,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.pickupLocation,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                            letterSpacing: isArabic ? 0 : -0.52,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: palette.coral.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.location_on_rounded,
                                color: palette.coral,
                                size: 21,
                              ),
                            ),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    pickupPrimary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      height: 1.28,
                                      letterSpacing: isArabic ? 0 : -0.24,
                                      color: palette.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    pickupSecondary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 13.5,
                                      color: palette.secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 13),
                            Tooltip(
                              message: 'Search pickup',
                              child: Material(
                                color: palette.chipBg,
                                shape: const CircleBorder(),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  key: const ValueKey('pickup-open-search'),
                                  onTap: () => _toggleSheet(),
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Icon(
                                      Icons.search_rounded,
                                      size: 20,
                                      color: palette.ink,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (draft.pickup?.providerName == 'google') ...[
                          const SizedBox(height: 6),
                          const Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: GoogleMapsAttribution(),
                          ),
                        ],
                        if (_sheetExpanded) ...[
                          const SizedBox(height: 14),
                          LocationSearchPanel(
                            endpoint: endpoint,
                            state: selection,
                            controller: _search,
                            onChanged: selectionController.search,
                            onSubmitted: selectionController.submitAddress,
                            onPredictionSelected: (index) =>
                                selectionController.selectPrediction(
                              selection.predictions[index],
                            ),
                            onRetry: selectionController.retrySearch,
                            onRetryAddress: selectionController.retryAddress,
                          ),
                          const SizedBox(height: 10),
                          _CurrentLocationAction(
                            state: current,
                            onUse: current.point == null
                                ? null
                                : () => selectionController.selectPoint(
                                      current.point!,
                                      source: LocationSelectionSource.gps,
                                    ),
                            onRequest: () => ref
                                .read(
                                    currentLocationControllerProvider.notifier)
                                .requestPermission(),
                            onOpenAppSettings: () => ref
                                .read(
                                    currentLocationControllerProvider.notifier)
                                .openAppSettings(),
                            onOpenLocationSettings: () => ref
                                .read(
                                    currentLocationControllerProvider.notifier)
                                .openLocationSettings(),
                            onRetry: () => ref
                                .read(
                                    currentLocationControllerProvider.notifier)
                                .refresh(),
                          ),
                        ],
                        if (!route.isReadyFor(draft)) ...[
                          const SizedBox(height: 10),
                          RouteStatusPanel(
                            state: route,
                            onRetry: () => ref
                                .read(routeControllerProvider.notifier)
                                .retry(),
                          ),
                        ],
                        if (validationMessage != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: palette.coral.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              validationMessage,
                              key:
                                  const ValueKey('booking-location-validation'),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: palette.coral,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(22, 6, 22, 18),
                      child: Opacity(
                        opacity: canConfirm ? 1.0 : 0.42,
                        child: Material(
                          color: const Color(0xFF625BF6),
                          borderRadius: BorderRadius.circular(999),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const ValueKey('pickup-confirm-button'),
                            onTap: canConfirm
                                ? () => context.push('/rider/vehicle')
                                : null,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 54),
                              child: Center(
                                child: Text(
                                  selection.isResolving
                                      ? l10n.resolvingPickup
                                      : route.status == RouteStatus.loading
                                          ? l10n.calculatingRoute
                                          : l10n.confirmPickupPoint,
                                  style: TextStyle(
                                    fontFamily:
                                        AppTextStyles.fontFamilyFor(locale),
                                    fontFamilyFallback:
                                        AppTextStyles.fontFamilyFallback,
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: isArabic ? 0 : -0.16,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CoralPickupPin extends StatelessWidget {
  const _CoralPickupPin({required this.palette});

  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [
        Positioned(
          bottom: -6,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: palette.coral.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
          ),
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 34,
              height: 44,
              child: CustomPaint(
                painter: _TeardropPinPainter(color: palette.coral),
              ),
            ),
            Container(
              width: 12,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0x47242233),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _TeardropPinPainter extends CustomPainter {
  const _TeardropPinPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    const r = 14.0;
    const cy = 15.0;
    final path = Path()
      ..moveTo(cx, size.height - 2)
      ..cubicTo(
        cx - 4,
        size.height - 12,
        cx - r,
        cy + 8,
        cx - r,
        cy,
      )
      ..arcToPoint(
        Offset(cx + r, cy),
        radius: const Radius.circular(r),
        clockwise: true,
      )
      ..cubicTo(
        cx + r,
        cy + 8,
        cx + 4,
        size.height - 12,
        cx,
        size.height - 2,
      )
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..color = color,
    );
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(
      Offset(cx, cy),
      4.8,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _TeardropPinPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _PickupCircleButton extends StatelessWidget {
  const _PickupCircleButton({
    super.key,
    required this.size,
    required this.palette,
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  final double size;
  final HeritageHomePalette palette;
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Color(0x24242233),
              offset: Offset(0, 4),
              blurRadius: 16,
            ),
          ],
        ),
        child: Material(
          color: palette.surface,
          shape: CircleBorder(side: BorderSide(color: palette.line)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _CurrentLocationAction extends StatelessWidget {
  const _CurrentLocationAction({
    required this.state,
    required this.onUse,
    required this.onRequest,
    required this.onOpenAppSettings,
    required this.onOpenLocationSettings,
    required this.onRetry,
  });

  final CurrentLocationState state;
  final VoidCallback? onUse;
  final VoidCallback onRequest;
  final VoidCallback onOpenAppSettings;
  final VoidCallback onOpenLocationSettings;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final isBusy = state.status == CurrentLocationStatus.checking ||
        state.status == CurrentLocationStatus.requestingPermission ||
        state.status == CurrentLocationStatus.loading;
    if (isBusy) {
      return const Row(
        children: [
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: AppSpacing.sm),
          Expanded(child: Text('Checking current location...')),
        ],
      );
    }
    if (state.point != null) {
      final current = state.status == CurrentLocationStatus.available;
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          key: const ValueKey('use-current-location'),
          onPressed: onUse,
          icon: const Icon(Icons.my_location_rounded),
          label: Text(
            current ? 'Use current location' : 'Use last known location',
          ),
        ),
      );
    }
    if (state.status == CurrentLocationStatus.serviceDisabled) {
      return OutlinedButton.icon(
        onPressed: onOpenLocationSettings,
        icon: const Icon(Icons.location_off_outlined),
        label: const Text('Turn on device location'),
      );
    }
    if (state.permission == LocationPermissionStatus.permanentlyDenied) {
      return OutlinedButton.icon(
        onPressed: onOpenAppSettings,
        icon: const Icon(Icons.settings_outlined),
        label: const Text('Open app settings for location'),
      );
    }
    if (state.permission == LocationPermissionStatus.notRequested ||
        state.permission == LocationPermissionStatus.denied) {
      return OutlinedButton.icon(
        onPressed: onRequest,
        icon: const Icon(Icons.my_location_rounded),
        label: const Text('Allow location for pickup'),
      );
    }
    final message = state.failure == LocationFailure.locationNotFound
        ? 'Current location not found. Search or select manually.'
        : 'GPS is temporarily unavailable. Search or select manually.';
    return Row(
      children: [
        Expanded(
          child: Text(
            message,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        TextButton(
          onPressed: onRetry,
          child: const Text('Try again'),
        ),
      ],
    );
  }
}
