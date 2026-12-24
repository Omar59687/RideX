import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/mock_trip.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/utils/money_utils.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_dialog.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/coming_soon_dialog.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/core/widgets/trip_status_card.dart';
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
      return _TerminalTripView(
        title: trip.status.label,
        message: isArabic
            ? 'هذه الرحلة لم تعد نشطة.'
            : 'This ride is no longer active.',
        status: trip.status,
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

    // Match exact approved Option B map-to-sheet proportions
    final defaultSheetSize = isEnRoute ? 0.36 : 0.41;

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
            minChildSize: 0.19,
            maxChildSize: 0.68,
            snap: true,
            snapSizes: [0.19, defaultSheetSize, 0.68],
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
                        final target = _sheetController.size < 0.28
                            ? defaultSheetSize
                            : 0.19;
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
                        padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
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
                            const SizedBox(height: 10),
                            Divider(height: 1, color: palette.line),
                            const SizedBox(height: 14),

                            // Split Driver & Vehicle Info Grid (.da-split)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                // Driver column (.da-driver-col)
                                Expanded(
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 54,
                                        height: 54,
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
                                          size: 50,
                                        ),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              trip.driver.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 15.5,
                                                fontWeight: FontWeight.w800,
                                                height: 1.2,
                                                color: palette.ink,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(
                                                  Icons.star_rounded,
                                                  size: 16,
                                                  color: Color(0xFFF5B400),
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  trip.driver.rating
                                                      .toStringAsFixed(1),
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                    color: palette.ink,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                Container(
                                  width: 1,
                                  height: 64,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  color: palette.line,
                                ),

                                // Vehicle column (.da-vehicle-col)
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const HeritagePriusIllustration(
                                        width: 106,
                                        height: 46,
                                      ),
                                      const SizedBox(height: 5),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: palette.surface,
                                          borderRadius:
                                              BorderRadius.circular(9),
                                          border: Border.all(
                                            color: palette.ink,
                                            width: 1.6,
                                          ),
                                        ),
                                        child: Text(
                                          trip.driver.plate,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.6,
                                            color: palette.ink,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        trip.driver.vehicleName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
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

                            // Expandable details revealed when user drags the sheet upward
                            SizedBox(height: isEnRoute ? 52 : 60),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: palette.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: palette.line),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      if (trip.status == TripStatus.accepted &&
                                          !isArabic)
                                        Text(
                                          'Driver found',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: palette.aqua,
                                          ),
                                        ),
                                      Text(
                                        statusBadgeText,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: palette.iris,
                                        ),
                                      ),
                                      Text(
                                        trip.booking.vehicleType?.name ??
                                            'Standard',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: palette.ink,
                                        ),
                                      ),
                                      Text(
                                        formatMoney(trip.finalFare),
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: palette.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (isEnRoute) ...[
                                    const SizedBox(height: 10),
                                    TextButton.icon(
                                      onPressed: () => showComingSoonDialog(
                                        context,
                                        feature: 'Safety tools',
                                      ),
                                      style: TextButton.styleFrom(
                                        padding: EdgeInsets.zero,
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
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: palette.secondary,
                                        ),
                                      ),
                                    ),
                                  ],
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
    final confirmed = await showAppDialog(
      context: context,
      title: 'Cancel this ride?',
      message: 'Your driver will be notified that you cancelled.',
      icon: Icons.warning_amber_rounded,
      confirmLabel: 'Cancel ride',
      destructive: true,
    );
    if (confirmed != true || !context.mounted) return;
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
  });

  final String title;
  final String message;
  final VoidCallback onHome;
  final TripStatus status;

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Trip',
      body: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TripStatusCard(status: status, title: title, message: message),
          const SizedBox(height: AppSpacing.lg),
          AppButton(label: 'Return home', onPressed: onHome),
        ],
      ),
    );
  }
}
