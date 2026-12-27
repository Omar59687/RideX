import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/models/rider_booking_cancellation.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/utils/money_utils.dart';
import 'package:ridex/core/widgets/coming_soon_dialog.dart';
import 'package:ridex/core/widgets/heritage_cancellation_sheet.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_illustrations.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_map.dart';

class RiderActiveTripScreen extends ConsumerStatefulWidget {
  const RiderActiveTripScreen({
    super.key,
    this.driverLocationOverride,
    this.driverHeadingOverride,
  });

  /// Optional deterministic driver coordinates for test/verification harnesses.
  /// Production never fabricates driver coordinates.
  final LocationPoint? driverLocationOverride;
  final double? driverHeadingOverride;

  @override
  ConsumerState<RiderActiveTripScreen> createState() =>
      _RiderActiveTripScreenState();
}

class _RiderActiveTripScreenState extends ConsumerState<RiderActiveTripScreen> {
  static const _activeStatuses = {
    TripStatus.accepted,
    TripStatus.driverArriving,
    TripStatus.driverArrived,
    TripStatus.inProgress,
  };

  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  int _recenterTrigger = 0;
  bool _navigatedToCompleted = false;

  bool get _isAutomatedWidgetTest => WidgetsBinding.instance.runtimeType
      .toString()
      .contains('AutomatedTestWidgetsFlutterBinding');

