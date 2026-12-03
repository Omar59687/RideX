import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/app_user.dart';

import 'rider_profile_help_contract.dart';

enum RiderWorkspacePhase { signedOut, loading, ready, error, expired }

/// Feature-local composition. The integration owner supplies an authenticated
/// session ID and a real adapter later; no production route consumes the fake.
final riderWorkspaceSessionProvider = Provider<String?>((ref) => null);

final riderProfileHelpRepositoryProvider = Provider<RiderProfileHelpRepository>(
  (ref) => const _UnavailableRiderProfileHelpRepository(),
);

final riderWorkspaceProvider =
    ChangeNotifierProvider.autoDispose<RiderWorkspaceController>((ref) {
  final controller = RiderWorkspaceController(
    ref.watch(riderProfileHelpRepositoryProvider),
  );
  controller.switchSession(ref.watch(riderWorkspaceSessionProvider));
  return controller;
});

class RiderWorkspaceController extends ChangeNotifier {
  RiderWorkspaceController(this._repository);

  final RiderProfileHelpRepository _repository;
  String? _session;
  int _epoch = 0;
  bool _disposed = false;
  bool _busy = false;

  RiderWorkspacePhase phase = RiderWorkspacePhase.signedOut;
  AppUser? profile;
  List<RiderHelpRequest> requests = const [];
  RiderHelpRequest? selectedRequest;
  String? actionError;

  bool get isBusy => _busy;

  void switchSession(String? riderId) {
    if (_disposed) return;
    _epoch++;
    _session = riderId;
    profile = null;
    requests = const [];
    selectedRequest = null;
    actionError = null;
    _busy = false;
    phase = riderId == null ? RiderWorkspacePhase.signedOut : RiderWorkspacePhase.loading;
    notifyListeners();
    if (riderId != null) load();
  }

  bool _owns(int epoch, String riderId) =>
      !_disposed && _epoch == epoch && _session == riderId;

  void _fail(RiderFeatureFailure reason) {
    profile = null;
    requests = const [];
    selectedRequest = null;
    _busy = false;
    actionError = null;
    phase = reason == RiderFeatureFailure.expired ||
            reason == RiderFeatureFailure.unauthorized
        ? RiderWorkspacePhase.expired
        : RiderWorkspacePhase.error;
    notifyListeners();
  }

  Future<void> load() async {
    final riderId = _session;
    if (riderId == null || _disposed) return;
    final epoch = ++_epoch;
    profile = null;
    requests = const [];
    selectedRequest = null;
    actionError = null;
    _busy = false;
    phase = RiderWorkspacePhase.loading;
    notifyListeners();
    try {
      final profileResult = await _repository.readProfile(riderId);
      if (!_owns(epoch, riderId)) return;
      if (profileResult is RiderFailure<AppUser>) {
        _fail(profileResult.reason);
        return;
      }
      final user = (profileResult as RiderSuccess<AppUser>).value;
      if (!isEligibleRider(user, riderId)) {
        _fail(RiderFeatureFailure.unauthorized);
        return;
      }
      final listResult = await _repository.readHelp(riderId);
      if (!_owns(epoch, riderId)) return;
      if (listResult is RiderFailure<List<RiderHelpRequest>>) {
        _fail(listResult.reason);
        return;
      }
      final list = (listResult as RiderSuccess<List<RiderHelpRequest>>).value;
      if (list.any((item) => item.riderId != riderId)) {
        _fail(RiderFeatureFailure.unauthorized);
        return;
      }
      profile = user;
      requests = List.unmodifiable(list);
      phase = RiderWorkspacePhase.ready;
      notifyListeners();
    } catch (_) {
      if (_owns(epoch, riderId)) _fail(RiderFeatureFailure.unavailable);
    }
  }

