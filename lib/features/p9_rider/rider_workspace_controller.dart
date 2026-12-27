import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/app_user.dart';

import 'rider_profile_help_contract.dart';

enum RiderWorkspacePhase { signedOut, loading, ready, error, expired }

const riderHelpPageSize = 20;

/// Feature-local composition. The integration owner supplies an authenticated
/// session ID and a real adapter later; no production route consumes the fake.
final riderWorkspaceSessionProvider = Provider<String?>((ref) => null);

final riderProfileHelpRepositoryProvider = Provider<RiderProfileHelpRepository>(
  (ref) => const _UnavailableRiderProfileHelpRepository(),
);

final riderWorkspaceProvider = ChangeNotifierProvider<RiderWorkspaceController>(
  (ref) {
    final controller = RiderWorkspaceController(
      ref.watch(riderProfileHelpRepositoryProvider),
    );
    controller.switchSession(
      ref.read(riderWorkspaceSessionProvider),
      notify: false,
      deferLoad: true,
    );
    ref.listen<String?>(
      riderWorkspaceSessionProvider,
      (_, next) => controller.switchSession(next),
    );
    return controller;
  },
  dependencies: [
    riderWorkspaceSessionProvider,
    riderProfileHelpRepositoryProvider,
  ],
);

class RiderWorkspaceController extends ChangeNotifier {
  RiderWorkspaceController(
    this._repository, {
    String Function()? idempotencyKeyFactory,
  }) : _idempotencyKeyFactory = idempotencyKeyFactory ?? _newIdempotencyKey;

  final RiderProfileHelpRepository _repository;
  final String Function() _idempotencyKeyFactory;
  final Map<String, RiderHelpPendingAttempt> _attempts = {};
  String? _session;
  int _epoch = 0;
  bool _disposed = false;
  bool _busy = false;
  bool _loadingMore = false;
  RiderHelpCursor? _nextCursor;

  RiderWorkspacePhase phase = RiderWorkspacePhase.signedOut;
  AppUser? profile;
  List<RiderHelpRequest> requests = const [];
  RiderHelpRequest? selectedRequest;
  String? actionError;
  String? helpPageError;
  RiderHelpSubmissionState submissionState = RiderHelpSubmissionState.idle;

  bool get isBusy => _busy;
  bool get isLoadingMore => _loadingMore;
  bool get canLoadMore => _nextCursor != null && !_loadingMore;
  RiderHelpPendingAttempt? get pendingHelpAttempt =>
      _session == null ? null : _attempts[_session!];
  bool get helpHistoryIsEmpty => requests.isEmpty && _nextCursor == null;

  void switchSession(
    String? riderId, {
    bool notify = true,
    bool deferLoad = false,
  }) {
    if (_disposed) return;
    final epoch = ++_epoch;
    _session = riderId;
    profile = null;
    requests = const [];
    selectedRequest = null;
    actionError = null;
    helpPageError = null;
    submissionState = riderId != null && _attempts.containsKey(riderId)
        ? RiderHelpSubmissionState.uncertain
        : RiderHelpSubmissionState.idle;
    _nextCursor = null;
    _busy = false;
    _loadingMore = false;
    phase = riderId == null
        ? RiderWorkspacePhase.signedOut
        : RiderWorkspacePhase.loading;
    if (notify) notifyListeners();
    if (riderId != null) {
      if (deferLoad) {
        Future.microtask(() {
          if (_owns(epoch, riderId)) load();
        });
      } else {
        load();
      }
    }
  }

  bool _owns(int epoch, String riderId) =>
      !_disposed && _epoch == epoch && _session == riderId;

