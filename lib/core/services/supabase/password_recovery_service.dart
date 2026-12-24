import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Computes a non-reversible, fixed-length opaque fingerprint of a session
/// access token without ever exposing or logging the raw token.
String fingerprintRecoverySessionToken(String accessToken) {
  // Deterministic FNV-1a 64-bit x 2 (128-bit hex) over UTF-8 bytes so we have
  // zero extra dependencies while never retaining or logging raw credentials.
  final bytes = utf8.encode(accessToken);
  var h1 = 0xcbf29ce484222325;
  var h2 = 0x84222325cbf29ce4;
  const prime = 0x100000001b3;
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    h1 ^= b;
    h1 = (h1 * prime) & 0x7fffffffffffffff;
    h2 ^= (b ^ (i & 0xff));
    h2 = (h2 * prime) & 0x7fffffffffffffff;
  }
  return '${h1.toRadixString(16).padLeft(16, '0')}'
      '${h2.toRadixString(16).padLeft(16, '0')}';
}

/// Verified password-recovery authorization context bound strictly to the
/// originating recovery user and session fingerprint.
final class VerifiedPasswordRecoveryContext {
  const VerifiedPasswordRecoveryContext({
    required this.userId,
    required this.sessionFingerprint,
    required this.issuedAt,
    required this.expiresAt,
  });

  final String userId;
  final String sessionFingerprint;
  final DateTime issuedAt;
  final DateTime expiresAt;

  bool isValidAt(DateTime nowUtc) {
    if (userId.trim().isEmpty || sessionFingerprint.trim().isEmpty) {
      return false;
    }
    return nowUtc.toUtc().isBefore(expiresAt.toUtc());
  }

  bool matchesSession({
    required String userId,
    required String sessionFingerprint,
    required DateTime nowUtc,
  }) {
    return isValidAt(nowUtc) &&
        this.userId.toLowerCase() == userId.toLowerCase() &&
        this.sessionFingerprint == sessionFingerprint;
  }

  /// Never exposes session fingerprints or sensitive identifiers in logs.
  @override
  String toString() => 'VerifiedPasswordRecoveryContext(redacted)';
}

/// Auth lifecycle events relevant to password-recovery authority.
sealed class PasswordRecoveryAuthEvent {
  const PasswordRecoveryAuthEvent();
}

final class PasswordRecoveryEventEstablished extends PasswordRecoveryAuthEvent {
  const PasswordRecoveryEventEstablished(this.context);
  final VerifiedPasswordRecoveryContext context;
}

final class PasswordRecoveryEventInvalidated extends PasswordRecoveryAuthEvent {
  const PasswordRecoveryEventInvalidated();
}

/// Clock provider for deterministic expiry verification in tests.
final passwordRecoveryClockProvider = Provider<DateTime Function()>(
  (ref) => () => DateTime.now().toUtc(),
);

/// Infrastructure boundary for Supabase password-recovery deep-link events.
/// Keeps `supabase_flutter` strictly inside `lib/core/services/supabase/`.
final passwordRecoveryAuthEventsProvider =
    Provider<Stream<PasswordRecoveryAuthEvent>>((ref) {
  final client = ref.watch(supabaseClientProvider);
  final clock = ref.watch(passwordRecoveryClockProvider);
  if (client == null) return const Stream<PasswordRecoveryAuthEvent>.empty();

  return client.auth.onAuthStateChange.transform(
    StreamTransformer<AuthState, PasswordRecoveryAuthEvent>.fromHandlers(
      handleData: (data, sink) {
        final session = data.session;
        if (data.event == AuthChangeEvent.passwordRecovery) {
          if (session == null ||
              session.isExpired ||
              session.user.id.trim().isEmpty ||
              session.accessToken.trim().isEmpty) {
            sink.add(const PasswordRecoveryEventInvalidated());
            return;
          }
          final nowUtc = clock().toUtc();
          final expiresAt = session.expiresAt != null
              ? DateTime.fromMillisecondsSinceEpoch(
                  session.expiresAt! * 1000,
                  isUtc: true,
                )
              : nowUtc.add(const Duration(minutes: 15));
          sink.add(
            PasswordRecoveryEventEstablished(
              VerifiedPasswordRecoveryContext(
                userId: session.user.id,
                sessionFingerprint:
                    fingerprintRecoverySessionToken(session.accessToken),
                issuedAt: nowUtc,
                expiresAt: expiresAt,
              ),
            ),
          );
          return;
        }

        if ((data.event == AuthChangeEvent.signedOut && session == null) ||
            data.event == AuthChangeEvent.signedIn ||
            data.event == AuthChangeEvent.userUpdated) {
          sink.add(const PasswordRecoveryEventInvalidated());
        }
      },
    ),
  );
});

