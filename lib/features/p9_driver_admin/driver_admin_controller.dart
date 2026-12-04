import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/ride_role.dart';

import 'driver_admin_contract.dart';

enum DriverAdminPhase {
  signedOut,
  loading,
  ready,
  error,
  unauthorized,
  expired
}

enum DriverAdminMode { preview, persisted }

/// Yousuf must override BOTH providers with the authenticated actor and
/// approved adapter, and recreate the scope on account/session changes.
final driverAdminSessionProvider = Provider<String?>((ref) => null);

/// The authenticated composition must override this alongside the repository.
/// Preview is the fail-closed default and never reports a persisted decision.
final driverAdminModeProvider = Provider<DriverAdminMode>(
  (ref) => DriverAdminMode.preview,
);
final driverAdminRepositoryProvider = Provider<DriverAdminRepository>(
  (ref) => const _UnavailableDriverAdminRepository(),
);

final driverAdminControllerProvider =
    ChangeNotifierProvider.autoDispose<DriverAdminController>((ref) {
  final controller = DriverAdminController(
    ref.watch(driverAdminRepositoryProvider),
    mode: ref.watch(driverAdminModeProvider),
  );
  controller.switchSession(ref.watch(driverAdminSessionProvider));
  return controller;
});

class DriverAdminController extends ChangeNotifier {
  DriverAdminController(
    this._repository, {
    this.mode = DriverAdminMode.preview,
  });

  static const pageSize = 10;
  final DriverAdminRepository _repository;
  final DriverAdminMode mode;
  DriverAdminMode get effectiveMode =>
      _repository is PreviewDriverAdminRepository
          ? DriverAdminMode.preview
          : mode;
  int _epoch = 0;
  bool _disposed = false;
  String? _actorId;
  bool isBusy = false;