  void _fail(RiderFeatureFailure reason) {
    profile = null;
    requests = const [];
    selectedRequest = null;
    _busy = false;
    _loadingMore = false;
    actionError = null;
    helpPageError = null;
    _nextCursor = null;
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
    helpPageError = null;
    _nextCursor = null;
    _busy = false;
    _loadingMore = false;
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
      final pageResult = await _repository.readHelp(
        riderId,
        limit: riderHelpPageSize,
      );
      if (!_owns(epoch, riderId)) return;
      if (pageResult is RiderFailure<RiderHelpPage>) {
        _fail(pageResult.reason);
        return;
      }
      final page = (pageResult as RiderSuccess<RiderHelpPage>).value;
      if (!_validPage(page, riderId)) {
        _fail(RiderFeatureFailure.unauthorized);
        return;
      }
      profile = user;
      requests = List.unmodifiable(_ordered(page.items));
      _nextCursor = page.nextCursor;
      phase = RiderWorkspacePhase.ready;
      notifyListeners();
    } catch (_) {
      if (_owns(epoch, riderId)) _fail(RiderFeatureFailure.unavailable);
    }
  }

  Future<bool> loadMoreHelp() async {
    final riderId = _session;
    final cursor = _nextCursor;
    if (phase != RiderWorkspacePhase.ready ||
        riderId == null ||
        cursor == null ||
        _loadingMore) {
      return false;
    }
    final epoch = _epoch;
    _loadingMore = true;
    helpPageError = null;
    notifyListeners();
    try {
      final result = await _repository.readHelp(
        riderId,
        limit: riderHelpPageSize,
        cursor: cursor,
      );
      if (!_owns(epoch, riderId)) return false;
      if (result is RiderFailure<RiderHelpPage>) {
        _loadingMore = false;
        if (result.reason == RiderFeatureFailure.expired ||
            result.reason == RiderFeatureFailure.unauthorized) {
          _fail(result.reason);
        } else {
          helpPageError = 'More requests could not be loaded. Try again.';
          notifyListeners();
        }
        return false;
      }
      final page = (result as RiderSuccess<RiderHelpPage>).value;
      if (!_validPage(page, riderId, after: cursor)) {
        _fail(RiderFeatureFailure.unauthorized);
        return false;
      }
      requests = List.unmodifiable(_ordered([...requests, ...page.items]));
      _nextCursor = page.nextCursor;
      _loadingMore = false;
      notifyListeners();
      return true;
    } catch (_) {
      if (_owns(epoch, riderId)) {
        _loadingMore = false;
        helpPageError = 'More requests could not be loaded. Try again.';
        notifyListeners();
      }
      return false;
    }
  }

  bool _validPage(RiderHelpPage page, String riderId,
      {RiderHelpCursor? after}) {
    if (page.limit < 1 || page.limit > 100 || page.items.length > page.limit) {
      return false;
    }
    if (page.items.any((item) => item.riderId != riderId)) return false;
    if (after != null &&
        page.items.any((item) => !_isAfterCursor(item, after))) {
      return false;
    }
    for (var index = 1; index < page.items.length; index++) {
      if (_compareNewestFirst(page.items[index - 1], page.items[index]) > 0) {
        return false;
      }
    }
    return true;
  }

  Future<bool> editProfile(RiderProfileEdit edit) async {
    if (edit.nameError != null) {
      actionError = edit.nameError;
      notifyListeners();
      return false;
    }
    final riderId = _session;
    if (phase != RiderWorkspacePhase.ready || riderId == null || _busy) {
      return false;
    }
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
      if (_owns(epoch, riderId)) {
        _handleActionFailure(RiderFeatureFailure.unavailable);
      }
      return false;
    }
  }

  Future<bool> createHelp(RiderHelpDraft draft) async {
    if (draft.subjectError != null ||
        draft.messageError != null ||
        draft.referenceError != null) {
      actionError =
          draft.subjectError ?? draft.messageError ?? draft.referenceError;
      notifyListeners();
      return false;
    }
    final riderId = _session;
    if (phase != RiderWorkspacePhase.ready || riderId == null || _busy) {
      return false;
    }
    if (_attempts.containsKey(riderId)) {
      actionError = 'A request is still awaiting confirmation. Retry it first.';
      notifyListeners();
      return false;
    }
    final key = _idempotencyKeyFactory().trim();
    final attempt = RiderHelpPendingAttempt(
      riderId: riderId,
      draft: draft.withIdempotencyKey(key),
    );
    if (attempt.draft.idempotencyKeyError != null) {
      actionError = 'Could not create a valid request key. Try again.';
      notifyListeners();
      return false;
    }
    _attempts[riderId] = attempt;
    return _submitHelpAttempt(attempt);
  }

  /// Retries the exact pending payload with the same key. A transport timeout
  /// is never treated as success and never causes automatic key replacement.
  Future<bool> retryHelp() async {
    final riderId = _session;
    if (riderId == null || phase != RiderWorkspacePhase.ready || _busy) {
      return false;
    }
    final attempt = _attempts[riderId];
    if (attempt == null) return false;
    return _submitHelpAttempt(attempt);
  }

  Future<bool> _submitHelpAttempt(RiderHelpPendingAttempt attempt) async {
    final riderId = _session;
    if (riderId == null || riderId != attempt.riderId || _busy) return false;
    final epoch = _epoch;
    _busy = true;
    submissionState = RiderHelpSubmissionState.submitting;
    actionError = null;
    notifyListeners();
    try {
      final result = await _repository.createHelp(riderId, attempt.draft);
      if (!_owns(epoch, riderId)) return false;
      if (result is RiderFailure<RiderHelpRequest>) {
        _busy = false;
        if (result.reason == RiderFeatureFailure.duplicate) {
          submissionState = RiderHelpSubmissionState.conflict;
          actionError =
              'This request key conflicts with another payload. The request was not confirmed.';
        } else if (result.reason == RiderFeatureFailure.expired ||
            result.reason == RiderFeatureFailure.unauthorized) {
          submissionState = RiderHelpSubmissionState.uncertain;
          _fail(result.reason);
          return false;
        } else {
          submissionState = RiderHelpSubmissionState.uncertain;
          actionError =
              'The request was not confirmed. Retry to check the same submission.';
        }
        notifyListeners();
        return false;
      }
      final request = (result as RiderSuccess<RiderHelpRequest>).value;
      if (request.riderId != riderId) {
        _fail(RiderFeatureFailure.unauthorized);
        return false;
      }
      _attempts.remove(riderId);
      requests = List.unmodifiable(
        _ordered([request, ...requests.where((item) => item.id != request.id)]),
      );
      selectedRequest = request;
      _busy = false;
      submissionState = RiderHelpSubmissionState.idle;
      notifyListeners();
      return true;
    } catch (_) {
      if (_owns(epoch, riderId)) {
        _busy = false;
        submissionState = RiderHelpSubmissionState.uncertain;
        actionError =
            'The request was not confirmed. Retry to check the same submission.';
        notifyListeners();
      }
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
      if (_owns(epoch, riderId)) {
        _handleActionFailure(RiderFeatureFailure.unavailable);
      }
    }
  }

  void _handleActionFailure(RiderFeatureFailure reason) {
    if (reason == RiderFeatureFailure.expired ||
        reason == RiderFeatureFailure.unauthorized) {
      _fail(reason);
      return;
    }
    _busy = false;
    actionError = reason == RiderFeatureFailure.duplicate
        ? 'This request conflicts with an existing request.'
        : 'Request could not be completed. Try again.';
    notifyListeners();
  }

  List<RiderHelpRequest> _ordered(List<RiderHelpRequest> items) {
    final unique = <String, RiderHelpRequest>{};
    for (final item in items) {
      unique[item.id] = item;
    }
    return unique.values.toList()..sort(_compareNewestFirst);
  }

  static int _compareNewestFirst(RiderHelpRequest a, RiderHelpRequest b) {
    final dateOrder = b.createdAt.compareTo(a.createdAt);
    return dateOrder != 0 ? dateOrder : b.id.compareTo(a.id);
  }

  static bool _isAfterCursor(RiderHelpRequest item, RiderHelpCursor cursor) {
    final dateOrder = item.createdAt.compareTo(cursor.createdAt);
    return dateOrder < 0 ||
        (dateOrder == 0 && item.id.compareTo(cursor.id) < 0);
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

String _newIdempotencyKey() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex =
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

final class _UnavailableRiderProfileHelpRepository
    implements RiderProfileHelpRepository {
  const _UnavailableRiderProfileHelpRepository();
  @override
  Future<RiderResult<AppUser>> readProfile(String riderId) async =>
      const RiderFailure(RiderFeatureFailure.unavailable);
  @override
  Future<RiderResult<AppUser>> editProfile(
          String riderId, RiderProfileEdit edit) async =>
      const RiderFailure(RiderFeatureFailure.unavailable);
  @override
  Future<RiderResult<RiderHelpPage>> readHelp(String riderId,
          {int limit = 20, RiderHelpCursor? cursor}) async =>
      const RiderFailure(RiderFeatureFailure.unavailable);
  @override
  Future<RiderResult<RiderHelpRequest>> readHelpDetail(
          String riderId, String requestId) async =>
      const RiderFailure(RiderFeatureFailure.unavailable);
  @override
  Future<RiderResult<RiderHelpRequest>> createHelp(
          String riderId, RiderHelpDraft draft) async =>
      const RiderFailure(RiderFeatureFailure.unavailable);
}
