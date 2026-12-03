import 'dart:convert';

import 'package:ridex/features/p9_backend/help_request_contract.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class HelpRequestTransport {
  String? get currentUserId;
  String? get currentSessionId;
  bool get hasValidSession;

  Future<Map<String, dynamic>> submit(HelpRequestDraft draft);
  Future<List<Map<String, dynamic>>> list({
    required int limit,
    HelpRequestCursor? cursor,
  });
  Future<Map<String, dynamic>> get(String requestId);
}

final class SupabaseHelpRequestTransport implements HelpRequestTransport {
  SupabaseHelpRequestTransport(this._client);

  final SupabaseClient _client;

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  String? get currentSessionId {
    final token = _client.auth.currentSession?.accessToken;
    if (token == null) return null;
    try {
      final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1]))),
      ) as Map<String, dynamic>;
      return claims['session_id'] as String?;
    } on Object {
      return null;
    }
  }

  @override
  bool get hasValidSession {
    final session = _client.auth.currentSession;
    return session != null && !session.isExpired && currentSessionId != null;
  }

  @override
  Future<Map<String, dynamic>> submit(HelpRequestDraft draft) async =>
      _row(await _client.rpc('user_create_help_request', params: {
        'requested_category_code': draft.category.name,
        'requested_subject': draft.normalizedSubject,
        'requested_message': draft.normalizedMessage,
        'requested_priority': draft.priority.name,
        'target_trip_id': draft.tripId,
        'target_payment_id': draft.paymentId,
        'requested_idempotency_key': draft.normalizedIdempotencyKey,
      }));

  @override
  Future<List<Map<String, dynamic>>> list({
    required int limit,
    HelpRequestCursor? cursor,
  }) async =>
      _rows(await _client.rpc('user_list_help_requests', params: {
        'requested_limit': limit,
        'cursor_created_at': cursor?.createdAt.toUtc().toIso8601String(),
        'cursor_id': cursor?.id,
      }));

  @override
  Future<Map<String, dynamic>> get(String requestId) async =>
      _row(await _client.rpc('user_get_help_request', params: {
        'target_help_request_id': requestId,
      }));

  List<Map<String, dynamic>> _rows(Object? value) => (value as List<dynamic>)
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList(growable: false);

  Map<String, dynamic> _row(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.length == 1 && value.single is Map) {
      return Map<String, dynamic>.from(value.single as Map);
    }
    throw const FormatException('Unexpected HelpRequest response.');
  }
}

final class SupabaseHelpRequestAdapter implements HelpRequestRepository {
  SupabaseHelpRequestAdapter(this._transport);

  final HelpRequestTransport _transport;

  @override
  Future<BackendHelpRequest> submitRequest(
    String userId,
    HelpRequestDraft draft,
  ) async {
    final failure = draft.validationFailure;
    if (failure != null) {
      throw HelpRequestAdapterException(failure);
    }
    return _run(userId, () async => _parse(await _transport.submit(draft)));
  }

  @override
  Future<HelpRequestPage> listRequests(
    String userId, {
    int limit = 20,
    HelpRequestCursor? cursor,
  }) async {
    if (limit < 1 || limit > 100) {
      throw const HelpRequestAdapterException(HelpRequestFailure.validation);
    }
    return _run(
        userId,
        () async => HelpRequestPage(
              items: (await _transport.list(limit: limit, cursor: cursor))
                  .map(_parse)
                  .toList(growable: false),
              limit: limit,
            ));
  }

  @override
  Future<BackendHelpRequest> getRequest(String userId, String requestId) =>
      _run(userId, () async => _parse(await _transport.get(requestId)));

  Future<T> _run<T>(String userId, Future<T> Function() operation) async {
    final sessionId = _requireSession(userId);
    try {
      final result = await operation();
      _requireSameSession(userId, sessionId);
      return result;
    } on HelpRequestAdapterException {
      rethrow;
    } on Object catch (error) {
      if (!_transport.hasValidSession ||
          _transport.currentUserId != userId ||
          _transport.currentSessionId != sessionId ||
          error is AuthException ||
          (error is PostgrestException &&
              const {'PGRST301', 'PGRST302', 'PGRST303', '28000', '28P01'}
                  .contains(error.code))) {
        throw const HelpRequestAdapterException(HelpRequestFailure.expired);
      }
      if (error is PostgrestException) {
        if (error.code == 'PT409' ||
            error.message.contains('help_request_idempotency_conflict')) {
          throw const HelpRequestAdapterException(HelpRequestFailure.duplicate);
        }
        if (const {'22023', '22P02', '23514'}.contains(error.code)) {
          throw const HelpRequestAdapterException(
              HelpRequestFailure.validation);
        }
        if (const {'42501', '401', '403'}.contains(error.code)) {
          throw const HelpRequestAdapterException(
            HelpRequestFailure.unauthorized,
          );
        }
      }
      throw const HelpRequestAdapterException(HelpRequestFailure.unavailable);
    }
  }

  String _requireSession(String userId) {
    if (!_transport.hasValidSession ||
        _transport.currentUserId != userId ||
        _transport.currentSessionId == null) {
      throw const HelpRequestAdapterException(HelpRequestFailure.expired);
    }
    return _transport.currentSessionId!;
  }

  void _requireSameSession(String userId, String sessionId) {
    if (!_transport.hasValidSession ||
        _transport.currentUserId != userId ||
        _transport.currentSessionId != sessionId) {
      throw const HelpRequestAdapterException(HelpRequestFailure.expired);
    }
  }

  BackendHelpRequest _parse(Map<String, dynamic> row) {
    try {
      return BackendHelpRequest(
        id: row['id'] as String,
        requesterUserId: row['requester_user_id'] as String,
        category:
            HelpRequestCategory.values.byName(row['category_code'] as String),
        subject: row['subject'] as String,
        message: row['message'] as String,
        priority: HelpRequestPriority.values.byName(row['priority'] as String),
        tripId: row['trip_id'] as String?,
        paymentId: row['payment_id'] as String?,
        status: HelpRequestStatus.values.byName(row['status'] as String),
        createdAt: DateTime.parse(row['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(row['updated_at'] as String).toUtc(),
        resolvedAt: _date(row['resolved_at']),
        version: (row['version'] as num).toInt(),
      );
    } on Object {
      throw const HelpRequestAdapterException(HelpRequestFailure.unavailable);
    }
  }

  DateTime? _date(Object? value) =>
      value == null ? null : DateTime.parse(value as String).toUtc();
}
