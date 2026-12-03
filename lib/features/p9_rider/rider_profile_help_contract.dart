import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/ride_role.dart';

enum RiderFeatureFailure {
  unauthorized,
  expired,
  unavailable,
  duplicate,
  validation,
}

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

enum RiderHelpCategory { trip, payment, safety, account, other }

enum RiderHelpPriority { low, normal, high, urgent }

/// The fake repository always creates [localOnly] requests. A production
/// adapter must return [persisted] only after parsing a confirmed backend row.
enum RiderHelpDelivery { localOnly, persisted }

enum RiderHelpSubmissionState { idle, submitting, uncertain, conflict }

final class RiderHelpRequest {
  const RiderHelpRequest({
    required this.id,
    required this.riderId,
    required this.subject,
    required this.message,
    required this.status,
    required this.createdAt,
    this.category = RiderHelpCategory.other,
    this.priority = RiderHelpPriority.normal,
    this.tripId,
    this.paymentId,
    this.delivery = RiderHelpDelivery.localOnly,
  });

  final String id;
  final String riderId;
  final RiderHelpCategory category;
  final String subject;
  final String message;
  final RiderHelpPriority priority;
  final String? tripId;
  final String? paymentId;
  final RiderHelpStatus status;
  final DateTime createdAt;
  final RiderHelpDelivery delivery;
}

final class RiderHelpDraft {
  const RiderHelpDraft({
    required this.subject,
    required this.message,
    this.category = RiderHelpCategory.other,
    this.priority = RiderHelpPriority.normal,
    this.tripId,
    this.paymentId,
    this.idempotencyKey,
  });

  final RiderHelpCategory category;
  final String subject;
  final String message;
  final RiderHelpPriority priority;
  final String? tripId;
  final String? paymentId;

  /// Assigned once by the controller and retained unchanged for every retry.
  final String? idempotencyKey;

  RiderHelpDraft withIdempotencyKey(String key) => RiderHelpDraft(
        category: category,
        subject: subject,
        message: message,
        priority: priority,
        tripId: normalizedTripId,
        paymentId: normalizedPaymentId,
        idempotencyKey: key,
      );

  String get normalizedSubject => subject.trim();
  String get normalizedMessage => message.trim();
  String? get normalizedTripId => _optionalId(tripId);
  String? get normalizedPaymentId => _optionalId(paymentId);

  String? get subjectError {
    final value = normalizedSubject;
    if (value.isEmpty) return 'Enter a subject.';
    if (value.length > 160) return 'Use at most 160 characters.';
    if (_containsCardData(value)) return 'Remove card or security-code details.';
    return null;
  }

  String? get messageError {
    final value = normalizedMessage;
    if (value.isEmpty) return 'Describe how we can help.';
    if (value.length > 4000) return 'Use at most 4000 characters.';
    if (_containsCardData(value)) return 'Remove card or security-code details.';
    return null;
  }

  String? get referenceError {
    final trip = normalizedTripId;
    if (trip != null && !_isUuid(trip)) {
      return 'Enter a valid Trip ID.';
    }
    final payment = normalizedPaymentId;
    if (payment != null && !_isUuid(payment)) {
      return 'Enter a valid Payment ID.';
    }
    return null;
  }

  String? get idempotencyKeyError {
    final value = idempotencyKey?.trim();
    if (value == null || value.isEmpty) return 'A request key is required.';
    if (value.length > 128) return 'Request key exceeds 128 characters.';
    return null;
  }

  String? get validationError =>
      subjectError ?? messageError ?? referenceError ??
      (idempotencyKey == null ? null : idempotencyKeyError);
}

final class RiderHelpCursor {
  const RiderHelpCursor({required this.createdAt, required this.id});
  final DateTime createdAt;
  final String id;
}

final class RiderHelpPage {
  RiderHelpPage({required List<RiderHelpRequest> items, required this.limit})
      : items = List.unmodifiable(items);

  final List<RiderHelpRequest> items;
  final int limit;

  /// The backend contract exposes a cursor pair and determines continuation
  /// by page length. A short page is the only definitive end-of-list signal.
  RiderHelpCursor? get nextCursor => items.length == limit && items.isNotEmpty
      ? RiderHelpCursor(createdAt: items.last.createdAt, id: items.last.id)
      : null;
}

final class RiderHelpPendingAttempt {
  const RiderHelpPendingAttempt({required this.riderId, required this.draft});
  final String riderId;
  final RiderHelpDraft draft;
}

/// Reads must use exclusive `(created_at DESC, id DESC)` keyset pagination.
/// `createHelp` must pass the exact immutable draft, including its stable key,
/// to the backend adapter. An unavailable result never confirms persistence.
abstract interface class RiderProfileHelpRepository {
  Future<RiderResult<AppUser>> readProfile(String riderId);
  Future<RiderResult<AppUser>> editProfile(String riderId, RiderProfileEdit edit);
  Future<RiderResult<RiderHelpPage>> readHelp(
    String riderId, {
    int limit = 20,
    RiderHelpCursor? cursor,
  });
  Future<RiderResult<RiderHelpRequest>> readHelpDetail(
      String riderId, String requestId);
  Future<RiderResult<RiderHelpRequest>> createHelp(
      String riderId, RiderHelpDraft draft);
}

bool isEligibleRider(AppUser user, String riderId) =>
    user.role == RideRole.rider && !user.isBlocked && user.id == riderId;

String? _optionalId(String? value) {
  final normalized = value?.trim();
  return normalized == null || normalized.isEmpty ? null : normalized;
}

bool _isUuid(String value) => RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
      caseSensitive: false,
    ).hasMatch(value);

bool _containsCardData(String value) {
  final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
  return RegExp(r'[0-9]{13,19}').hasMatch(digits) ||
      RegExp(
        r'(cvv|cvc|card\s*verification|security\s*code)\D{0,20}[0-9]{3,4}',
        caseSensitive: false,
      ).hasMatch(value);
}
