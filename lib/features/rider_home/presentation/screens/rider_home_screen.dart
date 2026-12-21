import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/fare_lock_recovery.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/providers/place_providers.dart';
import 'package:ridex/core/providers/rider_trip_tracking_providers.dart';
import 'package:ridex/core/providers/rider_booking_integration_providers.dart';
import 'package:ridex/core/repositories/rider_booking_search_repository.dart';
import 'package:ridex/core/models/rider_booking_search.dart';
import 'package:ridex/core/repositories/rider_trip_tracking_repository.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/ride_x_bottom_navigation.dart';
import 'package:ridex/features/rider_home/presentation/widgets/home_map_header.dart';
import 'package:ridex/features/rider_home/presentation/widgets/saved_recent_places.dart';
import 'package:ridex/features/rider_home/data/saved_places_store.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_controller.dart';

class RiderHomeScreen extends ConsumerStatefulWidget {
  const RiderHomeScreen({super.key});

  @override
  ConsumerState<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends ConsumerState<RiderHomeScreen>
    with WidgetsBindingObserver {
  bool _restoring = false;
  bool _restorationResolved = false;
  String? _restoreMessage;
  String? _attemptedSessionId;
  Timer? _retryTimer;
  bool _navigatedToRecovery = false;
  bool _notificationsLoadScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreActiveTrip());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _attemptedSessionId = null;
      _restorationResolved = false;
      _navigatedToRecovery = false;
      unawaited(_restoreActiveTrip());
    }
  }

  Future<void> _restoreActiveTrip() async {
    if (_restoring || !mounted) return;
    final session = ref.read(sessionControllerProvider);
    final riderId = session.status == SessionStatus.authenticated &&
            session.role == RideRole.rider
        ? session.user?.id
        : null;
    if (riderId == null || _attemptedSessionId == riderId) return;
    final tripRepository = ref.read(riderTripTrackingRepositoryProvider);
    final bookingRepository = ref.read(riderBookingSearchRepositoryProvider);
    if (bookingRepository is! RiderActiveBookingDiscoveryRepository) {
      _markUncertain(
          'Active Booking status is unavailable. Home is not confirmed as clear.');
      return;
    }
    _attemptedSessionId = riderId;
    _restoring = true;
    setState(() => _restoreMessage = 'Checking for an active Trip…');
    try {
      final pendingFare = await ref
          .read(pendingFareLockControllerProvider.notifier)
          .recoverCanonically();
      if (!mounted || ref.read(sessionControllerProvider).user?.id != riderId) {
        return;
      }
      if (pendingFare != null &&
          pendingFare.status != FareLockRecoveryStatus.confirmed) {
        _markUncertain(
            'A previous Booking request needs canonical recovery. Home is not confirmed as clear.');
        return;
      }
      if (pendingFare != null) {
        final pendingBooking = await bookingRepository.readBooking(
          bookingRequestId: pendingFare.command.bookingRequestId,
        );
        if (!mounted ||
            ref.read(sessionControllerProvider).user?.id != riderId) {
          return;
        }
        if (pendingBooking == null) {
          _markUncertain(
              'The previous Booking is not yet visible canonically. Retry recovery.');
          return;
        }
        if ({
          RiderBookingSearchStatus.confirmed,
          RiderBookingSearchStatus.searching,
          RiderBookingSearchStatus.matched,
        }.contains(pendingBooking.status)) {
          _navigateToBooking(pendingBooking.bookingRequestId);
          return;
        }
      }
      final tripDiscovery = tripRepository is RiderActiveTripDiscoveryRepository
          ? tripRepository as RiderActiveTripDiscoveryRepository
          : null;
      final trip =
          tripDiscovery == null ? null : await tripDiscovery.findActiveTrip();
      if (!mounted || ref.read(sessionControllerProvider).user?.id != riderId) {
        return;
      }
      if (trip != null && !trip.isTerminal) {
        if (_navigatedToRecovery) return;
        _navigatedToRecovery = true;
        context.go(
          '/rider/canonical-trip?trip=${Uri.encodeQueryComponent(trip.tripId)}'
          '&booking=${Uri.encodeQueryComponent(trip.bookingRequestId)}&restored=true',
        );
        return;
      }
      final booking =
          await (bookingRepository as RiderActiveBookingDiscoveryRepository)
              .findActiveBooking();
      if (!mounted || ref.read(sessionControllerProvider).user?.id != riderId) {
        return;
      }
      if (booking != null) {
        if (booking.status == RiderBookingSearchStatus.matched &&
            tripRepository is RiderTripTrackingRepository) {
          final assigned = await tripRepository.findByBooking(
              bookingRequestId: booking.bookingRequestId);
          if (!mounted ||
              ref.read(sessionControllerProvider).user?.id != riderId) {
            return;
          }
          if (assigned != null && !assigned.isTerminal) {
            if (_navigatedToRecovery) return;
            _navigatedToRecovery = true;
            context.go(
              '/rider/canonical-trip?trip=${Uri.encodeQueryComponent(assigned.tripId)}'
              '&booking=${Uri.encodeQueryComponent(assigned.bookingRequestId)}&restored=true',
            );
            return;
          }
        }
        _navigateToBooking(booking.bookingRequestId);
        return;
      }
      setState(() {
        _restoreMessage = null;
        _restorationResolved = true;
      });
      _retryTimer?.cancel();
      _retryTimer = null;
    } on Object {
      if (mounted && ref.read(sessionControllerProvider).user?.id == riderId) {
        _markUncertain(
            'Active Booking or Trip status is unavailable. Home is not confirmed as clear.');
      }
    } finally {
      if (mounted) {
        setState(() => _restoring = false);
        if (ref.read(sessionControllerProvider).user?.id != riderId) {
          _attemptedSessionId = null;
          scheduleMicrotask(_restoreActiveTrip);
        }
      }
    }
  }

  void _navigateToBooking(String bookingRequestId) {
    if (_navigatedToRecovery || !mounted) return;
    _navigatedToRecovery = true;
    context.go(
      '/rider/cash-searching?booking=${Uri.encodeQueryComponent(bookingRequestId)}&restored=true',
    );
  }

  void _markUncertain(String message) {
    if (!mounted) return;
    setState(() {
      _restoreMessage = message;
      _restorationResolved = false;
    });
    _retryTimer ??= Timer.periodic(const Duration(seconds: 8), (_) {
      if (!mounted || _restorationResolved || _restoring) return;
      _attemptedSessionId = null;
      unawaited(_restoreActiveTrip());
    });
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _startNewBooking(WidgetRef ref) {
    ref.invalidate(placeSelectionControllerProvider);
    ref.invalidate(bookingControllerProvider);
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    ref.listen(sessionControllerProvider, (previous, next) {
      if (previous?.user?.id == next.user?.id) return;
      _attemptedSessionId = null;
      _restorationResolved = false;
      _navigatedToRecovery = false;
      _restoreMessage = null;
      unawaited(_restoreActiveTrip());
    });
    final session = ref.watch(sessionControllerProvider);
    final booking = ref.watch(bookingControllerProvider);
    final riderId = session.user?.id ?? '';
    final savedPlaces = ref.watch(savedPlacesProvider(riderId));
    final engagementNotifications =
        ref.watch(p9EngagementNotificationControllerProvider);
    if (engagementNotifications != null &&
        engagementNotifications.status == NotificationViewStatus.initial &&
        !_notificationsLoadScheduled) {
      _notificationsLoadScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _notificationsLoadScheduled = false;
        if (mounted &&
            engagementNotifications.status == NotificationViewStatus.initial) {
          unawaited(engagementNotifications.load());
        }
      });
    }
    final name = session.user?.name.trim();
    final firstName = name == null || name.isEmpty
        ? 'Rider'
        : name.split(RegExp(r'\s+')).first;

    if (!_restorationResolved) {
      return AppScaffold(
        title: 'Restoring your ride',
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_restoreMessage ?? 'Checking your active Booking or Trip…'),
            const SizedBox(height: AppSpacing.md),
            if (_restoring) const CircularProgressIndicator(),
            if (!_restoring && _restoreMessage != null)
              TextButton(
                onPressed: () {
                  _attemptedSessionId = null;
                  unawaited(_restoreActiveTrip());
                },
                child: const Text('Retry'),
              ),
          ]),
        ),
      );
    }
    return AppScaffold(
      showBack: false,
      padding: EdgeInsets.zero,
      maxContentWidth: 720,
      bottomNavigationBar: const RideXBottomNavigation(currentIndex: 0),
      body: ListView(
        key: const ValueKey('rider-home-scroll'),
        children: [
          if (_restoreMessage != null)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(children: [
                Expanded(child: Text(_restoreMessage!)),
                if (!_restoring)
                  TextButton(
                    onPressed: () {
                      _attemptedSessionId = null;
                      unawaited(_restoreActiveTrip());
                    },
                    child: const Text('Retry'),
                  ),
              ]),
            ),
          if (engagementNotifications == null)
            HomeMapHeader(
              firstName: firstName,
              pickup: booking.pickup,
              unreadCount: 0,
              onNotifications: () => context.push('/rider/notifications'),
              onPlanRide: () {
                _startNewBooking(ref);
                context.push('/rider/destination');
              },
            )
          else
            ListenableBuilder(
              listenable: engagementNotifications,
              builder: (context, _) => HomeMapHeader(
                firstName: firstName,
                pickup: booking.pickup,
                unreadCount: engagementNotifications.totalUnreadCount ??
                    engagementNotifications.unreadCount,
                onNotifications: () => context.push('/rider/notifications'),
                onPlanRide: () {
                  _startNewBooking(ref);
                  context.push('/rider/destination');
                },
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xl,
              AppSpacing.lg,
              AppSpacing.xxl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SavedRecentPlaces(
                  locations: savedPlaces.valueOrNull ?? const [],
                  isLoading: savedPlaces.isLoading,
                  hasError: savedPlaces.hasError,
                  onRetry: () => ref.invalidate(savedPlacesProvider(riderId)),
                  onPlaceTap: (location) {
                    _startNewBooking(ref);
                    ref
                        .read(bookingControllerProvider.notifier)
                        .setDestination(location);
                    context.push('/rider/pickup');
                  },
                  onViewAll: () {
                    _startNewBooking(ref);
                    context.push('/rider/destination');
                  },
                ),
                const SizedBox(height: AppSpacing.xl),
                OutlinedButton.icon(
                  key: const ValueKey('rider-canonical-payment-entry'),
                  onPressed: () => context.push('/rider/canonical-payment'),
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Latest completed Cash Trip payment'),
                ),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  key: const ValueKey('rider-p9-notifications-entry'),
                  onPressed: () => context.push('/rider/notifications'),
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: const Text('Persistent notifications'),
                ),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  key: const ValueKey('rider-p9-rating-history-entry'),
                  onPressed: () => context.push('/rider/ratings'),
                  icon: const Icon(Icons.star_outline),
                  label: const Text('Trip rating history'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
