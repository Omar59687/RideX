import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/payment_method.dart';
import 'package:ridex/core/models/place_selection_state.dart';
import 'package:ridex/core/models/route_models.dart';
import 'package:ridex/core/models/vehicle_type.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/route_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/google_maps_attribution.dart';
import 'package:ridex/core/widgets/ride_location_selection_map.dart';
import 'package:ridex/core/widgets/route_status_panel.dart';
import 'package:ridex/core/widgets/vehicle_type_card.dart';
import 'package:ridex/features/booking/presentation/providers/rider_payment_selection_provider.dart';
import 'package:ridex/features/booking/presentation/widgets/heritage_route_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

class VehicleTypeSelectionScreen extends ConsumerStatefulWidget {
  const VehicleTypeSelectionScreen({super.key});

  @override
  ConsumerState<VehicleTypeSelectionScreen> createState() =>
      _VehicleTypeSelectionScreenState();
}

class _VehicleTypeSelectionScreenState
    extends ConsumerState<VehicleTypeSelectionScreen> {
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  bool _showCurrentLocation = false;
  int _recenterTrigger = 0;

  @override
  void dispose() {
    _sheetController.dispose();
    super.dispose();
  }

  double _estimatedFare(VehicleType vehicle, RouteResult? routeResult) {
    if (routeResult == null) return vehicle.baseFare;
    final km = routeResult.distanceMeters / 1000.0;
    final mins = routeResult.durationSeconds / 60.0;
    final rateMultiplier = switch (vehicle.id) {
      'economy' => 0.28,
      'standard' || 'comfort' => 0.36,
      'premium' || 'xl' => 0.52,
      _ => 0.34,
    };
    final computed = vehicle.baseFare + (km * rateMultiplier) + (mins * 0.04);
    return double.parse(computed.toStringAsFixed(2));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final palette = HeritageHomePalette.of(context);
    final draft = ref.watch(bookingControllerProvider);
    final route = ref.watch(routeControllerProvider);
    final currentPoint = _showCurrentLocation
        ? ref.watch(currentLocationControllerProvider).point
        : null;
    final routeResult = route.resultFor(draft);
    final vehicle = draft.vehicleType;
    // P6-05: feature-local method selection. Defaults to cash; Card is
    // selectable as a method only. The fare screen derives from this state
    // instead of an unrelated hardcoded display value, and a selection change
    // re-quotes through the normal draft-update path.
    final paymentSelection = ref.watch(riderPaymentSelectionProvider);
    final isRouteReady =
        draft.isRoutingReady && routeResult != null && vehicle != null;

    return Scaffold(
      backgroundColor: palette.bg,
      body: Stack(
        children: [
          Positioned.fill(
            child: RideLocationSelectionMap(
              activeEndpoint: LocationEndpoint.destination,
              pickup: draft.pickup,
              destination: draft.destination,
              currentLocation: currentPoint,
              routeGeometry: routeResult?.geometry ?? const [],
              showUnavailableBanner: false,
              onPointSelected: (_) {},
              fallbackBuilder: (_) => HeritageRouteMap(
                pickup: draft.pickup,
                destination: draft.destination,
                stops: draft.stops,
                currentLocation: currentPoint,
                recenterTrigger: _recenterTrigger,
              ),
            ),
          ),

          // Top-start back button (no +/− zoom buttons; pinch-to-zoom preserved)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _HeritageMapCircleButton(
                    tooltip: l10n.back,
                    icon: Icons.arrow_back_rounded,
                    color: palette.ink,
                    palette: palette,
                    onPressed: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/rider/pickup');
                      }
                    },
                  ),
                  _HeritageMapCircleButton(
                    key: const ValueKey('vehicle-current-location'),
                    tooltip: isArabic ? 'موقعي الحالي' : 'Show my location',
                    icon: Icons.my_location_rounded,
                    color: palette.iris,
                    palette: palette,
                    onPressed: () async {
                      setState(() {
                        _showCurrentLocation = true;
                        _recenterTrigger++;
                      });
                      await ref
                          .read(currentLocationControllerProvider.notifier)
                          .refresh();
                    },
                  ),
                ],
              ),
            ),
          ),

          // Collapsible Heritage Option B bottom sheet
          DraggableScrollableSheet(
            controller: _sheetController,
            initialChildSize: 0.72,
            minChildSize: 0.34,
            maxChildSize: 0.90,
            snap: true,
            snapSizes: const [0.34, 0.72, 0.90],
            builder: (context, scrollController) {
              return Container(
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
                child: Column(
                  children: [
                    // Drag handle
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        final currentSize = _sheetController.size;
                        final target = currentSize < 0.5 ? 0.64 : 0.34;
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
                        key: const ValueKey('vehicle-selection-scroll'),
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(18, 2, 18, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                          Text(
                            isArabic
                                ? 'المسار واختيار المركبة'
                                : 'Route & Vehicle Selection',
                            style: TextStyle(
                              fontSize: 18.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: isArabic ? 0 : -0.2,
                              color: palette.ink,
                            ),
                          ),
                          const SizedBox(height: 10),
                          _HeritageRouteSummaryCard(
                            draft: draft,
                            routeResult: routeResult,
                            locale: locale,
                            palette: palette,
                          ),
                          if (route.status == RouteStatus.loading ||
                              route.status == RouteStatus.failure) ...[
                            const SizedBox(height: 10),
                            RouteStatusPanel(
                              state: route,
                              onRetry: () => ref
                                  .read(routeControllerProvider.notifier)
                                  .retry(),
                            ),
                          ],
                          const SizedBox(height: 10),
                          for (final item in MockData.vehicleTypes) ...[
                            VehicleTypeCard(
                              key: ValueKey('vehicle-${item.id}'),
                              vehicle: item,
                              selected: vehicle?.id == item.id,
                              compact: MediaQuery.sizeOf(context).height < 700,
                              estimatedFareJod:
                                  _estimatedFare(item, routeResult),
                              onTap: () => ref
                                  .read(bookingControllerProvider.notifier)
                                  .setVehicleType(item),
                            ),
                            const SizedBox(height: 6),
                          ],
                          const SizedBox(height: 4),
                          const Center(child: GoogleMapsAttribution()),
                        ],
                      ),
                    ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _HeritagePaymentSelector(
                              selected: paymentSelection,
                              isArabic: isArabic,
                              palette: palette,
                              onSelected: (method) => ref
                                  .read(riderPaymentSelectionProvider.notifier)
                                  .select(method),
                            ),
                            const SizedBox(height: 10),
                            _HeritageConfirmCta(
                              key: const ValueKey('confirm-vehicle-button'),
                              label: _confirmLabel(
                                vehicle: vehicle,
                                isArabic: isArabic,
                              ),
                              enabled: isRouteReady,
                              palette: palette,
                              onPressed: isRouteReady
                                  ? () => context.push('/rider/fare')
                                  : null,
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

  String _confirmLabel({
    required VehicleType? vehicle,
    required bool isArabic,
  }) {
    if (vehicle == null) {
      return isArabic ? 'اختر فئة المركبة' : 'Choose a ride';
    }
    return isArabic ? 'تأكيد ${vehicle.name}' : 'Confirm ${vehicle.name}';
  }
}

class _HeritageMapCircleButton extends StatelessWidget {
  const _HeritageMapCircleButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.palette,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final HeritageHomePalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.surface,
        shape: CircleBorder(
          side: BorderSide(color: palette.line),
        ),
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: 0.14),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, size: 20, color: color),
          ),
        ),
      ),
    );
  }
}