  @override
  void dispose() {
    _sheetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final palette = HeritageHomePalette.of(context);
    final trip = ref.watch(activeTripControllerProvider);

    if (trip == null) {
      return _TerminalTripView(
        title: isArabic ? 'لا توجد رحلة نشطة' : 'No active trip',
        message: isArabic
            ? 'ابدأ طلب رحلة جديد عندما تكون مستعداً.'
            : 'Start a new ride request when you are ready.',
        onHome: () => context.go('/rider/home'),
      );
    }

    if (trip.status == TripStatus.completed) {
      if (!_navigatedToCompleted) {
        _navigatedToCompleted = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) context.go('/rider/completed');
        });
      }
      return _TerminalTripView(
        title: isArabic ? 'اكتملت الرحلة' : 'Trip completed',
        message: isArabic
            ? 'جارٍ الانتقال إلى ملخص الرحلة...'
            : 'Opening your trip summary...',
        status: trip.status,
        onHome: () => context.go('/rider/completed'),
      );
    }

    if (!_activeStatuses.contains(trip.status)) {
      final pickupLabel = trip.booking.pickup != null
          ? localizedLocationAddress(trip.booking.pickup!, locale)
          : null;
      final destLabel = trip.booking.destination != null
          ? localizedLocationLabel(trip.booking.destination!, locale)
          : null;
      final stopLabels = [
        for (final stop in trip.booking.stops)
          localizedLocationLabel(stop, locale),
      ];
      final endedTitle = switch (trip.status) {
        TripStatus.cancelledByRider =>
          isArabic ? 'تم إلغاء الرحلة' : 'Ride cancelled',
        TripStatus.cancelledByDriver =>
          isArabic ? 'ألغى السائق الرحلة' : 'Driver cancelled the ride',
        _ => trip.status.label,
      };
      final endedMessage = switch (trip.status) {
        TripStatus.cancelledByRider => isArabic
            ? 'تم إلغاء رحلتك دون أي رسوم. يمكنك حجز رحلة جديدة في أي وقت.'
            : 'Your ride has been cancelled with no fee. You can book a new ride anytime.',
        TripStatus.cancelledByDriver => isArabic
            ? 'نعتذر عن الإزعاج. يمكنك حجز رحلة جديدة وسنجد لك سائقاً آخر بسرعة.'
            : 'Sorry for the inconvenience. Book a new ride and we will match you with another driver.',
        _ => isArabic
            ? 'هذه الرحلة لم تعد نشطة. يمكنك حجز رحلة جديدة في أي وقت.'
            : 'This ride is no longer active. You can book a new ride anytime.',
      };
      return _TerminalTripView(
        title: endedTitle,
        message: endedMessage,
        status: trip.status,
        pickupLabel: pickupLabel,
        destinationLabel: destLabel,
        stopLabels: stopLabels,
        routeBadge: formatMoney(trip.finalFare),
        primaryLabel: isArabic ? 'احجز رحلة جديدة' : 'Book a new ride',
        onHome: () => context.go('/rider/home'),
      );
    }

    final currentPoint = _isAutomatedWidgetTest
        ? null
        : ref.watch(currentLocationControllerProvider).point;
    final routeResult =
        ref.watch(routeControllerProvider).resultFor(trip.booking);
    final isEnRoute = trip.status == TripStatus.inProgress;
    final hasEta = trip.driver.etaMinutes > 0;
    final etaValue = isArabic
        ? '${trip.driver.etaMinutes} د'
        : '${trip.driver.etaMinutes} min';

    final sheetTitle = switch (trip.status) {
      TripStatus.inProgress =>
        isArabic ? 'في الطريق إلى الوجهة' : l10n.onTheWayToDestination,
      _ => isArabic ? 'التقِ بالسائق عند نقطة الانطلاق' : l10n.meetAtPickup,
    };

    final pickupText = trip.booking.pickup != null
        ? localizedLocationAddress(trip.booking.pickup!, locale)
        : (isArabic ? 'نقطة الانطلاق' : 'Pickup');
    final destText = trip.booking.destination != null
        ? localizedLocationLabel(trip.booking.destination!, locale)
        : (isArabic ? 'الوجهة' : 'Destination');
    final stopsSuffix =
        trip.booking.stops.isNotEmpty ? ' · +${trip.booking.stops.length}' : '';
    final sheetSubtitle = isEnRoute ? '$destText$stopsSuffix' : pickupText;

    final statusBadgeText = switch (trip.status) {
      TripStatus.accepted => isArabic ? 'تم تعيين سائق' : 'Driver assigned',
      TripStatus.driverArriving =>
        isArabic ? 'السائق في الطريق' : 'Driver arriving',
      TripStatus.driverArrived =>
        isArabic ? 'وصل السائق' : 'Driver has arrived',
      TripStatus.inProgress => isArabic ? 'الرحلة جارية' : 'Trip in progress',
      _ => trip.status.label,
    };
    final statusBadgeColor =
        trip.status == TripStatus.accepted ? palette.iris : palette.aqua;
    final stopLabels = [
      for (final stop in trip.booking.stops)
        localizedLocationLabel(stop, locale),
    ];
    final stopPoints =
        trip.booking.stops.map((stop) => stop.point).toList(growable: false);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Match exact approved Option B map-to-sheet proportions
    final defaultSheetSize = isEnRoute ? 0.42 : 0.46;

    return Scaffold(
      backgroundColor: palette.bg,
      body: Stack(
        children: [
          // Map-first layout (real Google Maps when configured, faithful Heritage fallback offline)
          Positioned.fill(
            child: RideLocationSelectionMap(
              activeEndpoint: isEnRoute
                  ? LocationEndpoint.destination
                  : LocationEndpoint.pickup,
              pickup: trip.booking.pickup,
              destination: trip.booking.destination,
              currentLocation: currentPoint,
              routeGeometry: routeResult?.geometry ?? const [],
              showUnavailableBanner: false,
              onPointSelected: (_) {},
              fallbackBuilder: (_) => HeritageTripMap(
                isEnRoute: isEnRoute,
                stopCount: trip.booking.stops.length,
                stopPoints: stopPoints,
                routeGeometry:
                    routeResult != null && routeResult.geometry.length >= 2
                        ? routeResult.geometry
                        : null,
                pickupPoint: trip.booking.pickup?.point,
                destinationPoint: trip.booking.destination?.point,
                driverPoint: widget.driverLocationOverride,
                driverHeadingDegrees: widget.driverHeadingOverride,
                currentLocation: currentPoint,
                bottomSheetFraction: defaultSheetSize,
                recenterTrigger: _recenterTrigger,
              ),
            ),
          ),

          // Top-start floating ETA pill (only shown when actual ETA is available)
          if (hasEta)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: palette.line),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.10),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isEnRoute
                              ? (isArabic ? 'الوقت المتبقي' : l10n.timeLeft)
                              : (isArabic ? 'يصل خلال' : l10n.arrivingIn),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          etaValue,
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            height: 1.05,
                            letterSpacing: isArabic ? 0 : -0.5,
                            color: palette.aqua,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // Bottom-end Iris GPS recenter button (no +/− zoom buttons; pinch-to-zoom preserved)
          PositionedDirectional(
            end: 16,
            bottom: MediaQuery.sizeOf(context).height * defaultSheetSize + 14,
            child: Tooltip(
              message: isArabic ? 'موقعي الحالي' : 'Recenter map',
              child: Material(
                color: HeritageHomePalette.light.iris,
                shape: const CircleBorder(),
                elevation: 5,
                shadowColor:
                    HeritageHomePalette.light.iris.withValues(alpha: 0.35),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    setState(() => _recenterTrigger++);
                    if (!_isAutomatedWidgetTest) {
                      ref
                          .read(currentLocationControllerProvider.notifier)
                          .refresh();
                    }
                  },
                  child: const SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.my_location_rounded,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Collapsible Option B Bottom Sheet (.da-sheet)
          DraggableScrollableSheet(
            controller: _sheetController,
            initialChildSize: defaultSheetSize,
            minChildSize: 0.21,
            maxChildSize: 0.78,
            snap: true,
            snapSizes: [0.21, defaultSheetSize, 0.78],
            builder: (context, scrollController) {
              return Container(
                decoration: BoxDecoration(
                  color: palette.bg,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(26),
                  ),
                  border: Border(top: BorderSide(color: palette.line)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 30,
                      offset: const Offset(0, -10),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    // Drag handle
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        final target = _sheetController.size < 0.30
                            ? defaultSheetSize
                            : 0.21;
                        _sheetController.animateTo(
                          target,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 6),
                        child: Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: palette.line,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(20, 2, 20, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Live status pill badge
                            _ActiveStatusPill(
                              label: statusBadgeText,
                              color: statusBadgeColor,
                              isDark: isDark,
                            ),
                            const SizedBox(height: 8),

                            // Heading + subtitle (.da-head)
                            Text(
                              sheetTitle,
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                letterSpacing: isArabic ? 0 : -0.5,
                                height: 1.2,
                                color: palette.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              sheetSubtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: palette.secondary,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Divider(height: 1, color: palette.line),
                            const SizedBox(height: 14),

                            // Split Driver & Vehicle Info Grid (.da-split)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                // Driver column (.da-driver-col)
                                Expanded(
                                  flex: 12,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      Container(
                                        width: 48,
                                        height: 48,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: palette.surface,
                                            width: 2,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: const Color(0xFF242233)
                                                  .withValues(alpha: 0.14),
                                              blurRadius: 10,
                                              offset: const Offset(0, 3),
                                            ),
                                          ],
                                        ),
                                        child: const HeritageDriverAvatar(
                                          size: 44,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              trip.driver.name,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w800,
                                                height: 1.2,
                                                color: palette.ink,
                                              ),
                                            ),
                                            const SizedBox(height: 5),
                                            _ActiveDriverRatingPill(
                                              rating: trip.driver.rating,
                                              palette: palette,
                                              isDark: isDark,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                Container(
                                  width: 1,
                                  height: 68,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  color: palette.line,
                                ),

                                // Vehicle column (.da-vehicle-col)
                                Expanded(
                                  flex: 11,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const HeritagePriusIllustration(
                                        width: 98,
                                        height: 42,
                                      ),
                                      const SizedBox(height: 5),
                                      _ActiveJordanianPlateBadge(
                                        plate: trip.driver.plate,
                                        palette: palette,
                                        isDark: isDark,
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        trip.driver.vehicleName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 1.25,
                                          fontWeight: FontWeight.w600,
                                          color: palette.secondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 16),

                            // Call & Message Iris buttons (.da-actions-pair)
                            Row(
                              children: [
                                Expanded(
                                  child: _HeritageActionPill(
                                    icon: Icons.call_outlined,
                                    label: isArabic ? 'اتصال' : 'Call',
                                    onPressed: () => showComingSoonDialog(
                                      context,
                                      feature: 'Calling your driver',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _HeritageActionPill(
                                    icon: Icons.chat_bubble_outline_rounded,
                                    label: isArabic ? 'رسالة' : 'Message',
                                    onPressed: () => showComingSoonDialog(
                                      context,
                                      feature: 'Driver messaging',
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            // Underlined Cancel ride link on Driver Arrival (.da-cancel-link)
                            if (!isEnRoute) ...[
                              const SizedBox(height: 8),
                              Center(
                                child: TextButton(
                                  key: const ValueKey(
                                    'cancel-active-trip-button',
                                  ),
                                  onPressed: () => _cancelTrip(context, ref),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 36),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                  ),
                                  child: Text(
                                    isArabic ? 'إلغاء الرحلة' : 'Cancel ride',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.secondary,
                                      decoration: TextDecoration.underline,
                                      decorationColor: palette.secondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            // Unified 2-color Heritage Route Summary Card
                            const SizedBox(height: 14),
                            HeritageRouteSummaryCard(
                              pickupLabel: pickupText,
                              destinationLabel: destText,
                              stopLabels: stopLabels,
                              trailingBadge: formatMoney(trip.finalFare),
                              highlightDestination: isEnRoute,
                            ),

                            // Expandable trip metadata & safety tools
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: palette.surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: palette.line),
                              ),
                              child: Row(
                                children: [
                                  const HeritageCashBanknoteIcon(
                                    width: 28,
                                    height: 24,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          isArabic
                                              ? 'نقداً (للسائق)'
                                              : 'Cash (to driver)',
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: palette.ink,
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: palette.soft,
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            trip.booking.vehicleType?.name ??
                                                'Standard',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: palette.iris,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isEnRoute)
                                    TextButton.icon(
                                      onPressed: () => showComingSoonDialog(
                                        context,
                                        feature: 'Safety tools',
                                      ),
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        minimumSize: const Size(44, 36),
                                      ),
                                      icon: Icon(
                                        Icons.health_and_safety_outlined,
                                        size: 16,
                                        color: palette.secondary,
                                      ),
                                      label: Text(
                                        isArabic
                                            ? 'أدوات السلامة'
                                            : 'Safety tools',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: palette.secondary,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  static Future<void> _cancelTrip(BuildContext context, WidgetRef ref) async {
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final selectedReason = await showHeritageCancellationSheet(
      context: context,
      title: isArabic ? 'إلغاء هذه الرحلة؟' : 'Cancel this ride?',
      message: isArabic
          ? 'سيتم إشعار السائق فوراً.'
          : 'Your driver will be notified immediately.',
      confirmLabel: isArabic ? 'إلغاء الرحلة' : 'Cancel ride',
      keepLabel: isArabic ? 'الإبقاء على الرحلة' : 'Keep ride',
      reasons: riderCancellationReasonOptions,
      localizedReasonLabels: isArabic
          ? const {
              'Changed my mind': 'غيّرت رأيي',
              'Booked by mistake': 'حجزت بالخطأ',
              'Driver took too long': 'تأخر السائق كثيراً',
              'Other reason': 'سبب آخر',
            }
          : const {},
    );
    if (selectedReason == null || !context.mounted) return;
    ref
        .read(activeTripControllerProvider.notifier)
        .setStatus(TripStatus.cancelledByRider);
    if (ref.read(activeTripControllerProvider)?.status ==
            TripStatus.cancelledByRider &&
        context.mounted) {
      context.go('/rider/home');
    }
  }
}

class _ActiveStatusPill extends StatelessWidget {
  const _ActiveStatusPill({
    required this.label,
    required this.color,
    required this.isDark,
  });

  final String label;
  final Color color;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.20 : 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.42 : 0.28),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveDriverRatingPill extends StatelessWidget {
  const _ActiveDriverRatingPill({
    required this.rating,
    required this.palette,
    required this.isDark,
  });

  final double rating;
  final HeritageHomePalette palette;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: const Color(0xFFF5B400).withValues(alpha: isDark ? 0.22 : 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: const Color(0xFFF5B400).withValues(alpha: 0.42),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.star_rounded,
            size: 14,
            color: Color(0xFFF5B400),
          ),
          const SizedBox(width: 3),
          Text(
            rating.toStringAsFixed(1),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: palette.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveJordanianPlateBadge extends StatelessWidget {
  const _ActiveJordanianPlateBadge({
    required this.plate,
    required this.palette,
    required this.isDark,
  });

  final String plate;
  final HeritageHomePalette palette;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: palette.ink, width: 1.8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.08),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6.2),
          child: IntrinsicHeight(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 24,
                  color: isDark
                      ? const Color(0xFF393268)
                      : HeritageHomePalette.light.ink,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: const Text(
                    'JO',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: Colors.white,
                      height: 1.0,
                    ),
                  ),
                ),
                Container(width: 1.3, color: palette.ink),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        plate,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: palette.ink,
                          height: 1.1,
                          fontFeatures: const [
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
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

class _HeritageActionPill extends StatelessWidget {
  const _HeritageActionPill({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18, color: Colors.white),
        label: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: HeritageHomePalette.light.iris,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }
}

class _TerminalTripView extends StatelessWidget {
  const _TerminalTripView({
    required this.title,
    required this.message,
    required this.onHome,
    this.status = TripStatus.cancelledByRider,
    this.pickupLabel,
    this.destinationLabel,
    this.stopLabels = const [],
    this.routeBadge,
    this.primaryLabel,
  });

  final String title;
  final String message;
  final VoidCallback onHome;
  final TripStatus status;
  final String? pickupLabel;
  final String? destinationLabel;
  final List<String> stopLabels;
  final String? routeBadge;
  final String? primaryLabel;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final isCancelled = status != TripStatus.completed;
    return Scaffold(
      backgroundColor: palette.bg,
      body: HeritageTripEndedView(
        title: title,
        message: message,
        isCancelled: isCancelled,
        pickupLabel: pickupLabel,
        destinationLabel: destinationLabel,
        stopLabels: stopLabels,
        routeBadge: routeBadge,
        primaryLabel:
            primaryLabel ?? (isArabic ? 'العودة للرئيسية' : 'Return home'),
        onPrimary: onHome,
      ),
    );
  }
}
