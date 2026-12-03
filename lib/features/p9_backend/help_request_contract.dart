enum HelpRequestStatus { open, assigned, resolved }

enum HelpRequestCategory { trip, payment, safety, account, other }

enum HelpRequestPriority { low, normal, high, urgent }

enum HelpRequestFailure {
  validation,
  duplicate,
  unauthorized,
  expired,
  unavailable,
}

final class HelpRequestAdapterException implements Exception {
  const HelpRequestAdapterException(this.failure);

  final HelpRequestFailure failure;
}

final class HelpRequestCursor {
  const HelpRequestCursor({required this.createdAt, required this.id});

  final DateTime createdAt;
  final String id;
}

final class HelpRequestDraft {
  const HelpRequestDraft({
    required this.category,
    required this.subject,
    required this.message,
    required this.priority,
    required this.idempotencyKey,
    this.tripId,
    this.paymentId,
  });

  final HelpRequestCategory category;
  final String subject;
  final String message;
  final HelpRequestPriority priority;
  final String idempotencyKey;
  final String? tripId;
  final String? paymentId;

  HelpRequestFailure? get validationFailure {
    final normalizedSubject = subject.trim();
    final normalizedMessage = message.trim();
    final key = idempotencyKey.trim();
    if (normalizedSubject.isEmpty ||
        normalizedSubject.length > 160 ||
        normalizedMessage.isEmpty ||
        normalizedMessage.length > 4000 ||
        key.isEmpty ||
        key.length > 128 ||
        (tripId != null && !_isUuid(tripId!)) ||
        (paymentId != null && !_isUuid(paymentId!))) {
      return HelpRequestFailure.validation;
    }
    if (_containsCardData(normalizedSubject) ||
        _containsCardData(normalizedMessage)) {
      return HelpRequestFailure.validation;
    }
    return null;
  }

  String get normalizedSubject => subject.trim();
  String get normalizedMessage => message.trim();
  String get normalizedIdempotencyKey => idempotencyKey.trim();
}

final class BackendHelpRequest {
  const BackendHelpRequest({
    required this.id,
    required this.requesterUserId,
    required this.category,
    required this.subject,
    required this.message,
    required this.priority,
    required this.tripId,
    required this.paymentId,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.resolvedAt,
    required this.version,
  });

  final String id;
  final String requesterUserId;
  final HelpRequestCategory category;
  final String subject;
  final String message;
  final HelpRequestPriority priority;
  final String? tripId;
  final String? paymentId;
  final HelpRequestStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? resolvedAt;
  final int version;
}

final class HelpRequestPage {
  HelpRequestPage(
      {required List<BackendHelpRequest> items, required this.limit})
      : items = List.unmodifiable(items);

  final List<BackendHelpRequest> items;
  final int limit;

  HelpRequestCursor? get nextCursor => items.length == limit && items.isNotEmpty
      ? HelpRequestCursor(createdAt: items.last.createdAt, id: items.last.id)
      : null;
}

abstract interface class HelpRequestRepository {
  Future<BackendHelpRequest> submitRequest(
    String userId,
    HelpRequestDraft draft,
  );

  Future<HelpRequestPage> listRequests(
    String userId, {
    int limit = 20,
    HelpRequestCursor? cursor,
  });

  Future<BackendHelpRequest> getRequest(String userId, String requestId);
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
