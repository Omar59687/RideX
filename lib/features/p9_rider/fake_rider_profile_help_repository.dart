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
  final Map<String, RiderFeatureFailure> failures = {};
  int _nextId = 0;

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
  Future<RiderResult<List<RiderHelpRequest>>> readHelp(String riderId) async {
    final denial = _check<List<RiderHelpRequest>>(riderId);
    if (denial != null) return denial;
    return RiderSuccess(List.unmodifiable(_requests[riderId] ?? const []));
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
    if (draft.subjectError != null || draft.messageError != null) {
      return const RiderFailure(RiderFeatureFailure.unavailable);
    }
    final request = RiderHelpRequest(
      id: 'local-${++_nextId}',
      riderId: riderId,
      subject: draft.subject.trim(),
      message: draft.message.trim(),
      status: RiderHelpStatus.open,
    );
    _requests.putIfAbsent(riderId, () => []).insert(0, request);
    return RiderSuccess(request);
  }
}