  Future<bool> editProfile(RiderProfileEdit edit) async {
    if (edit.nameError != null) {
      actionError = edit.nameError;
      notifyListeners();
      return false;
    }
    final riderId = _session;
    if (phase != RiderWorkspacePhase.ready || riderId == null || _busy) return false;
    final epoch = _epoch;
    _busy = true;
    actionError = null;
    notifyListeners();
    try {
      final result = await _repository.editProfile(riderId, edit);
      if (!_owns(epoch, riderId)) return false;
      if (result is RiderFailure<AppUser>) {
        _handleActionFailure(result.reason);
        return false;
      }
      final updated = (result as RiderSuccess<AppUser>).value;
      if (!isEligibleRider(updated, riderId)) {
        _fail(RiderFeatureFailure.unauthorized);
        return false;
      }
      profile = updated;
      _busy = false;
      notifyListeners();
      return true;
    } catch (_) {
      if (_owns(epoch, riderId)) _handleActionFailure(RiderFeatureFailure.unavailable);
      return false;
    }
  }

  Future<bool> createHelp(RiderHelpDraft draft) async {
    if (draft.subjectError != null || draft.messageError != null) {
      actionError = draft.subjectError ?? draft.messageError;
      notifyListeners();
      return false;
    }
    final riderId = _session;
    if (phase != RiderWorkspacePhase.ready || riderId == null || _busy) return false;
    final epoch = _epoch;
    _busy = true;
    actionError = null;
    notifyListeners();
    try {
      final result = await _repository.createHelp(riderId, draft);
      if (!_owns(epoch, riderId)) return false;
      if (result is RiderFailure<RiderHelpRequest>) {
        _handleActionFailure(result.reason);
        return false;
      }
      final request = (result as RiderSuccess<RiderHelpRequest>).value;
      if (request.riderId != riderId) {
        _fail(RiderFeatureFailure.unauthorized);
        return false;
      }
      requests = List.unmodifiable([request, ...requests.where((r) => r.id != request.id)]);
      selectedRequest = request;
      _busy = false;
      notifyListeners();
      return true;
    } catch (_) {
      if (_owns(epoch, riderId)) _handleActionFailure(RiderFeatureFailure.unavailable);
      return false;
    }
  }

  Future<void> openHelp(String requestId) async {
    final riderId = _session;
    if (phase != RiderWorkspacePhase.ready || riderId == null || _busy) return;
    final epoch = _epoch;
    _busy = true;
    selectedRequest = null;
    actionError = null;
    notifyListeners();
    try {
      final result = await _repository.readHelpDetail(riderId, requestId);
      if (!_owns(epoch, riderId)) return;
      if (result is RiderFailure<RiderHelpRequest>) {
        _handleActionFailure(result.reason);
        return;
      }
      final item = (result as RiderSuccess<RiderHelpRequest>).value;
      if (item.riderId != riderId || item.id != requestId) {
        _fail(RiderFeatureFailure.unauthorized);
        return;
      }
      selectedRequest = item;
      _busy = false;
      notifyListeners();
    } catch (_) {
      if (_owns(epoch, riderId)) _handleActionFailure(RiderFeatureFailure.unavailable);
    }
  }

  void _handleActionFailure(RiderFeatureFailure reason) {
    if (reason != RiderFeatureFailure.unavailable) {
      _fail(reason);
      return;
    }
    _busy = false;
    actionError = 'Request could not be completed. Try again.';
    notifyListeners();
  }

  @override
  void dispose() {
    _epoch++;
    _disposed = true;
    profile = null;
    requests = const [];
    selectedRequest = null;
    super.dispose();
  }
}

final class _UnavailableRiderProfileHelpRepository
    implements RiderProfileHelpRepository {
  const _UnavailableRiderProfileHelpRepository();
  @override
  Future<RiderResult<AppUser>> readProfile(String riderId) async =>
      const RiderFailure(RiderFeatureFailure.unavailable);
  @override
  Future<RiderResult<AppUser>> editProfile(String riderId, RiderProfileEdit edit) async =>
      const RiderFailure(RiderFeatureFailure.unavailable);
  @override
  Future<RiderResult<List<RiderHelpRequest>>> readHelp(String riderId) async =>
      const RiderFailure(RiderFeatureFailure.unavailable);
  @override
  Future<RiderResult<RiderHelpRequest>> readHelpDetail(String riderId, String requestId) async =>
      const RiderFailure(RiderFeatureFailure.unavailable);
  @override
  Future<RiderResult<RiderHelpRequest>> createHelp(String riderId, RiderHelpDraft draft) async =>
      const RiderFailure(RiderFeatureFailure.unavailable);
}
