import 'dart:convert';

import 'package:ridex/core/models/ride_role.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum EngagementActorReadFailure { unauthorized, sessionExpired, unavailable }

final class EngagementActorReadException implements Exception {
  const EngagementActorReadException(this.failure);

  final EngagementActorReadFailure failure;
}

final class VerifiedEngagementActor {
  const VerifiedEngagementActor({
    required this.userId,
    required this.sessionId,
    required this.role,
  });

  final String userId;
  final String sessionId;
  final RideRole role;
}

/// Supplies identity and role from the live Supabase session and owner row.
/// Caller-provided role values are never used as authorization evidence.
abstract interface class EngagementActorSource {
  Future<VerifiedEngagementActor> readCurrentActor();
}

final class SupabaseEngagementActorSource implements EngagementActorSource {
  const SupabaseEngagementActorSource(this._client);

  final SupabaseClient _client;

  @override
  Future<VerifiedEngagementActor> readCurrentActor() async {
    final user = _client.auth.currentUser;
    final session = _client.auth.currentSession;
    final sessionId = _sessionId(session?.accessToken);
    if (user == null ||
        session == null ||
        session.isExpired ||
        sessionId == null) {
      throw const EngagementActorReadException(
        EngagementActorReadFailure.sessionExpired,
      );
    }

    try {
      final row = await _client
          .from('users')
          .select('id,role,is_blocked')
          .eq('id', user.id)
          .maybeSingle();

      if (!_sameSession(user.id, sessionId)) {
        throw const EngagementActorReadException(
          EngagementActorReadFailure.sessionExpired,
        );
      }
      if (row == null || row['id'] != user.id || row['is_blocked'] != false) {
        throw const EngagementActorReadException(
          EngagementActorReadFailure.unauthorized,
        );
      }

      final role = switch (row['role']) {
        'rider' => RideRole.rider,
        'driver' => RideRole.driver,
        _ => throw const EngagementActorReadException(
            EngagementActorReadFailure.unauthorized,
          ),
      };
      return VerifiedEngagementActor(
        userId: user.id,
        sessionId: sessionId,
        role: role,
      );
    } on EngagementActorReadException {
      rethrow;
    } on AuthException {
      throw const EngagementActorReadException(
        EngagementActorReadFailure.sessionExpired,
      );
    } on Object {
      if (!_sameSession(user.id, sessionId)) {
        throw const EngagementActorReadException(
          EngagementActorReadFailure.sessionExpired,
        );
      }
      throw const EngagementActorReadException(
        EngagementActorReadFailure.unavailable,
      );
    }
  }

  bool _sameSession(String userId, String sessionId) {
    final current = _client.auth.currentSession;
    return current != null &&
        !current.isExpired &&
        _client.auth.currentUser?.id == userId &&
        _sessionId(current.accessToken) == sessionId;
  }

  String? _sessionId(String? token) {
    if (token == null) return null;
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      return claims is Map<String, dynamic>
          ? claims['session_id'] as String?
          : null;
    } on Object {
      return null;
    }
  }
}
