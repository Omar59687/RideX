import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';

import 'driver_admin_contract.dart';

enum DriverAdminPhase { signedOut, loading, ready, error, expired }

/// Production route owner must override both providers together using the
/// authenticated server/session identity and Yousuf's approved adapter.
final driverAdminSessionProvider = Provider<String?>((ref) => null);
final driverAdminRepositoryProvider = Provider<DriverAdminRepository>(
  (ref) => const _UnavailableDriverAdminRepository(),
);
final driverAdminControllerProvider =
    ChangeNotifierProvider.autoDispose<DriverAdminController>((ref) {
  final controller = DriverAdminController(ref.watch(driverAdminRepositoryProvider));
  controller.switchSession(ref.watch(driverAdminSessionProvider));
  return controller;
});

class DriverAdminController extends ChangeNotifier {
  DriverAdminController(this._repository);

  static const pageSize = 10;
  final DriverAdminRepository _repository;
  int _epoch = 0;
  bool _disposed = false;
  String? _actorId;
  bool isBusy = false;

  DriverAdminPhase phase = DriverAdminPhase.signedOut;
  AppUser? actor;
  DriverProfileView? profile;
  List<DriverApplicationView> applications = const [];
  List<DriverAdminTripView> trips = const [];
  DriverAdminTripView? selectedTrip;
  int? nextApplicationOffset;
  int? nextTripOffset;
  String? actionError;
  String? actionMessage;

  bool get isAdmin => actor?.role == RideRole.admin;
  bool _owns(int epoch, String id) =>
      !_disposed && _epoch == epoch && _actorId == id;

  void _clear() {
    actor = null;
    profile = null;
    applications = const [];
    trips = const [];
    selectedTrip = null;
    nextApplicationOffset = null;
    nextTripOffset = null;
    actionError = null;
    actionMessage = null;
    isBusy = false;
  }

  void switchSession(String? actorId) {
    if (_disposed) {
      return;
    }
    ++_epoch;
    _actorId = actorId?.trim().isNotEmpty == true ? actorId!.trim() : null;
    _clear();
    phase = _actorId == null ? DriverAdminPhase.signedOut : DriverAdminPhase.loading;
    notifyListeners();
    if (_actorId != null) {
      load();
    }
  }

  void _fail(DriverAdminFailure reason) {
    _clear();
    phase = switch (reason) {
      DriverAdminFailure.expired || DriverAdminFailure.unauthorized =>
        DriverAdminPhase.expired,
      _ => DriverAdminPhase.error,
    };
    notifyListeners();
  }

  void _actionFailed(DriverAdminFailure reason) {
    if (reason == DriverAdminFailure.expired ||
        reason == DriverAdminFailure.unauthorized) {
      _fail(reason);
    } else {
      isBusy = false;
      actionError = switch (reason) {
        DriverAdminFailure.conflict => 'Decision rejected or already reviewed.',
        DriverAdminFailure.notFound => 'The requested record is unavailable.',
        _ => 'Request failed. Try again.',
      };
      notifyListeners();
    }
  }

