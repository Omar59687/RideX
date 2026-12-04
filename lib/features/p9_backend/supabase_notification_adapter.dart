import 'dart:convert';

import 'package:ridex/features/p9_backend/notification_contract.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class NotificationTransport {
  String? get currentUserId;
  String? get currentSessionId;
  bool get hasValidSession;
  Future<List<Map<String, dynamic>>> list({
    required int limit,
    NotificationCursor? cursor,
  });
  Future<Map<String, dynamic>> get(String id);
  Future<int> unreadCount();
  Future<Map<String, dynamic>> markRead(String id);
  Future<int> markAllRead();
}

final class SupabaseNotificationTransport implements NotificationTransport {
  SupabaseNotificationTransport(this._client);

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
  Future<List<Map<String, dynamic>>> list({
    required int limit,
    NotificationCursor? cursor,
  }) async {
    final result = await _client.rpc('user_list_notifications', params: {
      'requested_limit': limit,
      'cursor_created_at': cursor?.createdAt.toUtc().toIso8601String(),
      'cursor_id': cursor?.id,
    });
    return _rows(result);
  }

  @override
  Future<Map<String, dynamic>> get(String id) async =>
      _row(await _client.rpc('user_get_notification', params: {
        'target_notification_id': id,
      }));

  @override
  Future<int> unreadCount() async =>
      _integer(await _client.rpc('user_unread_notification_count'));

  @override
  Future<Map<String, dynamic>> markRead(String id) async =>
      _row(await _client.rpc('user_mark_notification_read', params: {
        'target_notification_id': id,
      }));

  @override
  Future<int> markAllRead() async =>
      _integer(await _client.rpc('user_mark_all_notifications_read'));

  int _integer(Object? value) {
    if (value is num) return value.toInt();
    if (value is List && value.length == 1 && value.single is num) {
      return (value.single as num).toInt();
    }
    throw const FormatException('Unexpected notification count response.');
  }

  List<Map<String, dynamic>> _rows(Object? value) => (value as List<dynamic>)
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList(growable: false);

  Map<String, dynamic> _row(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.length == 1 && value.single is Map) {
      return Map<String, dynamic>.from(value.single as Map);
    }
    throw const FormatException('Unexpected notification response.');
  }
}

final class SupabaseNotificationAdapter implements NotificationRepository {
  SupabaseNotificationAdapter(this._transport);

  final NotificationTransport _transport;

  @override
  Future<NotificationPage> listNotifications(
    String userId, {
    int limit = 20,
    NotificationCursor? cursor,
  }) async {
    _validateLimit(limit);
    return _run(userId, () async {
      final rows = await _transport.list(limit: limit, cursor: cursor);
      return NotificationPage(
        items: rows.map(_parse).toList(growable: false),
        limit: limit,
      );
    });
  }

  @override
  Future<BackendNotification> getNotification(String userId, String id) =>
      _run(userId, () async => _parse(await _transport.get(id)));

  @override
  Future<int> unreadCount(String userId) =>
      _run(userId, _transport.unreadCount);

  @override
  Future<BackendNotification> markRead(String userId, String id) =>
      _run(userId, () async => _parse(await _transport.markRead(id)));

  @override
  Future<int> markAllRead(String userId) =>
      _run(userId, _transport.markAllRead);

  Future<T> _run<T>(String userId, Future<T> Function() operation) async {
    final sessionId = _requireSession(userId);
    try {
      final result = await operation();
      _requireSameSession(userId, sessionId);
      return result;
    } on NotificationAdapterException {
      rethrow;
    } on Object catch (error) {
      if (!_transport.hasValidSession ||
          _transport.currentUserId != userId ||
          _transport.currentSessionId != sessionId ||
          error is AuthException ||
          (error is PostgrestException &&
              const {'PGRST301', 'PGRST302', 'PGRST303', '28000', '28P01'}
                  .contains(error.code))) {
        throw const NotificationAdapterException(NotificationFailure.expired);
      }
      if (error is PostgrestException &&
          const {'42501', '401', '403'}.contains(error.code)) {
        throw const NotificationAdapterException(
          NotificationFailure.unauthorized,
        );
      }
      throw const NotificationAdapterException(NotificationFailure.unavailable);
    }
  }

  String _requireSession(String userId) {
    if (!_transport.hasValidSession ||
        _transport.currentUserId != userId ||
        _transport.currentSessionId == null) {
      throw const NotificationAdapterException(NotificationFailure.expired);
    }
    return _transport.currentSessionId!;
  }

  void _requireSameSession(String userId, String sessionId) {
    if (!_transport.hasValidSession ||
        _transport.currentUserId != userId ||
        _transport.currentSessionId != sessionId) {
      throw const NotificationAdapterException(NotificationFailure.expired);
    }
  }

  void _validateLimit(int limit) {
    if (limit < 1 || limit > 100) {
      throw const NotificationAdapterException(NotificationFailure.unavailable);
    }
  }

  BackendNotification _parse(Map<String, dynamic> row) {
    try {
      final payload = row['safe_payload'];
      return BackendNotification(
        id: row['id'] as String,
        typeCode: row['type_code'] as String,
        title: row['title'] as String,
        body: row['body'] as String,
        safePayload: payload is Map
            ? Map<String, dynamic>.unmodifiable(
                Map<String, dynamic>.from(payload),
              )
            : const {},
        createdAt: DateTime.parse(row['created_at'] as String).toUtc(),
        readAt: _date(row['read_at']),
        expiresAt: _date(row['expires_at']),
      );
    } on Object {
      throw const NotificationAdapterException(NotificationFailure.unavailable);
    }
  }

  DateTime? _date(Object? value) =>
      value == null ? null : DateTime.parse(value as String).toUtc();
}
