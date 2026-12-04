import 'package:ridex/core/models/app_user.dart';
import 'rider_profile_help_contract.dart';

/// Offline-only data. No calls imply server persistence or delivery to support.
final class FakeRiderProfileHelpRepository implements RiderProfileHelpRepository {
  FakeRiderProfileHelpRepository({
    required Iterable<AppUser> riders,
    Iterable<RiderHelpRequest> requests = const [],
  }) : _profiles = {for (final user in riders) user.id: user} {
    for (final request in requests) {
      if (!_profiles.containsKey(request.riderId)) {
        throw ArgumentError('Seeded help request has no Rider profile.');
      }
      _requests.putIfAbsent(request.riderId, () => []).add(request);
    }
  }

  final Map<String, AppUser> _profiles;
  final Map<String, List<RiderHelpRequest>> _requests = {};
  final Map<String, Map<String, (RiderHelpDraft, RiderHelpRequest)>> _byKey = {};
  final Map<String, RiderFeatureFailure> failures = {};
  int _nextId = 0;
  int get createdCount => _byKey.values.fold<int>(
        0,
        (count, requests) => count + requests.length,
      );

  RiderResult<T>? _check<T>(String riderId) {
    final failure = failures[riderId];
    if (failure != null) return RiderFailure<T>(failure);
    final user = _profiles[riderId];
    if (user == null || !isEligibleRider(user, riderId)) {
      return const RiderFailure(RiderFeatureFailure.unauthorized);
    }
    return null;
  }

  @override
  Future<RiderResult<AppUser>> readProfile(String riderId) async =>
      _check<AppUser>(riderId) ?? RiderSuccess(_profiles[riderId]!);

  @override
  Future<RiderResult<AppUser>> editProfile(
      String riderId, RiderProfileEdit edit) async {
    final denial = _check<AppUser>(riderId);
    if (denial != null) return denial;
    if (edit.nameError != null) {
      return const RiderFailure(RiderFeatureFailure.unavailable);
    }
    final old = _profiles[riderId]!;
    final updated = AppUser(
      id: old.id,
      name: edit.name.trim(),
      email: old.email,
      role: old.role,
      isBlocked: old.isBlocked,
      avatarUrl: old.avatarUrl,
    );
    _profiles[riderId] = updated;
    return RiderSuccess(updated);
  }

  @override
  Future<RiderResult<RiderHelpPage>> readHelp(String riderId,
      {int limit = 20, RiderHelpCursor? cursor}) async {
    final denial = _check<RiderHelpPage>(riderId);
    if (denial != null) return denial;
    if (limit < 1 || limit > 100) {
      return const RiderFailure(RiderFeatureFailure.validation);
    }
    final storedRequests =
        _requests[riderId] ?? const <RiderHelpRequest>[];
    final all = List<RiderHelpRequest>.of(storedRequests)
      ..sort(_newestFirst);
    final remaining = cursor == null
        ? all
        : all.where((request) {
            final date = request.createdAt.compareTo(cursor.createdAt);
            return date < 0 ||
                (date == 0 && request.id.compareTo(cursor.id) < 0);
          }).toList();
    return RiderSuccess<RiderHelpPage>(RiderHelpPage(
      items: List<RiderHelpRequest>.of(
        remaining.take(limit),
        growable: false,
      ),
      limit: limit,
    ));
  }

  @override
  Future<RiderResult<RiderHelpRequest>> readHelpDetail(
      String riderId, String requestId) async {
    final denial = _check<RiderHelpRequest>(riderId);
    if (denial != null) return denial;
    for (final request in _requests[riderId] ?? const <RiderHelpRequest>[]) {
      if (request.id == requestId) return RiderSuccess(request);
    }
    return const RiderFailure(RiderFeatureFailure.unavailable);
  }

  @override
  Future<RiderResult<RiderHelpRequest>> createHelp(
      String riderId, RiderHelpDraft draft) async {
    final denial = _check<RiderHelpRequest>(riderId);
    if (denial != null) return denial;
    final validation = draft.validationError;
    if (validation != null || draft.idempotencyKeyError != null) {
      return const RiderFailure(RiderFeatureFailure.validation);
    }
    final key = draft.idempotencyKey!.trim();
    final prior = _byKey.putIfAbsent(riderId, () => {})[key];
    if (prior != null) {
      return _samePayload(prior.$1, draft)
          ? RiderSuccess(prior.$2)
          : const RiderFailure(RiderFeatureFailure.duplicate);
    }
    final request = RiderHelpRequest(
      id: 'local-${++_nextId}',
      riderId: riderId,
      category: draft.category,
      subject: draft.subject.trim(),
      message: draft.message.trim(),
      priority: draft.priority,
      tripId: draft.normalizedTripId,
      paymentId: draft.normalizedPaymentId,
      status: RiderHelpStatus.open,
      createdAt: DateTime.now().toUtc(),
      delivery: RiderHelpDelivery.localOnly,
    );
    _requests.putIfAbsent(riderId, () => []).insert(0, request);
    _byKey[riderId]![key] = (draft, request);
    return RiderSuccess(request);
  }

  bool _samePayload(RiderHelpDraft a, RiderHelpDraft b) =>
      a.category == b.category &&
      a.normalizedSubject == b.normalizedSubject &&
      a.normalizedMessage == b.normalizedMessage &&
      a.priority == b.priority &&
      a.normalizedTripId == b.normalizedTripId &&
      a.normalizedPaymentId == b.normalizedPaymentId;

  static int _newestFirst(RiderHelpRequest a, RiderHelpRequest b) {
    final date = b.createdAt.compareTo(a.createdAt);
    return date != 0 ? date : b.id.compareTo(a.id);
  }
}