class _HeritageRouteSummaryCard extends StatelessWidget {
  const _HeritageRouteSummaryCard({
    required this.draft,
    required this.routeResult,
    required this.locale,
    required this.palette,
  });

  final BookingDraft draft;
  final RouteResult? routeResult;
  final Locale locale;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    final isArabic = locale.languageCode == 'ar';
    final pickupLabel = draft.pickup != null
        ? localizedLocationLabel(draft.pickup!, locale)
        : (isArabic ? 'موقع الانطلاق' : 'Pickup location');
    final pickupSub = draft.pickup != null
        ? localizedLocationAddress(draft.pickup!, locale)
        : null;
    final destLabel = draft.destination != null
        ? localizedLocationLabel(draft.destination!, locale)
        : (isArabic ? 'الوجهة' : 'Destination');
    final destSub = draft.destination != null
        ? localizedLocationAddress(draft.destination!, locale)
        : null;

    final distanceLabel = routeResult != null
        ? '${(routeResult!.distanceMeters / 1000).toStringAsFixed(1)} '
            '${isArabic ? 'كم' : 'km'}'
        : (isArabic ? '-- كم' : '-- km');
    final durationMinutes = routeResult != null
        ? (routeResult!.durationSeconds / 60).round().clamp(1, 999)
        : null;
    final durationLabel = durationMinutes != null
        ? '~ $durationMinutes ${isArabic ? 'د' : 'min'}'
        : (isArabic ? '-- د' : '-- min');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: palette.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _RoutePointRow(
                  icon: Icon(
                    Icons.location_on_rounded,
                    size: 16,
                    color: palette.coral,
                  ),
                  title: pickupLabel,
                  subtitle: pickupSub,
                  palette: palette,
                ),
                for (var i = 0; i < draft.stops.length; i++) ...[
                  const SizedBox(height: 6),
                  _RoutePointRow(
                    icon: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: palette.surface,
                        border: Border.all(color: palette.iris, width: 1.5),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: palette.iris,
                        ),
                      ),
                    ),
                    title: localizedLocationLabel(draft.stops[i], locale),
                    palette: palette,
                  ),
                ],
                const SizedBox(height: 6),
                _RoutePointRow(
                  icon: Icon(
                    Icons.location_on_rounded,
                    size: 16,
                    color: palette.aqua,
                  ),
                  title: destLabel,
                  subtitle: destSub,
                  palette: palette,
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsetsDirectional.only(start: 10),
            padding: const EdgeInsetsDirectional.only(start: 10),
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: palette.line),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.route_rounded, size: 13, color: palette.iris),
                    const SizedBox(width: 4),
                    Text(
                      distanceLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 13,
                      color: palette.secondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      durationLabel,
                      style: TextStyle(
                        fontSize: 12,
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
    );
  }
}