  DriverAdminPhase phase = DriverAdminPhase.signedOut;
  AppUser? actor;
  DriverProfileView? profile;
  DriverApprovalStatus applicationStatus = DriverApprovalStatus.pending;
  List<DriverApplicationView> applications = const [];
  List<DriverAdminTripView> trips = const [];
  List<DriverAdminCashView> cashPayments = const [];
  DriverAdminTripView? selectedTrip;
  DriverAdminCursor? nextApplicationCursor;
  DriverAdminCursor? nextTripCursor;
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
    cashPayments = const [];
    selectedTrip = null;
    nextApplicationCursor = null;
    nextTripCursor = null;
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
    applicationStatus = DriverApprovalStatus.pending;
    _clear();
    phase = _actorId == null
        ? DriverAdminPhase.signedOut
        : DriverAdminPhase.loading;
    notifyListeners();
    if (_actorId != null) {
      load();
    }
  }

  void _fail(DriverAdminFailure reason) {
    _clear();
    phase = switch (reason) {
      DriverAdminFailure.expired => DriverAdminPhase.expired,
      DriverAdminFailure.unauthorized => DriverAdminPhase.unauthorized,
      _ => DriverAdminPhase.error,
    };
    notifyListeners();
  }

  void _actionFailed(DriverAdminFailure reason) {
    if (reason == DriverAdminFailure.expired ||
        reason == DriverAdminFailure.unauthorized) {
      _fail(reason);
      return;
    }
    isBusy = false;
    actionError = switch (reason) {
      DriverAdminFailure.stale =>
        'Application changed. Refresh before reviewing again.',
      DriverAdminFailure.validation =>
        'Check the decision and rejection reason.',
      DriverAdminFailure.conflict =>
        'Decision was rejected or already reviewed.',
      DriverAdminFailure.notFound => 'The requested record is unavailable.',
      _ => 'Request failed. Try again.',
    };
    notifyListeners();
  }

  bool _validApplications(
    List<DriverApplicationView> items,
    DriverApprovalStatus status,
  ) =>
      items.every(
        (a) =>
            a.driver.role == RideRole.driver &&
            a.status == status &&
            a.version > 0,
      );

  bool _validTrips(List<DriverAdminTripView> items, String id, bool admin) =>
      admin || items.every((t) => t.driverId == id);

  bool _cursorAdvances(DriverAdminCursor prior, DriverAdminCursor? next) =>
      next == null ||
      next.createdAt.isBefore(prior.createdAt) ||
      (next.createdAt.isAtSameMomentAs(prior.createdAt) &&
          next.id.compareTo(prior.id) < 0);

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

      DriverProfileView? nextProfile;
      List<DriverApplicationView> nextApplications = const [];
      List<DriverAdminCashView> nextCash = const [];
      DriverAdminCursor? applicationCursor;

      if (nextActor.role == RideRole.driver) {
        final result = await _repository.readDriverProfile(id);
        if (!_owns(epoch, id)) {
          return;
        }
        if (result is DriverAdminDenied<DriverProfileView>) {
          _fail(result.reason);
          return;
        }
        nextProfile = (result as DriverAdminSuccess<DriverProfileView>).value;
        if (nextProfile.driver.id != id ||
            nextProfile.driver.role != RideRole.driver) {
          _fail(DriverAdminFailure.unauthorized);
          return;
        }
      } else {
        final apps = await _repository.readApplications(
          id,
          status: applicationStatus,
          limit: pageSize,
        );
        if (!_owns(epoch, id)) {
          return;
        }
        if (apps is DriverAdminDenied<DriverAdminPage<DriverApplicationView>>) {
          _fail(apps.reason);
          return;
        }
        final page =
            (apps as DriverAdminSuccess<DriverAdminPage<DriverApplicationView>>)
                .value;
        if (!_validApplications(page.items, applicationStatus)) {
          _fail(DriverAdminFailure.unavailable);
          return;
        }
        nextApplications = page.items;
        applicationCursor = page.nextCursor;

        final cash = await _repository.readCashPayments(id);
        if (!_owns(epoch, id)) {
          return;
        }
        if (cash is DriverAdminDenied<List<DriverAdminCashView>>) {
          _fail(cash.reason);
          return;
        }
        nextCash =
            (cash as DriverAdminSuccess<List<DriverAdminCashView>>).value;
      }

      final tripsResult = await _repository.readTrips(id, limit: pageSize);
      if (!_owns(epoch, id)) {
        return;
      }
      if (tripsResult
          is DriverAdminDenied<DriverAdminPage<DriverAdminTripView>>) {
        _fail(tripsResult.reason);
        return;
      }
      final tripPage = (tripsResult
              as DriverAdminSuccess<DriverAdminPage<DriverAdminTripView>>)
          .value;
      if (!_validTrips(tripPage.items, id, nextActor.role == RideRole.admin)) {
        _fail(DriverAdminFailure.unauthorized);
        return;
      }
      actor = nextActor;
      profile = nextProfile;
      applications = List.unmodifiable(nextApplications);
      trips = List.unmodifiable(tripPage.items);
      cashPayments = List.unmodifiable(nextCash);
      nextApplicationCursor = applicationCursor;
      nextTripCursor = tripPage.nextCursor;
      phase = DriverAdminPhase.ready;
      notifyListeners();
    } catch (_) {
      if (_owns(epoch, id)) {
        _fail(DriverAdminFailure.unavailable);
      }
    }
  }

  Future<void> setApplicationStatus(DriverApprovalStatus status) async {
    if (applicationStatus == status ||
        !isAdmin ||
        phase != DriverAdminPhase.ready ||
        isBusy) {
      return;
    }
    applicationStatus = status;
    applications = const [];
    nextApplicationCursor = null;
    notifyListeners();
    final id = _actorId!;
    final epoch = _epoch;
    isBusy = true;
    notifyListeners();
    try {
      final result = await _repository.readApplications(
        id,
        status: status,
        limit: pageSize,
      );
      if (!_owns(epoch, id) || applicationStatus != status) {
        return;
      }
      if (result is DriverAdminDenied<DriverAdminPage<DriverApplicationView>>) {
        _actionFailed(result.reason);
        return;
      }
      final page =
          (result as DriverAdminSuccess<DriverAdminPage<DriverApplicationView>>)
              .value;
      if (!_validApplications(page.items, status)) {
        _fail(DriverAdminFailure.unavailable);
        return;
      }
      applications = List.unmodifiable(page.items);
      nextApplicationCursor = page.nextCursor;
      isBusy = false;
      notifyListeners();
    } catch (_) {
      if (_owns(epoch, id)) {
        _actionFailed(DriverAdminFailure.unavailable);
      }
    }
  }

  Future<void> loadMoreApplications() async {
    final id = _actorId;
    final cursor = nextApplicationCursor;
    if (id == null ||
        cursor == null ||
        !isAdmin ||
        phase != DriverAdminPhase.ready ||
        isBusy) {
      return;
    }
    final epoch = _epoch;
    final status = applicationStatus;
    isBusy = true;
    actionError = null;
    notifyListeners();
    try {
      final result = await _repository.readApplications(
        id,
        status: status,
        cursor: cursor,
        limit: pageSize,
      );
      if (!_owns(epoch, id) || status != applicationStatus) {
        return;
      }
      if (result is DriverAdminDenied<DriverAdminPage<DriverApplicationView>>) {
        _actionFailed(result.reason);
        return;
      }
      final page =
          (result as DriverAdminSuccess<DriverAdminPage<DriverApplicationView>>)
              .value;
      if (!_validApplications(page.items, status) ||
          !_cursorAdvances(cursor, page.nextCursor)) {
        _fail(DriverAdminFailure.unavailable);
        return;
      }
      final known = applications.map((a) => a.driver.id).toSet();
      applications = List.unmodifiable([
        ...applications,
        ...page.items.where((a) => !known.contains(a.driver.id)),
      ]);
      nextApplicationCursor = page.nextCursor;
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
    final cursor = nextTripCursor;
    if (id == null ||
        cursor == null ||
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
        id,
        cursor: cursor,
        limit: pageSize,
      );
      if (!_owns(epoch, id)) {
        return;
      }
      if (result is DriverAdminDenied<DriverAdminPage<DriverAdminTripView>>) {
        _actionFailed(result.reason);
        return;
      }
      final page =
          (result as DriverAdminSuccess<DriverAdminPage<DriverAdminTripView>>)
              .value;
      if (!_validTrips(page.items, id, isAdmin) ||
          !_cursorAdvances(cursor, page.nextCursor)) {
        _fail(DriverAdminFailure.unavailable);
        return;
      }
      final known = trips.map((t) => t.id).toSet();
      trips = List.unmodifiable([
        ...trips,
        ...page.items.where((t) => !known.contains(t.id)),
      ]);
      nextTripCursor = page.nextCursor;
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
    String driverId,
    DriverApprovalStatus decision, {
    String? rejectionReason,
  }) async {
    final id = _actorId;
    if (id == null ||
        !isAdmin ||
        phase != DriverAdminPhase.ready ||
        isBusy ||
        decision == DriverApprovalStatus.pending) {
      return false;
    }
    final reasonError = decision == DriverApprovalStatus.rejected
        ? validateRejectionReason(rejectionReason)
        : null;
    if (reasonError != null) {
      actionError = reasonError;
      notifyListeners();
      return false;
    }
    final matching = applications.where((a) => a.driver.id == driverId);
    if (matching.isEmpty) {
      return false;
    }
    final previous = matching.first;
    final epoch = _epoch;
    isBusy = true;
    actionError = null;
    actionMessage = null;
    notifyListeners();
    try {
      final result = await _repository.reviewApplication(
        id,
        driverId,
        previous.version,
        decision,
        rejectionReason: decision == DriverApprovalStatus.rejected
            ? rejectionReason?.trim()
            : null,
      );
      if (!_owns(epoch, id)) {
        return false;
      }
      if (result is DriverAdminDenied<DriverApplicationView>) {
        _actionFailed(result.reason);
        return false;
      }
      final review =
          (result as DriverAdminSuccess<DriverApplicationView>).value;
      if (review.driver.id != driverId ||
          review.driver.role != RideRole.driver ||
          review.status != decision ||
          review.version <= previous.version) {
        _fail(DriverAdminFailure.unavailable);
        return false;
      }
      applications = List.unmodifiable([
        for (final item in applications)
          if (item.driver.id != driverId) item,
        if (decision == applicationStatus) review,
      ]);
      isBusy = false;
      actionMessage = effectiveMode == DriverAdminMode.persisted
          ? 'Decision saved successfully.'
          : 'Preview decision recorded. It was not saved to the server.';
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
    String driverId,
  ) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
  @override
  Future<DriverAdminResult<DriverAdminPage<DriverApplicationView>>>
      readApplications(
    String adminId, {
    required DriverApprovalStatus status,
    required int limit,
    DriverAdminCursor? cursor,
  }) async =>
          const DriverAdminDenied(DriverAdminFailure.unavailable);
  @override
  Future<DriverAdminResult<DriverApplicationView>> reviewApplication(
    String adminId,
    String driverId,
    int expectedVersion,
    DriverApprovalStatus decision, {
    String? rejectionReason,
  }) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
  @override
  Future<DriverAdminResult<DriverAdminPage<DriverAdminTripView>>> readTrips(
    String actorId, {
    required int limit,
    DriverAdminCursor? cursor,
  }) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
  @override
  Future<DriverAdminResult<DriverAdminTripView>> readTrip(
    String actorId,
    String tripId,
  ) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
  @override
  Future<DriverAdminResult<List<DriverAdminCashView>>> readCashPayments(
    String adminId,
  ) async =>
      const DriverAdminDenied(DriverAdminFailure.unavailable);
}