/// Holds the active verified password-recovery authority context.
///
/// Automatically invalidates on sign-out, session replacement, account change,
/// or expiration.
class PasswordRecoveryAuthorityController
    extends Notifier<VerifiedPasswordRecoveryContext?> {
  StreamSubscription<PasswordRecoveryAuthEvent>? _subscription;

  @override
  VerifiedPasswordRecoveryContext? build() {
    _subscription?.cancel();
    final events = ref.watch(passwordRecoveryAuthEventsProvider);
    _subscription = events.listen((event) {
      switch (event) {
        case PasswordRecoveryEventEstablished(:final context):
          establish(context);
        case PasswordRecoveryEventInvalidated():
          invalidate();
      }
    });
    ref.onDispose(() {
      _subscription?.cancel();
      _subscription = null;
    });

    // Invalidate immediately if the app session switches to a different user
    // or signs out while recovery authority was active.
    ref.listen<SessionState>(sessionControllerProvider, (previous, next) {
      final current = state;
      if (current == null) return;
      if (next.status == SessionStatus.unauthenticated) {
        state = null;
        return;
      }
      final nextUserId = next.user?.id;
      if (nextUserId != null &&
          nextUserId.toLowerCase() != current.userId.toLowerCase()) {
        state = null;
      }
    });

    return null;
  }

  void establish(VerifiedPasswordRecoveryContext context) {
    final nowUtc = ref.read(passwordRecoveryClockProvider)().toUtc();
    if (!context.isValidAt(nowUtc)) {
      state = null;
      return;
    }
    state = context;
  }

  void invalidate() {
    if (state != null) {
      state = null;
    }
  }

  VerifiedPasswordRecoveryContext? activeValidContext() {
    final current = state;
    if (current == null) return null;
    final nowUtc = ref.read(passwordRecoveryClockProvider)().toUtc();
    if (!current.isValidAt(nowUtc)) {
      return null;
    }
    return current;
  }

  bool hasValidAuthorityFor(SessionState session) {
    final ctx = activeValidContext();
    if (ctx == null) return false;
    final sessionUserId = session.user?.id;
    if (sessionUserId != null &&
        sessionUserId.toLowerCase() != ctx.userId.toLowerCase()) {
      return false;
    }
    return true;
  }
}

final passwordRecoveryAuthorityProvider = NotifierProvider<
    PasswordRecoveryAuthorityController, VerifiedPasswordRecoveryContext?>(
  PasswordRecoveryAuthorityController.new,
);

abstract interface class PasswordRecoveryUpdater {
  /// Updates the password strictly for [expectedContext] and ends the recovery
  /// session on success. Must reject replacement, expired, or missing sessions.
  Future<PasswordRecoveryUpdateResult> updatePassword(
    String newPassword, {
    required VerifiedPasswordRecoveryContext expectedContext,
  });
}

sealed class PasswordRecoveryUpdateResult {
  const PasswordRecoveryUpdateResult();
}

final class PasswordRecoveryUpdateSuccess extends PasswordRecoveryUpdateResult {
  const PasswordRecoveryUpdateSuccess();
}

final class PasswordRecoverySessionInvalid
    extends PasswordRecoveryUpdateResult {
  const PasswordRecoverySessionInvalid();
}

final class PasswordRecoveryUpdateFailed extends PasswordRecoveryUpdateResult {
  const PasswordRecoveryUpdateFailed([this.message]);
  final String? message;
}

final class _SupabasePasswordRecoveryUpdater
    implements PasswordRecoveryUpdater {
  _SupabasePasswordRecoveryUpdater(
    this._client,
    this._clock,
    this._authority,
    this._http,
    this._environment,
  );
  final SupabaseClient? _client;
  final DateTime Function() _clock;
  final VerifiedPasswordRecoveryContext? Function() _authority;
  final http.Client _http;
  final SupabaseEnvironment? _environment;
  bool _updating = false;

  @override
  Future<PasswordRecoveryUpdateResult> updatePassword(
    String newPassword, {
    required VerifiedPasswordRecoveryContext expectedContext,
  }) async {
    final client = _client;
    final session = client?.auth.currentSession;
    if (client == null || session == null) {
      return const PasswordRecoverySessionInvalid();
    }
    bool ownsRecovery() =>
        identical(_authority(), expectedContext) &&
        client.auth.currentSession?.accessToken == session.accessToken &&
        !session.isExpired &&
        expectedContext.matchesSession(
          userId: session.user.id,
          sessionFingerprint:
              fingerprintRecoverySessionToken(session.accessToken),
          nowUtc: _clock(),
        );
    if (!ownsRecovery()) {
      return const PasswordRecoverySessionInvalid();
    }
    if (_updating) return const PasswordRecoveryUpdateFailed();

    _updating = true;
    try {
      final environment = _environment;
      if (environment == null) return const PasswordRecoveryUpdateFailed();
      // GoTrue's updateUser writes the response into whichever session is
      // current at completion. This request is bound to the original token
      // and does not publish a user update into shared SDK state.
      final response = await _http.put(
        Uri.parse('${environment.url}/auth/v1/user'),
        headers: {
          'apikey': environment.publishableKey,
          'Authorization': 'Bearer ${session.accessToken}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'password': newPassword}),
      );
      if (!ownsRecovery()) return const PasswordRecoverySessionInvalid();
      if (response.statusCode != 200) {
        return const PasswordRecoveryUpdateFailed();
      }
      // The SDK clears the current session synchronously and captures its
      // token before its first await. Local scope revokes only that session.
      await client.auth.signOut(scope: SignOutScope.local);
      final authority = _authority();
      return client.auth.currentSession == null &&
              (authority == null || identical(authority, expectedContext))
          ? const PasswordRecoveryUpdateSuccess()
          : const PasswordRecoverySessionInvalid();
    } on Object {
      return ownsRecovery()
          ? const PasswordRecoveryUpdateFailed()
          : const PasswordRecoverySessionInvalid();
    } finally {
      _updating = false;
    }
  }
}

final passwordRecoveryEnvironmentProvider = Provider<SupabaseEnvironment?>(
  (_) => EnvConfig.supabaseEnvironment,
);

final passwordRecoveryHttpProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final passwordRecoveryUpdaterProvider =
    Provider<PasswordRecoveryUpdater>((ref) {
  final client = ref.watch(supabaseClientProvider);
  final clock = ref.watch(passwordRecoveryClockProvider);
  final httpClient = ref.watch(passwordRecoveryHttpProvider);
  final environment = ref.watch(passwordRecoveryEnvironmentProvider);
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
  });
  return _SupabasePasswordRecoveryUpdater(
    client,
    clock,
    () => disposed ? null : ref.read(passwordRecoveryAuthorityProvider),
    httpClient,
    environment,
  );
});
