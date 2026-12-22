import 'package:go_router/go_router.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';

enum _RoutePolicy {
  public,
  passwordRecovery,
  rider,
  driver,
  admin,
  shared,
  applicationStatus,
  blocked,
  profileError,
  unknown,
}

String? redirectForSession(
  GoRouterState state,
  SessionState session, {
  bool hasVerifiedRecoveryAuthority = false,
}) {
  return redirectForLocation(
    state.matchedLocation,
    session,
    hasVerifiedRecoveryAuthority: hasVerifiedRecoveryAuthority,
  );
}

String? redirectForLocation(
  String location,
  SessionState session, {
  bool? backendConfigured,
  bool hasVerifiedRecoveryAuthority = false,
}) {
  final policy = _policyForLocation(location);

  if (policy == _RoutePolicy.passwordRecovery) {
    if (hasVerifiedRecoveryAuthority) return null;
    if (session.status == SessionStatus.authenticated && session.role != null) {
      return locationForRole(session.role!);
    }
    return '/sign-in';
  }

  if (session.status == SessionStatus.loading) {
    // Keep public auth forms mounted during a submission so errors can render.
    return policy == _RoutePolicy.public ? null : '/';
  }

  if (session.status == SessionStatus.unauthenticated) {
    return policy == _RoutePolicy.public ? null : '/sign-in';
  }

  if (session.status == SessionStatus.profileError) {
    return policy == _RoutePolicy.profileError ? null : '/profile-error';
  }

  if (session.status == SessionStatus.blocked) {
    return policy == _RoutePolicy.blocked ? null : '/account-blocked';
  }

  if (session.status == SessionStatus.driverPending ||
      session.status == SessionStatus.driverRejected) {
    return policy == _RoutePolicy.applicationStatus
        ? null
        : '/driver/application';
  }

  final role = session.role;
  if (role == null) return '/profile-error';
  final home = locationForRole(role);

  if (role == RideRole.rider &&
      (backendConfigured ?? EnvConfig.hasBackendConfig)) {
    if (location == '/notifications') return '/rider/notifications';
    if (location == '/rider/searching' || location == '/rider/trip') {
      return home;
    }
    if (location == '/rider/completed' || location == '/rider/rating') {
      return '/history';
    }
  }

  return switch (policy) {
    _RoutePolicy.public ||
    _RoutePolicy.passwordRecovery ||
    _RoutePolicy.applicationStatus ||
    _RoutePolicy.blocked ||
    _RoutePolicy.profileError ||
    _RoutePolicy.unknown =>
      home,
    _RoutePolicy.rider => role == RideRole.rider ? null : home,
    _RoutePolicy.driver => role == RideRole.driver ? null : home,
    _RoutePolicy.admin => role == RideRole.admin ? null : home,
    _RoutePolicy.shared => null,
  };
}

_RoutePolicy _policyForLocation(String location) {
  if (location == '/reset-password') return _RoutePolicy.passwordRecovery;
  if (_publicLocations.contains(location)) return _RoutePolicy.public;
  if (_riderLocations.contains(location)) return _RoutePolicy.rider;
  if (_driverLocations.contains(location)) return _RoutePolicy.driver;
  if (_riderP9Locations.contains(location) ||
      _isP9RatingSubmissionLocation(location)) {
    return _RoutePolicy.rider;
  }
  if (_driverP9Locations.contains(location)) return _RoutePolicy.driver;
  if (_sharedLocations.contains(location) || _isTripDetailsLocation(location)) {
    return _RoutePolicy.shared;
  }
  if (_isAdminSupportDetail(location)) return _RoutePolicy.admin;
  if (_isRiderPaymentStatusLocation(location)) return _RoutePolicy.rider;

  return switch (location) {
    '/admin' ||
    '/admin/operations' ||
    '/admin/payments' ||
    '/admin/trips' ||
    '/admin/finances' =>
      _RoutePolicy.admin,
    '/admin/driver-admin' ||
    '/admin/manage' ||
    '/admin/riders' ||
    '/admin/drivers' ||
    '/admin/applications' ||
    '/admin/account' ||
    '/admin/support' ||
    '/admin/reports' ||
    '/admin/settings' ||
    '/admin/audit' =>
      _RoutePolicy.admin,
    '/driver/admin' => _RoutePolicy.driver,
    '/driver/application' => _RoutePolicy.applicationStatus,
    '/account-blocked' => _RoutePolicy.blocked,
    '/profile-error' => _RoutePolicy.profileError,
    _ => _RoutePolicy.unknown,
  };
}

bool _isAdminSupportDetail(String location) {
  const prefix = '/admin/support/';
  final id =
      location.startsWith(prefix) ? location.substring(prefix.length) : '';
  return RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
      .hasMatch(id);
}

bool _isTripDetailsLocation(String location) {
  return location.startsWith('/history/') &&
      location.length > '/history/'.length;
}

bool _isRiderPaymentStatusLocation(String location) {
  const prefix = '/rider/payment-status/';
  return location.startsWith(prefix) && location.length > prefix.length;
}

bool _isP9RatingSubmissionLocation(String location) {
  const prefix = '/rider/rating/';
  final tripId =
      location.startsWith(prefix) ? location.substring(prefix.length) : '';
  return tripId.isNotEmpty && !tripId.contains('/');
}

const _publicLocations = {
  '/',
  '/onboarding',
  '/welcome',
  '/sign-in',
  '/sign-up',
  '/forgot-password',
  '/verify-otp',
};

const _riderLocations = {
  '/rider/home',
  '/rider/saved-places',
  '/rider/canonical-payment',
  '/rider/pickup',
  '/rider/destination',
  '/rider/vehicle',
  '/rider/fare',
  '/rider/payment-method',
  '/rider/confirmation',
  '/rider/searching',
  '/rider/cash-searching',
  '/rider/canonical-trip',
  '/rider/trip',
  '/rider/completed',
  '/rider/rating',
  '/rider/profile',
  '/rider/profile-help',
  '/rider/become-driver',
};

const _driverLocations = {
  '/driver/canonical-discovery',
  '/driver/home',
  '/driver/profile',
  '/driver/settings',
  '/driver/support',
  '/driver/request',
  '/driver/arrival',
  '/driver/trip',
  '/driver/canonical-trip',
  '/driver/completed',
  '/driver/earnings',
};

const _riderP9Locations = {
  '/rider/notifications',
  '/rider/ratings',
};

const _driverP9Locations = {
  '/driver/notifications',
  '/driver/ratings',
};

const _sharedLocations = {
  '/history',
  '/notifications',
  '/settings',
};

String locationForRole(RideRole role) {
  return switch (role) {
    RideRole.rider => '/rider/home',
    RideRole.driver => '/driver/home',
    RideRole.admin => '/admin',
  };
}

String nextTripRouteForRole(RideRole role) {
  return switch (role) {
    RideRole.rider => '/rider/trip',
    RideRole.driver => '/driver/trip',
    RideRole.admin => '/admin',
  };
}
