import 'dart:async';

import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/fare_lock_recovery.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/rider_booking_search.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/providers/rider_notification_preferences.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/repositories/rider_booking_search_repository.dart';
import 'package:ridex/core/repositories/rider_trip_tracking_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/core/providers/place_providers.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/ride_current_location_map.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';
import 'package:ridex/features/history/data/rider_history_summary_repository.dart';
import 'package:ridex/features/history/presentation/providers/rider_history_summary_provider.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_amman_map.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/rider_home/presentation/widgets/home_map_header.dart';
import 'package:ridex/features/rider_home/presentation/widgets/saved_recent_places.dart';

class RiderHomeScreen extends ConsumerStatefulWidget {
  const RiderHomeScreen({super.key});

  @override
  ConsumerState<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends ConsumerState<RiderHomeScreen>
    with WidgetsBindingObserver {
  static const int _maxAutoRetries = 3;

  bool _restoring = false;
  bool _restorationResolved = false;
  String? _restoreMessage;
  String? _restoreMessageAr;
  RiderBookingSearchSnapshot? _resumableBooking;
  String? _attemptedSessionId;
  Timer? _retryTimer;
  int _autoRetryCount = 0;
  int _restorationGeneration = 0;
  bool _navigatedToRecovery = false;
  bool _mapExpanded = false;
  final TransformationController _mapTransformController =
      TransformationController();
  double _zoomScale = 1.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _mapTransformController.addListener(_handleTransformChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreActiveTrip());
  }