  Future<void> load() async {
    final id = _actorId;
    if (id == null || _disposed) {
      return;
    }
    final epoch = ++_epoch;
    _clear();
    phase = DriverAdminPhase.loading;
    notifyListeners();
    try {
      final actorResult = await _repository.readActor(id);
      if (!_owns(epoch, id)) {
        return;
      }
      if (actorResult is DriverAdminDenied<AppUser>) {
        _fail(actorResult.reason);
        return;
      }
      final nextActor = (actorResult as DriverAdminSuccess<AppUser>).value;
      if (!isAllowedDriverAdminActor(nextActor, id)) {
        _fail(DriverAdminFailure.unauthorized);
        return;
      }
      DriverProfileView? driverProfile;
      List<DriverApplicationView> nextApplications = const [];
      int? appOffset;
      if (nextActor.role == RideRole.driver) {
        final result = await _repository.readDriverProfile(id);
        if (!_owns(epoch, id)) {
        return;
      }
        if (result is DriverAdminDenied<DriverProfileView>) {
          _fail(result.reason);
          return;
        }
        driverProfile = (result as DriverAdminSuccess<DriverProfileView>).value;
        if (driverProfile.driver.id != id ||
            driverProfile.driver.role != RideRole.driver) {
          _fail(DriverAdminFailure.unauthorized);
          return;
        }
      } else {
        final result = await _repository.readApplications(
            id, offset: 0, limit: pageSize);
        if (!_owns(epoch, id)) {
        return;
      }
        if (result is DriverAdminDenied<DriverAdminPage<DriverApplicationView>>) {
          _fail(result.reason);
          return;
        }
        final page = (result as DriverAdminSuccess<
            DriverAdminPage<DriverApplicationView>>).value;
        if (page.items.any((a) => a.driver.role != RideRole.driver)) {
          _fail(DriverAdminFailure.unauthorized);
          return;
        }
        nextApplications = page.items;
        appOffset = page.nextOffset;
      }
      final result = await _repository.readTrips(
          id, offset: 0, limit: pageSize);
      if (!_owns(epoch, id)) {
        return;
      }
      if (result is DriverAdminDenied<DriverAdminPage<DriverAdminTripView>>) {
        _fail(result.reason);
        return;
      }
      final page = (result as DriverAdminSuccess<
          DriverAdminPage<DriverAdminTripView>>).value;
      if (nextActor.role == RideRole.driver &&
          page.items.any((t) => t.driverId != id)) {
        _fail(DriverAdminFailure.unauthorized);
        return;
      }
      actor = nextActor;
      profile = driverProfile;
      applications = List.unmodifiable(nextApplications);
      nextApplicationOffset = appOffset;
      trips = List.unmodifiable(page.items);
      nextTripOffset = page.nextOffset;
      phase = DriverAdminPhase.ready;
      notifyListeners();
    } catch (_) {
      if (_owns(epoch, id)) {
        _fail(DriverAdminFailure.unavailable);
      }
    }
  }

  Future<void> loadMoreApplications() async {
    final id = _actorId;
    final offset = nextApplicationOffset;
    if (id == null ||
        offset == null ||
        !isAdmin ||
        phase != DriverAdminPhase.ready ||
        isBusy) {
      return;
    }
    final epoch = _epoch;
    isBusy = true;
    actionError = null;
    notifyListeners();
    try {
      final result = await _repository.readApplications(
          id, offset: offset, limit: pageSize);
      if (!_owns(epoch, id)) {
        return;
      }
      if (result is DriverAdminDenied<DriverAdminPage<DriverApplicationView>>) {
        _actionFailed(result.reason);
        return;
      }
      final page = (result as DriverAdminSuccess<
          DriverAdminPage<DriverApplicationView>>).value;
      if (page.items.any((a) => a.driver.role != RideRole.driver)) {
        _fail(DriverAdminFailure.unauthorized);
        return;
      }
      final known = applications.map((a) => a.driver.id).toSet();
      applications = List.unmodifiable([
        ...applications,
        ...page.items.where((a) => !known.contains(a.driver.id)),
      ]);
      nextApplicationOffset = page.nextOffset;
      isBusy = false;
      notifyListeners();
    } catch (_) {
      if (_owns(epoch, id)) {
        _actionFailed(DriverAdminFailure.unavailable);
      }
    }
  }

  Future<void> loadMoreTrips() async {
    final id = _actorId;
    final offset = nextTripOffset;
    if (id == null ||
        offset == null ||
        phase != DriverAdminPhase.ready ||
        isBusy) {
      return;
    }
    final epoch = _epoch;
    isBusy = true;
    actionError = null;
    notifyListeners();
    try {
      final result = await _repository.readTrips(
          id, offset: offset, limit: pageSize);
      if (!_owns(epoch, id)) {
        return;
      }
      if (result is DriverAdminDenied<DriverAdminPage<DriverAdminTripView>>) {
        _actionFailed(result.reason);
        return;
      }
      final page = (result as DriverAdminSuccess<
          DriverAdminPage<DriverAdminTripView>>).value;
      if (!isAdmin && page.items.any((t) => t.driverId != id)) {
        _fail(DriverAdminFailure.unauthorized);
        return;
      }
      final known = trips.map((t) => t.id).toSet();
      trips = List.unmodifiable([
        ...trips,
        ...page.items.where((t) => !known.contains(t.id)),
      ]);
      nextTripOffset = page.nextOffset;
      isBusy = false;
      notifyListeners();
    } catch (_) {
      if (_owns(epoch, id)) {
        _actionFailed(DriverAdminFailure.unavailable);
      }
    }
  }

