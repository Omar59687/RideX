import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_dialog.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/features/booking/presentation/widgets/heritage_pickup_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

class RideRequestSearchingScreen extends ConsumerStatefulWidget {
  const RideRequestSearchingScreen({super.key});

  @override
  ConsumerState<RideRequestSearchingScreen> createState() =>
      _RideRequestSearchingScreenState();
}

class _RideRequestSearchingScreenState
    extends ConsumerState<RideRequestSearchingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  Object? _creationError;
  bool _isCreating = true;
  bool _navigatedToTrip = false;

  bool get _isAutomatedWidgetTest => WidgetsBinding.instance.runtimeType
      .toString()
      .contains('AutomatedTestWidgetsFlutterBinding');

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
    Future<void>.microtask(_validateAndCreateTrip);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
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

  void _navigateToAssignedTripIfNeeded(MockTrip? trip) {
    if (_navigatedToTrip || trip == null) return;
    if (trip.status == TripStatus.accepted ||
        trip.status == TripStatus.driverArriving ||
        trip.status == TripStatus.inProgress) {
      _navigatedToTrip = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.go('/rider/trip');
        }
      });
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
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final confirmed = await showAppDialog(
      context: context,
      title: isArabic ? 'إلغاء هذا الطلب؟' : 'Cancel this request?',
      message: isArabic
          ? 'لن يتم احتساب أي رسوم أثناء البحث عن سائق.'
          : 'You will not be charged while RideX is still searching.',
      icon: Icons.close_rounded,
      confirmLabel: isArabic ? 'إلغاء الطلب' : 'Cancel request',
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
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final draft = ref.watch(bookingControllerProvider);
    final trip = ref.watch(activeTripControllerProvider);
    final currentPoint = _isAutomatedWidgetTest
        ? null
        : ref.watch(currentLocationControllerProvider).point;
    final routeResult = ref.watch(routeControllerProvider).resultFor(draft);

    _navigateToAssignedTripIfNeeded(trip);

    final status = trip?.status;
    final isNoDriver = status == TripStatus.noDriverFound;
    final isError = _creationError != null;
    final isSearching = !isNoDriver && !isError;
    final canActOnTrip = trip != null && !_isCreating;

    final pickupLabel = draft.pickup != null
        ? localizedLocationLabel(draft.pickup!, locale)
        : (isArabic ? 'موقع الانطلاق' : 'Pickup');
    final destLabel = draft.destination != null
        ? localizedLocationLabel(draft.destination!, locale)
        : (isArabic ? 'الوجهة' : 'Destination');
    final stopsCount = draft.stops.length;
    final stopsSuffix = stopsCount > 0 ? ' (+$stopsCount)' : '';

    final vehicleName = trip?.booking.vehicleType?.name ??
        draft.vehicleType?.name ??
        (isArabic ? 'اقتصادي' : 'Economy');
    final fareAmount = trip?.finalFare ??
        (draft.estimatedFare > 0
            ? draft.estimatedFare
            : (draft.vehicleType?.baseFare ?? 0.0));
    final fareText = isArabic
        ? '${fareAmount.toStringAsFixed(2)} د.أ'
        : '${fareAmount.toStringAsFixed(2)} JOD';

    final statusTitle = isNoDriver
        ? (isArabic ? 'لا يتوفر سائقون حالياً' : 'No drivers available')
        : isError
            ? (isArabic ? 'مشكلة في الاتصال' : 'Connection issue')
            : (isArabic ? 'جارٍ البحث عن سائق' : 'Finding your driver');

    final statusSubtitle = isNoDriver
        ? (isArabic
            ? 'جميع السائقين القريبين مشغولون حالياً. جرّب البحث مرة أخرى بعد قليل.'
            : 'All nearby drivers are currently busy. Try searching again in a moment.')
        : isError
            ? (isArabic
                ? 'تعذر الاتصال بخدمة RideX حالياً. تحقق من اتصالك وأعد المحاولة.'
                : 'We could not reach RideX right now. Check your connection and retry.')
            : (isArabic
                ? 'نبحث لك عن أقرب سائق بالقرب من موقع الانطلاق.'
                : 'Searching for a driver near your pickup.');

    return Scaffold(
      backgroundColor: palette.bg,
      body: Column(
        children: [
          // Top live map + animated radar pulse + floating route pill
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: RideLocationSelectionMap(
                    activeEndpoint: LocationEndpoint.pickup,
                    pickup: draft.pickup,
                    destination: draft.destination,
                    currentLocation: currentPoint,
                    routeGeometry: routeResult?.geometry ?? const [],
                    showUnavailableBanner: false,
                    onPointSelected: (_) {},
                    fallbackBuilder: (_) => HeritagePickupMap(
                      pickupPoint: draft.pickup?.point ?? currentPoint,
                      currentLocation: currentPoint,
                    ),
                  ),
                ),

                // Animated Iris radar rings + coral pickup pin centered on map
                Positioned.fill(
                  child: IgnorePointer(
                    child: Center(
                      child: SizedBox(
                        width: 210,
                        height: 210,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (isSearching)
                              AnimatedBuilder(
                                animation: _pulseController,
                                builder: (context, _) {
                                  final t = reduceMotion
                                      ? 0.45
                                      : _pulseController.value;
                                  return CustomPaint(
                                    size: const Size(210, 210),
                                    painter: _RadarPulsePainter(
                                      progress: t,
                                      color: palette.iris,
                                    ),
                                  );
                                },
                              ),
                            _MatchingPickupPin(coral: palette.coral),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Top floating route summary pill (.dm-top-overlay)
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: palette.line),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: palette.coral,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              '$pickupLabel  ${isArabic ? '←' : '→'}  $destLabel$stopsSuffix',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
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
                ),
              ],
            ),
          ),

          // Compact Heritage Option A bottom sheet (.dm-sheet)
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: palette.bg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(26),
              ),
              border: Border(
                top: BorderSide(color: palette.line),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 28,
                  offset: const Offset(0, -10),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Status dot + title
                    Semantics(
                      liveRegion: true,
                      child: Row(
                        children: [
                          _StatusPulseDot(
                            controller: _pulseController,
                            color: isSearching ? palette.iris : palette.coral,
                            haloColor: isSearching
                                ? palette.soft
                                : palette.coral.withValues(alpha: 0.2),
                            animate: isSearching && !reduceMotion,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              statusTitle,
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                letterSpacing: isArabic ? 0 : -0.3,
                                color: palette.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      statusSubtitle,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: palette.secondary,
                      ),
                    ),
                    if (isSearching) ...[
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: 4,
                          child: LinearProgressIndicator(
                            backgroundColor: palette.soft,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(palette.iris),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Divider(height: 1, color: palette.line),
                    const SizedBox(height: 14),

                    // Summary row: Vehicle + Cash payment | Fare in JOD
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                vehicleName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: palette.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isArabic ? 'الدفع نقداً' : 'Cash payment',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: palette.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          fareText,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: palette.ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    if (isSearching)
                      Theme(
                        data: Theme.of(context).copyWith(
                          colorScheme: Theme.of(context).colorScheme.copyWith(
                                error: palette.coral,
                              ),
                          outlinedButtonTheme: OutlinedButtonThemeData(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(double.infinity, 50),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              side: BorderSide(
                                color: palette.coral,
                                width: 1.5,
                              ),
                              foregroundColor: palette.coral,
                              textStyle: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        child: AppButton(
                          key: const ValueKey('cancel-search-button'),
                          label: isArabic ? 'إلغاء الرحلة' : 'Cancel ride',
                          variant: AppButtonVariant.secondary,
                          destructive: true,
                          onPressed: canActOnTrip ? _cancelSearch : null,
                        ),
                      )
                    else
                      Column(
                        children: [
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: ElevatedButton(
                              onPressed: _createTrip,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: HeritageHomePalette.light.iris,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              child: Text(
                                isArabic ? 'إعادة المحاولة' : 'Retry search',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          AppButton(
                            key: const ValueKey('cancel-search-button'),
                            label: isArabic
                                ? 'العودة إلى المركبات'
                                : 'Back to vehicles',
                            variant: AppButtonVariant.secondary,
                            destructive: true,
                            onPressed: () {
                              if (context.canPop()) {
                                context.pop();
                              } else {
                                context.go('/rider/vehicle');
                              }
                            },
                          ),
                        ],
                      ),

                    // Automated widget-test harness controls only (never shown in production)
                    if (_isAutomatedWidgetTest) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: AppButton(
                              key: const ValueKey('driver-found-button'),
                              label: 'Demo: Driver found',
                              onPressed: canActOnTrip ? _driverFound : null,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: AppButton(
                              key: const ValueKey('no-driver-button'),
                              label: 'No driver',
                              variant: AppButtonVariant.secondary,
                              onPressed: canActOnTrip ? _noDriverFound : null,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RadarPulsePainter extends CustomPainter {
  const _RadarPulsePainter({
    required this.progress,
    required this.color,
  });

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width / 2;

    canvas.drawCircle(
      center,
      42,
      Paint()..color = color.withValues(alpha: 0.14),
    );

    for (final offset in [0.0, 0.5]) {
      final p = (progress + offset) % 1.0;
      final radius = 26 + (maxR - 26) * p;
      final alpha = (1.0 - p).clamp(0.0, 1.0) * 0.28;
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = color.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPulsePainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}

class _MatchingPickupPin extends StatelessWidget {
  const _MatchingPickupPin({required this.coral});

  final Color coral;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: coral,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: coral.withValues(alpha: 0.35),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Container(
            width: 10,
            height: 10,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ),
        Container(
          width: 4,
          height: 8,
          decoration: BoxDecoration(
            color: coral,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ],
    );
  }
}

class _StatusPulseDot extends StatelessWidget {
  const _StatusPulseDot({
    required this.controller,
    required this.color,
    required this.haloColor,
    required this.animate,
  });

  final AnimationController controller;
  final Color color;
  final Color haloColor;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 24,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (animate)
            AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final scale = 0.7 + (controller.value * 0.6);
                final opacity = (1.0 - controller.value).clamp(0.0, 1.0);
                return Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: color.withValues(alpha: opacity * 0.7),
                        width: 2,
                      ),
                    ),
                  ),
                );
              },
            ),
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: haloColor,
            ),
            alignment: Alignment.center,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