  @override
  void dispose() {
    _restorationGeneration++;
    _retryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _mapTransformController
      ..removeListener(_handleTransformChanged)
      ..dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _attemptedSessionId = null;
      _navigatedToRecovery = false;
      _autoRetryCount = 0;
      unawaited(_restoreActiveTrip());
    }
  }

  bool _isLiveRiderSession(SessionState session) {
    final user = session.user;
    return session.status == SessionStatus.authenticated &&
        session.role == RideRole.rider &&
        user != null &&
        !user.isBlocked &&
        isCanonicalTripId(user.id);
  }

  Future<void> _restoreActiveTrip() async {
    if (_restoring || !mounted) return;
    final session = ref.read(sessionControllerProvider);
    final bookingRepository = ref.read(riderBookingSearchRepositoryProvider);
    if (!_isLiveRiderSession(session) ||
        bookingRepository is! RiderActiveBookingDiscoveryRepository) {
      _retryTimer?.cancel();
      _retryTimer = null;
      if (_restoreMessage != null || !_restorationResolved) {
        setState(() {
          _restoreMessage = null;
          _restoreMessageAr = null;
          _restorationResolved = true;
        });
      }
      return;
    }
    final riderId = session.user!.id;
    if (_attemptedSessionId == riderId) return;
    final tripRepository = ref.read(riderTripTrackingRepositoryProvider);
    final generation = ++_restorationGeneration;
    _attemptedSessionId = riderId;
    _restoring = true;
    setState(() {
      _restoreMessage = 'Checking for an active Trip…';
      _restoreMessageAr = 'جارٍ التحقق من وجود رحلة نشطة…';
    });
    try {
      final pendingFare = await ref
          .read(pendingFareLockControllerProvider.notifier)
          .recoverCanonically();
      if (!mounted ||
          generation != _restorationGeneration ||
          ref.read(sessionControllerProvider).user?.id != riderId) {
        return;
      }
      if (pendingFare != null &&
          pendingFare.status != FareLockRecoveryStatus.confirmed) {
        _markUncertain(
          'A previous Booking request needs canonical recovery. Home is not confirmed as clear.',
          messageAr:
              'لديك طلب رحلة سابق يحتاج إلى استعادة الحالة. لم يتم تأكيد فراغ الرئيسية بعد.',
        );
        return;
      }
      if (pendingFare != null) {
        final pendingBooking = await bookingRepository.readBooking(
          bookingRequestId: pendingFare.command.bookingRequestId,
        );
        if (!mounted ||
            generation != _restorationGeneration ||
            ref.read(sessionControllerProvider).user?.id != riderId) {
          return;
        }
        if (pendingBooking == null) {
          _markUncertain(
            'The previous Booking is not yet visible canonically. Retry recovery.',
            messageAr: 'الطلب السابق غير ظاهر بعد. يرجى إعادة المحاولة.',
          );
          return;
        }
        if ({
          RiderBookingSearchStatus.confirmed,
          RiderBookingSearchStatus.searching,
          RiderBookingSearchStatus.matched,
        }.contains(pendingBooking.status)) {
          _showResumableBooking(pendingBooking);
          return;
        }
      }

      final tripDiscovery = tripRepository is RiderActiveTripDiscoveryRepository
          ? tripRepository as RiderActiveTripDiscoveryRepository
          : null;
      final trip =
          tripDiscovery == null ? null : await tripDiscovery.findActiveTrip();
      if (!mounted ||
          generation != _restorationGeneration ||
          ref.read(sessionControllerProvider).user?.id != riderId) {
        return;
      }
      if (trip != null && !trip.isTerminal) {
        if (_navigatedToRecovery) return;
        _navigatedToRecovery = true;
        _retryTimer?.cancel();
        _retryTimer = null;
        _autoRetryCount = 0;
        context.go(
          '/rider/canonical-trip?trip=${Uri.encodeQueryComponent(trip.tripId)}'
          '&booking=${Uri.encodeQueryComponent(trip.bookingRequestId)}&restored=true',
        );
        return;
      }

      final booking =
          await (bookingRepository as RiderActiveBookingDiscoveryRepository)
              .findActiveBooking();
      if (!mounted ||
          generation != _restorationGeneration ||
          ref.read(sessionControllerProvider).user?.id != riderId) {
        return;
      }
      if (booking != null) {
        if (booking.status == RiderBookingSearchStatus.matched &&
            tripRepository is RiderTripTrackingRepository) {
          final assigned = await tripRepository.findByBooking(
            bookingRequestId: booking.bookingRequestId,
          );
          if (!mounted ||
              generation != _restorationGeneration ||
              ref.read(sessionControllerProvider).user?.id != riderId) {
            return;
          }
          if (assigned != null && !assigned.isTerminal) {
            if (_navigatedToRecovery) return;
            _navigatedToRecovery = true;
            _retryTimer?.cancel();
            _retryTimer = null;
            _autoRetryCount = 0;
            context.go(
              '/rider/canonical-trip?trip=${Uri.encodeQueryComponent(assigned.tripId)}'
              '&booking=${Uri.encodeQueryComponent(assigned.bookingRequestId)}&restored=true',
            );
            return;
          }
        }
        _showResumableBooking(booking);
        return;
      }
      setState(() {
        _restoreMessage = null;
        _restoreMessageAr = null;
        _resumableBooking = null;
        _restorationResolved = true;
      });
      _retryTimer?.cancel();
      _retryTimer = null;
      _autoRetryCount = 0;
    } on Object catch (error, _) {
      debugPrint(
        'RiderHomeScreen._restoreActiveTrip failed: ${error.runtimeType}',
      );
      if (mounted &&
          generation == _restorationGeneration &&
          ref.read(sessionControllerProvider).user?.id == riderId) {
        _markUncertain(
          'Active Booking or Trip status is unavailable. Home is not confirmed as clear.',
          messageAr:
              'تعذّر التحقق من حالة الرحلة أو الطلب النشط حالياً. يمكنك المحاولة مجدداً.',
        );
      }
    } finally {
      if (mounted && generation == _restorationGeneration) {
        setState(() => _restoring = false);
        if (ref.read(sessionControllerProvider).user?.id != riderId) {
          _attemptedSessionId = null;
          scheduleMicrotask(_restoreActiveTrip);
        }
      }
    }
  }

  void _showResumableBooking(RiderBookingSearchSnapshot booking) {
    if (!mounted) return;
    _retryTimer?.cancel();
    _retryTimer = null;
    _autoRetryCount = 0;
    setState(() {
      _resumableBooking = booking;
      _restoreMessage = null;
      _restoreMessageAr = null;
      _restorationResolved = true;
    });
  }

  void _dismissResumableBooking() {
    if (!mounted) return;
    setState(() => _resumableBooking = null);
  }

  void _navigateToBooking(String bookingRequestId) {
    if (_navigatedToRecovery || !mounted) return;
    _navigatedToRecovery = true;
    context.go(
      '/rider/cash-searching?booking=${Uri.encodeQueryComponent(bookingRequestId)}&restored=true',
    );
  }

  void _markUncertain(String message, {String? messageAr}) {
    if (!mounted) return;
    setState(() {
      _restoreMessage = message;
      _restoreMessageAr = messageAr;
      _restorationResolved = false;
    });
    _retryTimer?.cancel();
    _retryTimer = null;
    if (_autoRetryCount >= _maxAutoRetries) {
      return;
    }
    _autoRetryCount++;
    final delay = Duration(seconds: 8 * _autoRetryCount);
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (!mounted || _restorationResolved || _restoring) return;
      _attemptedSessionId = null;
      unawaited(_restoreActiveTrip());
    });
  }

  void _handleTransformChanged() {
    final scale = _mapTransformController.value.getMaxScaleOnAxis();
    if ((scale - _zoomScale).abs() > 0.01) {
      setState(() => _zoomScale = scale.clamp(0.8, 2.5));
    }
  }

  void _startNewBooking() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _restorationGeneration++;
    _restoring = false;
    ref.invalidate(placeSelectionControllerProvider);
    ref.invalidate(bookingControllerProvider);
  }

  void _openDestination(RideLocation location) {
    _startNewBooking();
    ref.read(bookingControllerProvider.notifier).setDestination(location);
    context.push('/rider/pickup');
  }

  void _recenterMap() {
    _mapTransformController.value = Matrix4.identity();
    if (_zoomScale != 1.0) {
      setState(() => _zoomScale = 1.0);
    }
    ref.read(currentLocationControllerProvider.notifier).refresh();
  }

  void _zoomBy(double delta) {
    final next = (_zoomScale + delta).clamp(0.9, 2.2);
    _mapTransformController.value = Matrix4.diagonal3Values(next, next, 1.0);
    setState(() => _zoomScale = next);
  }

  void _openExpandedMap() {
    _mapTransformController.value = Matrix4.identity();
    setState(() {
      _zoomScale = 1.0;
      _mapExpanded = true;
    });
  }

  void _closeExpandedMap() {
    setState(() => _mapExpanded = false);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionControllerProvider, (previous, next) {
      if (previous?.user?.id == next.user?.id) return;
      _attemptedSessionId = null;
      _restorationResolved = false;
      _navigatedToRecovery = false;
      _restoreMessage = null;
      _restoreMessageAr = null;
      _resumableBooking = null;
      _autoRetryCount = 0;
      _restorationGeneration++;
      _retryTimer?.cancel();
      _retryTimer = null;
      unawaited(_restoreActiveTrip());
    });
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final session = ref.watch(sessionControllerProvider);
    final booking = ref.watch(bookingControllerProvider);
    final notifications = ref.watch(notificationsControllerProvider);
    final p9Notifications =
        ref.watch(p9EngagementNotificationControllerProvider);
    if (p9Notifications != null &&
        p9Notifications.status == NotificationViewStatus.initial) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            p9Notifications.status == NotificationViewStatus.initial) {
          p9Notifications.load();
        }
      });
    }
    final savedPlacesState = ref.watch(savedPlacesControllerProvider);
    final name = session.user?.name.trim();
    final firstName = name == null || name.isEmpty
        ? (isArabic ? 'الراكب' : 'Rider')
        : name.split(RegExp(r'\s+')).first;
    final showBadge =
        ref.watch(riderNotificationBadgeProvider).valueOrNull ?? true;
    final fallbackUnreadCount =
        notifications.where((item) => !item.isRead).length;

    final userHome = savedPlacesState.places
        .where((p) => p.kind == SavedPlaceKind.home)
        .firstOrNull;
    final userWork = savedPlacesState.places
        .where((p) => p.kind == SavedPlaceKind.work)
        .firstOrNull;
    final useDemoPlaces = !EnvConfig.hasBackendConfig;
    final savedPlaces = <RideLocation?>[
      userHome?.location ?? (useDemoPlaces ? MockData.locations[0] : null),
      userWork?.location ?? (useDemoPlaces ? MockData.locations[1] : null),
    ];
    final extraSavedPlaces = savedPlacesState.places
        .where((p) => !p.isHome && !p.isWork)
        .toList(growable: false);
    final recentPlaces = useDemoPlaces
        ? MockData.locations.skip(1).take(2).toList()
        : ref.watch(riderRecentDestinationsProvider);
    final latestTripAsync = ref.watch(latestRiderHistorySummaryProvider);
    final latestTrip = latestTripAsync.isLoading || latestTripAsync.hasError
        ? null
        : latestTripAsync.valueOrNull;

    final homeScaffold = Scaffold(
      backgroundColor: palette.bg,
      bottomNavigationBar: const RideXBottomNavigation(currentIndex: 0),
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              key: const ValueKey('rider-home-scroll'),
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_resumableBooking != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                      child: Semantics(
                        liveRegion: true,
                        child: Material(
                          key: const ValueKey('rider-home-resume-booking-card'),
                          color: palette.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: palette.iris.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.radar_rounded,
                                      size: 18,
                                      color: palette.iris,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        isArabic
                                            ? 'لديك طلب رحلة قيد البحث'
                                            : 'Active ride search',
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                          color: palette.ink,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  isArabic
                                      ? 'طلبك السابق ما زال بانتظار سائق. يمكنك المتابعة أو تجاهله لبدء رحلة جديدة.'
                                      : 'Your previous booking is still waiting for a driver. Resume it or dismiss to book a new ride.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: palette.secondary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: Wrap(
                                    alignment: WrapAlignment.end,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      TextButton(
                                        key: const ValueKey(
                                          'rider-home-dismiss-booking-cta',
                                        ),
                                        onPressed: _dismissResumableBooking,
                                        child: Text(
                                          isArabic ? 'تجاهل' : 'Dismiss',
                                        ),
                                      ),
                                      FilledButton(
                                        key: const ValueKey(
                                          'rider-home-resume-booking-cta',
                                        ),
                                        onPressed: () => _navigateToBooking(
                                          _resumableBooking!.bookingRequestId,
                                        ),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: palette.iris,
                                          minimumSize: const Size(0, 36),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                        ),
                                        child: Text(
                                          isArabic
                                              ? 'متابعة البحث'
                                              : 'Resume search',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_restoreMessage != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                      child: Semantics(
                        liveRegion: true,
                        child: Material(
                          key: const ValueKey('rider-home-restoration-banner'),
                          color: palette.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: palette.line),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    isArabic
                                        ? (_restoreMessageAr ??
                                            _restoreMessage!)
                                        : _restoreMessage!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: palette.ink,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (_restoring)
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                else
                                  TextButton(
                                    onPressed: () {
                                      _attemptedSessionId = null;
                                      _autoRetryCount = 0;
                                      unawaited(_restoreActiveTrip());
                                    },
                                    child: Text(isArabic ? 'إعادة' : 'Retry'),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (p9Notifications != null)
                    ListenableBuilder(
                      listenable: p9Notifications,
                      builder: (context, _) => HomeMapHeader(
                        firstName: firstName,
                        pickup: booking.pickup,
                        unreadCount: showBadge
                            ? p9Notifications.totalUnreadCount ??
                                p9Notifications.unreadCount
                            : 0,
                        onNotifications: () => context.push('/notifications'),
                        onChangePickup: () => context.push('/rider/pickup'),
                        showCompactMap: false,
                        onPlanRide: () {
                          _startNewBooking();
                          context.push('/rider/destination');
                        },
                      ),
                    )
                  else
                    HomeMapHeader(
                      firstName: firstName,
                      pickup: booking.pickup,
                      unreadCount:
                          showBadge && useDemoPlaces ? fallbackUnreadCount : 0,
                      onNotifications: () => context.push('/notifications'),
                      onChangePickup: () => context.push('/rider/pickup'),
                      showCompactMap: false,
                      onPlanRide: () {
                        _startNewBooking();
                        context.push('/rider/destination');
                      },
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SavedRecentPlaces(
                          savedPlaces: savedPlaces,
                          extraSavedPlaces: extraSavedPlaces,
                          showAddShortcuts: !useDemoPlaces,
                          onAddSavedPlace: () =>
                              context.push('/rider/saved-places'),
                          locations: recentPlaces,
                          onPlaceTap: _openDestination,
                          onViewAll: () {
                            _startNewBooking();
                            context.push('/rider/destination');
                          },
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 14, bottom: 8),
                          child: SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 10,
                              children: [
                                Text(
                                  l10n.aroundYou,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w800,
                                    height: 1.25,
                                    letterSpacing: isArabic ? 0 : -0.5,
                                    color: palette.ink,
                                  ),
                                ),
                                InkWell(
                                  key: const ValueKey('rider-home-expand-map'),
                                  onTap: _openExpandedMap,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      l10n.expandMap,
                                      style:
                                          theme.textTheme.labelLarge?.copyWith(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0,
                                        color: palette.iris,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        GestureDetector(
                          key: const ValueKey('rider-home-map-card'),
                          onTap: _openExpandedMap,
                          child: Container(
                            height: 192,
                            decoration: BoxDecoration(
                              color: palette.mapBg,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: palette.line),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: RideCurrentLocationMap(
                                    borderRadius: 17,
                                    semanticLabel:
                                        'Rider map showing current location',
                                    showConfigurationFallbackNotice: false,
                                    fallbackBuilder: (_) =>
                                        const HeritageAmmanMap(expanded: false),
                                  ),
                                ),
                                PositionedDirectional(
                                  top: 10,
                                  start: 10,
                                  child: IgnorePointer(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: palette.surface,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: palette.line),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color(0x14242233),
                                            offset: Offset(0, 3),
                                            blurRadius: 10,
                                          ),
                                        ],
                                      ),
                                      child: Text(
                                        l10n.yourArea,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0,
                                          color: palette.ink,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                PositionedDirectional(
                                  bottom: 10,
                                  end: 10,
                                  child: Material(
                                    color: palette.surface,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(11),
                                      side: BorderSide(color: palette.line),
                                    ),
                                    elevation: 0,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(11),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color(0x1F242233),
                                            offset: Offset(0, 4),
                                            blurRadius: 12,
                                          ),
                                        ],
                                      ),
                                      child: InkWell(
                                        key: const ValueKey(
                                          'rider-home-recenter-map',
                                        ),
                                        onTap: _recenterMap,
                                        borderRadius: BorderRadius.circular(11),
                                        child: SizedBox(
                                          width: 36,
                                          height: 36,
                                          child: Icon(
                                            Icons.my_location_rounded,
                                            size: 18,
                                            color: palette.iris,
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
                        if (latestTrip != null) ...[
                          const SizedBox(height: 18),
                          _LastTripCard(
                            trip: latestTrip,
                            palette: palette,
                            isArabic: isArabic,
                            onTap: () =>
                                context.push('/history/${latestTrip.tripId}'),
                          ),
                        ],
                        const SizedBox(height: 18),
                        _QuickDestinationsSection(
                          palette: palette,
                          isArabic: isArabic,
                          onSelect: _openDestination,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (!_mapExpanded) return homeScaffold;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeExpandedMap();
      },
      child: Stack(
        children: [
          homeScaffold,
          Positioned.fill(
            child: _ExpandedMapOverlay(
              pickupLabel: booking.pickup == null
                  ? l10n.pickupNotSelected
                  : localizedLocationLabel(booking.pickup!, locale),
              zoomPercent: (_zoomScale * 100).round(),
              transformController: _mapTransformController,
              onClose: _closeExpandedMap,
              onZoomIn: () => _zoomBy(0.25),
              onZoomOut: () => _zoomBy(-0.25),
              onRecenter: _recenterMap,
              onSetPickup: () {
                _closeExpandedMap();
                context.push('/rider/pickup');
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpandedMapOverlay extends StatelessWidget {
  const _ExpandedMapOverlay({
    required this.pickupLabel,
    required this.zoomPercent,
    required this.transformController,
    required this.onClose,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onRecenter,
    required this.onSetPickup,
  });

  final String pickupLabel;
  final int zoomPercent;
  final TransformationController transformController;
  final VoidCallback onClose;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onRecenter;
  final VoidCallback onSetPickup;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final palette = HeritageHomePalette.of(context);
    final locale = Localizations.localeOf(context);
    final isArabic = locale.languageCode == 'ar';
    final safePadding = MediaQuery.paddingOf(context);

    final collapseText = isArabic ? 'تصغير' : 'Collapse';
    final zoomHint = isArabic
        ? 'اسحب للتحريك · قرّب أو +/- للتكبير · $zoomPercent%'
        : 'Drag to pan · Pinch or +/- to zoom · $zoomPercent%';
    final setPickupText =
        isArabic ? 'تعيين نقطة الانطلاق هنا' : 'Set pickup here';

    return Material(
      key: const ValueKey('rider-home-expanded-map-overlay'),
      color: palette.mapBg,
      child: Stack(
        children: [
          Positioned.fill(
            child: RideCurrentLocationMap(
              borderRadius: 0,
              semanticLabel: 'Expanded rider map showing current area',
              showConfigurationFallbackNotice: false,
              fallbackBuilder: (_) => InteractiveViewer(
                transformationController: transformController,
                minScale: 0.9,
                maxScale: 2.2,
                boundaryMargin: const EdgeInsets.all(120),
                child: const HeritageAmmanMap(expanded: true),
              ),
            ),
          ),
          Positioned(
            top: safePadding.top + 14,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: palette.line),
                      boxShadow: palette.controlShadow,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: palette.aqua,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            pickupLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _MapOverlayControlButton(
                  key: const ValueKey('rider-home-map-close'),
                  icon: Icons.close_rounded,
                  color: palette.ink,
                  palette: palette,
                  tooltip: collapseText,
                  onTap: onClose,
                ),
              ],
            ),
          ),
          PositionedDirectional(
            end: 16,
            bottom: safePadding.bottom + 148,
            child: Column(
              children: [
                _MapOverlayControlButton(
                  key: const ValueKey('rider-home-map-zoom-in'),
                  icon: Icons.add_rounded,
                  color: palette.ink,
                  palette: palette,
                  tooltip: isArabic ? 'تكبير' : 'Zoom in',
                  onTap: onZoomIn,
                ),
                const SizedBox(height: 8),
                _MapOverlayControlButton(
                  key: const ValueKey('rider-home-map-zoom-out'),
                  icon: Icons.remove_rounded,
                  color: palette.ink,
                  palette: palette,
                  tooltip: isArabic ? 'تصغير' : 'Zoom out',
                  onTap: onZoomOut,
                ),
                const SizedBox(height: 8),
                _MapOverlayControlButton(
                  key: const ValueKey('rider-home-map-overlay-recenter'),
                  icon: Icons.my_location_rounded,
                  color: palette.iris,
                  palette: palette,
                  tooltip: isArabic ? 'إعادة التمركز' : 'Recenter',
                  onTap: onRecenter,
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                18,
                14,
                18,
                safePadding.bottom + 16,
              ),
              decoration: BoxDecoration(
                color: palette.surface,
                border: Border(top: BorderSide(color: palette.line)),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(22),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1F242233),
                    offset: Offset(0, -8),
                    blurRadius: 28,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${l10n.yourArea} · $pickupLabel',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0,
                                color: palette.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              zoomHint,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: palette.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Material(
                        color: palette.bg,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                          side: BorderSide(color: palette.line),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: const ValueKey('rider-home-map-collapse'),
                          onTap: onClose,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 9,
                            ),
                            child: Text(
                              collapseText,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0,
                                color: palette.ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: palette.iris,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('rider-home-map-set-pickup'),
                        customBorder: const StadiumBorder(),
                        onTap: onSetPickup,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 52),
                          child: Center(
                            child: Text(
                              setPickupText,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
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

class _MapOverlayControlButton extends StatelessWidget {
  const _MapOverlayControlButton({
    super.key,
    required this.icon,
    required this.color,
    required this.palette,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final HeritageHomePalette palette;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          boxShadow: palette.controlShadow,
        ),
        child: Material(
          color: palette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
            side: BorderSide(color: palette.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(icon, size: 20, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

class _LastTripCard extends StatelessWidget {
  const _LastTripCard({
    required this.trip,
    required this.palette,
    required this.isArabic,
    required this.onTap,
  });

  final RiderHistorySummary trip;
  final HeritageHomePalette palette;
  final bool isArabic;
  final VoidCallback onTap;

  String _statusLabel(DriverTripLifecycleStatus status) => switch (status) {
        DriverTripLifecycleStatus.completed =>
          isArabic ? 'مكتملة' : 'Completed',
        DriverTripLifecycleStatus.cancelledByRider ||
        DriverTripLifecycleStatus.cancelledByDriver ||
        DriverTripLifecycleStatus.cancelledByAdmin =>
          isArabic ? 'ملغاة' : 'Cancelled',
        DriverTripLifecycleStatus.failed => isArabic ? 'فشلت' : 'Failed',
        DriverTripLifecycleStatus.inProgress =>
          isArabic ? 'جارية' : 'In progress',
        DriverTripLifecycleStatus.accepted ||
        DriverTripLifecycleStatus.driverArriving ||
        DriverTripLifecycleStatus.driverArrived =>
          isArabic ? 'نشطة' : 'Active',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final destination = trip.destinationLabel?.trim();
    final pickup = trip.pickupLabel?.trim();
    final fareFils = trip.fareFils;
    final fareLabel = fareFils != null && trip.currency == 'JOD'
        ? '${(fareFils / 1000).toStringAsFixed(2)} ${isArabic ? 'د.أ' : 'JOD'}'
        : null;
    final isCancelled =
        trip.status == DriverTripLifecycleStatus.cancelledByRider ||
            trip.status == DriverTripLifecycleStatus.cancelledByDriver ||
            trip.status == DriverTripLifecycleStatus.cancelledByAdmin ||
            trip.status == DriverTripLifecycleStatus.failed;
    final badgeBg =
        isCancelled ? palette.coral.withValues(alpha: 0.14) : palette.soft;
    final badgeInk = isCancelled ? palette.coral : palette.iris;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isArabic ? 'آخر رحلة' : 'Last trip',
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: 16.5,
            fontWeight: FontWeight.w800,
            height: 1.25,
            letterSpacing: isArabic ? 0 : -0.5,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 8),
        Material(
          key: const ValueKey('rider-home-last-trip-card'),
          color: palette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: palette.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: palette.soft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.history_rounded,
                      size: 20,
                      color: palette.iris,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          destination != null && destination.isNotEmpty
                              ? destination
                              : (isArabic ? 'رحلة RideX' : 'RideX Trip'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                          ),
                        ),
                        if (pickup != null && pickup.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            pickup,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12.5,
                              color: palette.secondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: badgeBg,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                _statusLabel(trip.status),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: badgeInk,
                                ),
                              ),
                            ),
                            if (fareLabel != null)
                              Text(
                                fareLabel,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: palette.ink,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: palette.secondary.withValues(alpha: 0.72),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _QuickDestinationSpec {
  const _QuickDestinationSpec({
    required this.keyName,
    required this.icon,
    required this.labelEn,
    required this.labelAr,
    required this.addressEn,
    required this.addressAr,
    required this.latitude,
    required this.longitude,
  });

  final String keyName;
  final IconData icon;
  final String labelEn;
  final String labelAr;
  final String addressEn;
  final String addressAr;
  final double latitude;
  final double longitude;

  RideLocation toLocation({required bool isArabic}) => RideLocation(
        point: LocationPoint(latitude: latitude, longitude: longitude),
        label: isArabic ? labelAr : labelEn,
        address: isArabic ? addressAr : addressEn,
        source: LocationSelectionSource.map,
      );
}

const List<_QuickDestinationSpec> _ammanQuickDestinations = [
  _QuickDestinationSpec(
    keyName: 'abdali-boulevard',
    icon: Icons.location_city_rounded,
    labelEn: 'Abdali Boulevard',
    labelAr: 'بوليفارد العبدلي',
    addressEn: 'Al Abdali, Amman',
    addressAr: 'العبدلي، عمّان',
    latitude: 31.9632,
    longitude: 35.9082,
  ),
  _QuickDestinationSpec(
    keyName: 'taj-mall',
    icon: Icons.shopping_bag_outlined,
    labelEn: 'Taj Mall',
    labelAr: 'تاج مول',
    addressEn: 'Abdoun, Amman',
    addressAr: 'عبدون، عمّان',
    latitude: 31.9410,
    longitude: 35.8878,
  ),
  _QuickDestinationSpec(
    keyName: 'university-of-jordan',
    icon: Icons.school_outlined,
    labelEn: 'University of Jordan',
    labelAr: 'الجامعة الأردنية',
    addressEn: 'Al Jubeiha, Amman',
    addressAr: 'الجبيهة، عمّان',
    latitude: 32.0158,
    longitude: 35.8726,
  ),
  _QuickDestinationSpec(
    keyName: 'queen-alia-airport',
    icon: Icons.flight_takeoff_rounded,
    labelEn: 'Queen Alia Airport',
    labelAr: 'مطار الملكة علياء الدولي',
    addressEn: 'Airport Road, Amman',
    addressAr: 'طريق المطار، عمّان',
    latitude: 31.7226,
    longitude: 35.9932,
  ),
];

class _QuickDestinationsSection extends StatelessWidget {
  const _QuickDestinationsSection({
    required this.palette,
    required this.isArabic,
    required this.onSelect,
  });

  final HeritageHomePalette palette;
  final bool isArabic;
  final ValueChanged<RideLocation> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('rider-home-quick-destinations'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isArabic ? 'وجهات سريعة في عمّان' : 'Quick destinations in Amman',
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: 16.5,
            fontWeight: FontWeight.w800,
            height: 1.25,
            letterSpacing: isArabic ? 0 : -0.5,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _QuickDestinationCard(
                spec: _ammanQuickDestinations[0],
                palette: palette,
                isArabic: isArabic,
                onTap: () => onSelect(_ammanQuickDestinations[0].toLocation(
                  isArabic: isArabic,
                )),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: _QuickDestinationCard(
                spec: _ammanQuickDestinations[1],
                palette: palette,
                isArabic: isArabic,
                onTap: () => onSelect(_ammanQuickDestinations[1].toLocation(
                  isArabic: isArabic,
                )),
              ),
            ),
          ],
        ),
        const SizedBox(height: 11),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _QuickDestinationCard(
                spec: _ammanQuickDestinations[2],
                palette: palette,
                isArabic: isArabic,
                onTap: () => onSelect(_ammanQuickDestinations[2].toLocation(
                  isArabic: isArabic,
                )),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: _QuickDestinationCard(
                spec: _ammanQuickDestinations[3],
                palette: palette,
                isArabic: isArabic,
                onTap: () => onSelect(_ammanQuickDestinations[3].toLocation(
                  isArabic: isArabic,
                )),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _QuickDestinationCard extends StatelessWidget {
  const _QuickDestinationCard({
    required this.spec,
    required this.palette,
    required this.isArabic,
    required this.onTap,
  });

  final _QuickDestinationSpec spec;
  final HeritageHomePalette palette;
  final bool isArabic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      key: ValueKey('rider-home-quick-${spec.keyName}'),
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 92),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: palette.soft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(spec.icon, size: 18, color: palette.iris),
                ),
                const SizedBox(height: 8),
                Text(
                  isArabic ? spec.labelAr : spec.labelEn,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isArabic ? spec.addressAr : spec.addressEn,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    height: 1.3,
                    color: palette.secondary,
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