  Future<void> openTrip(String tripId) async {
    final id = _actorId;
    if (id == null || phase != DriverAdminPhase.ready || isBusy) {
      return;
    }
    final epoch = _epoch;
    isBusy = true;
    selectedTrip = null;
    actionError = null;
    notifyListeners();
    try {
      final result = await _repository.readTrip(id, tripId);
      if (!_owns(epoch, id)) {
        return;
      }
      if (result is DriverAdminDenied<DriverAdminTripView>) {
        _actionFailed(result.reason);
        return;
      }
      final trip = (result as DriverAdminSuccess<DriverAdminTripView>).value;
      if (trip.id != tripId || (!isAdmin && trip.driverId != id)) {
        _fail(DriverAdminFailure.unauthorized);
        return;
      }
      selectedTrip = trip;
      isBusy = false;
      notifyListeners();
    } catch (_) {
      if (_owns(epoch, id)) {
        _actionFailed(DriverAdminFailure.unavailable);
      }
    }
  }

  Future<bool> reviewDriver(
      String driverId, DriverApprovalStatus decision) async {
    final id = _actorId;
    if (id == null ||
        !isAdmin ||
        phase != DriverAdminPhase.ready ||
        isBusy ||
        decision == DriverApprovalStatus.pending) {
      return false;
    }
    final current = applications.where((a) => a.driver.id == driverId);
    if (current.isEmpty ||
        current.first.status != DriverApprovalStatus.pending) {
      return false;
    }
    final epoch = _epoch;
    isBusy = true;
    actionError = null;
    actionMessage = null;
    notifyListeners();
    try {
      final result = await _repository.reviewApplication(id, driverId, decision);
      if (!_owns(epoch, id)) {
        return false;
      }
      if (result is DriverAdminDenied<DriverApplicationView>) {
        _actionFailed(result.reason);
        return false;
      }
      final review = (result as DriverAdminSuccess<DriverApplicationView>).value;
      if (review.driver.id != driverId ||
          review.driver.role != RideRole.driver ||
          review.status != decision) {
        _fail(DriverAdminFailure.unauthorized);
        return false;
      }
      applications = List.unmodifiable([
        for (final item in applications)
          item.driver.id == driverId ? review : item,
      ]);
      isBusy = false;
      actionMessage = 'Local decision recorded (not sent to the server).';
      notifyListeners();
      return true;
    } catch (_) {
      if (_owns(epoch, id)) {
        _actionFailed(DriverAdminFailure.unavailable);
      }
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_epoch;
    _clear();
    super.dispose();
  }
}

final class _UnavailableDriverAdminRepository implements DriverAdminRepository {
  const _UnavailableDriverAdminRepository();
  @override
  Future<DriverAdminResult<AppUser>> readActor(String actorId) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
  @override
  Future<DriverAdminResult<DriverProfileView>> readDriverProfile(
          String driverId) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
  @override
  Future<DriverAdminResult<DriverAdminPage<DriverApplicationView>>>
      readApplications(String adminId,
          {required int offset, required int limit}) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
  @override
  Future<DriverAdminResult<DriverApplicationView>> reviewApplication(
          String adminId, String driverId, DriverApprovalStatus decision) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
  @override
  Future<DriverAdminResult<DriverAdminPage<DriverAdminTripView>>> readTrips(
          String actorId, {required int offset, required int limit}) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
  @override
  Future<DriverAdminResult<DriverAdminTripView>> readTrip(
          String actorId, String tripId) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
}
