import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/ride_role.dart';

enum RiderFeatureFailure { unauthorized, expired, unavailable }

sealed class RiderResult<T> {
  const RiderResult();
}

final class RiderSuccess<T> extends RiderResult<T> {
  const RiderSuccess(this.value);
  final T value;
}

final class RiderFailure<T> extends RiderResult<T> {
  const RiderFailure(this.reason);
  final RiderFeatureFailure reason;
}

/// Email is read-only until the backend defines a verified change flow.
final class RiderProfileEdit {
  const RiderProfileEdit({required this.name});
  final String name;

  String? get nameError {
    final normalized = name.trim();
    if (normalized.isEmpty) return 'Enter your name.';
    if (normalized.length < 2) return 'Use at least two characters.';
    if (normalized.length > 80) return 'Use at most 80 characters.';
    if (normalized.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      return 'Remove control characters from your name.';
    }
    return null;
  }
}

enum RiderHelpStatus { open, inProgress, resolved }

final class RiderHelpRequest {
  const RiderHelpRequest({
    required this.id,
    required this.riderId,
    required this.subject,
    required this.message,
    required this.status,
  });
  final String id;
  final String riderId;
  final String subject;
  final String message;
  final RiderHelpStatus status;
}

final class RiderHelpDraft {
  const RiderHelpDraft({required this.subject, required this.message});
  final String subject;
  final String message;

  String? get subjectError {
    final value = subject.trim();
    if (value.isEmpty) return 'Enter a subject.';
    if (value.length > 100) return 'Use at most 100 characters.';
    return null;
  }

  String? get messageError {
    final value = message.trim();
    if (value.isEmpty) return 'Describe how we can help.';
    if (value.length > 2000) return 'Use at most 2000 characters.';
    return null;
  }
}

/// These calls require a current authenticated Rider identity. The future
/// backend adapter must verify identity both before and after every await.
abstract interface class RiderProfileHelpRepository {
  Future<RiderResult<AppUser>> readProfile(String riderId);
  Future<RiderResult<AppUser>> editProfile(String riderId, RiderProfileEdit edit);
  Future<RiderResult<List<RiderHelpRequest>>> readHelp(String riderId);
  Future<RiderResult<RiderHelpRequest>> readHelpDetail(
      String riderId, String requestId);
  Future<RiderResult<RiderHelpRequest>> createHelp(
      String riderId, RiderHelpDraft draft);
}

bool isEligibleRider(AppUser user, String riderId) =>
    user.role == RideRole.rider && !user.isBlocked && user.id == riderId;