class _RoutePointRow extends StatelessWidget {
  const _RoutePointRow({
    required this.icon,
    required this.title,
    required this.palette,
    this.subtitle,
  });

  final Widget icon;
  final String title;
  final String? subtitle;
  final HeritageHomePalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: SizedBox(width: 16, height: 16, child: Center(child: icon)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: palette.ink,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: palette.secondary,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeritagePaymentSelector extends StatelessWidget {
  const _HeritagePaymentSelector({
    required this.selected,
    required this.isArabic,
    required this.palette,
    required this.onSelected,
  });

  final PaymentMethod selected;
  final bool isArabic;
  final HeritageHomePalette palette;
  final ValueChanged<PaymentMethod> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _HeritagePaymentPill(
                semanticsKey: const ValueKey('cash-payment-option'),
                icon: Icons.payments_outlined,
                title: isArabic ? 'نقداً' : 'Cash',
                subtitle: isArabic ? 'الدفع للسائق' : 'Pay driver',
                selected: selected == PaymentMethod.cash,
                palette: palette,
                onTap: () => onSelected(PaymentMethod.cash),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _HeritagePaymentPill(
                semanticsKey: const ValueKey('card-payment-option'),
                icon: Icons.credit_card_outlined,
                title: isArabic ? 'بطاقة' : 'Card',
                subtitle: isArabic ? 'غير متاح للدفع' : 'Unavailable',
                selected: selected == PaymentMethod.card,
                palette: palette,
                onTap: () => onSelected(PaymentMethod.card),
              ),
            ),
          ],
        ),
        if (selected == PaymentMethod.card) ...[
          const SizedBox(height: 6),
          Text(
            isArabic
                ? 'معالجة الدفع بالبطاقة غير متاحة حالياً في هذا الإصدار. الدفع النقدي فقط هو المدعوم.'
                : 'Real card payment processing is not available in this build. Selecting Card records a booking payment method only and does not charge a card.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: palette.secondary,
            ),
          ),
        ],
      ],
    );
  }
}

class _HeritagePaymentPill extends StatelessWidget {
  const _HeritagePaymentPill({
    required this.semanticsKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final Key semanticsKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: semanticsKey,
      button: true,
      selected: selected,
      label: selected
          ? '$title, selected payment method'
          : '$title, payment method',
      child: Material(
        color: selected ? palette.soft : palette.surface,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: selected ? palette.iris : palette.line,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: selected ? palette.iris : palette.secondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: palette.ink,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: palette.secondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: palette.iris,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeritageConfirmCta extends StatelessWidget {
  const _HeritageConfirmCta({
    super.key,
    required this.label,
    required this.enabled,
    required this.palette,
    required this.onPressed,
  });

  final String label;
  final bool enabled;
  final HeritageHomePalette palette;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: enabled
              ? HeritageHomePalette.light.iris
              : palette.line.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(999),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: HeritageHomePalette.light.iris
                        .withValues(alpha: 0.28),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(999),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: enabled ? Colors.white : palette.secondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
