import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ridex/app/config/env_config.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/password_recovery_service.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RecoveryTestSession extends SessionController {
  @override
  SessionState build() => const SessionState.loading();
}

void main() {
  for (final change in [
    'replacement',
    'same account',
    'sign-out',
    'expiry',
    'failure',
    'success'
  ]) {
    test('recovery completion respects $change', () async {
      const url = 'https://recovery.unit-test.invalid';
      const original = 'original-test-session';
      const replacement = 'replacement-test-session';
      final pending = Completer<http.Response>();
      final dispatched = Completer<void>();
      int updates = 0;
      int logoutRequests = 0;
      final transport = MockClient((request) async {
        if (request.url.path == '/auth/v1/user') {
          updates++;
          expect(request.headers['authorization'], 'Bearer $original');
          dispatched.complete();
          return pending.future;
        }
        expect(request.url.path, '/auth/v1/logout');
        expect(request.url.queryParameters['scope'], 'local');
        expect(request.headers['authorization'], 'Bearer $original');
        logoutRequests++;
        return http.Response('', 204);
      });
      final client = SupabaseClient(url, 'test-key', httpClient: transport);
      addTearDown(client.dispose);
      Future<void> session(String id, String token) =>
          client.auth.setInitialSession(jsonEncode({
            'access_token': token,
            'token_type': 'bearer',
            'user': {'id': id, 'aud': 'authenticated'},
          }));
      await session('rider-a', original);
      var clock = DateTime.utc(2026, 12, 20);
      final context = VerifiedPasswordRecoveryContext(
        userId: 'rider-a',
        sessionFingerprint: fingerprintRecoverySessionToken(original),
        issuedAt: clock,
        expiresAt: clock.add(const Duration(minutes: 2)),
      );
      final container = ProviderContainer(overrides: [
        sessionControllerProvider.overrideWith(_RecoveryTestSession.new),
        supabaseClientProvider.overrideWithValue(client),
        passwordRecoveryHttpProvider.overrideWithValue(transport),
        passwordRecoveryClockProvider.overrideWithValue(() => clock),
        passwordRecoveryAuthEventsProvider
            .overrideWithValue(const Stream.empty()),
        passwordRecoveryEnvironmentProvider.overrideWithValue(
          const SupabaseEnvironment(url: url, publishableKey: 'test-key'),
        ),
      ]);
      addTearDown(container.dispose);
      container
          .read(passwordRecoveryAuthorityProvider.notifier)
          .establish(context);
      final updater = container.read(passwordRecoveryUpdaterProvider);
      final result = updater.updatePassword('Example-Test-Password',
          expectedContext: context);
      await dispatched.future;
      expect(
          await updater.updatePassword('Another-Test-Password',
              expectedContext: context),
          isA<PasswordRecoveryUpdateFailed>());
      switch (change) {
        case 'replacement':
          await session('rider-b', replacement);
        case 'same account':
          await session('rider-a', replacement);
        case 'sign-out':
          await client.auth.signOut(scope: SignOutScope.local);
        case 'expiry':
          clock = clock.add(const Duration(minutes: 3));
        case 'failure':
        case 'success':
          break;
      }
      pending.complete(http.Response('{}', change == 'failure' ? 422 : 200));
      expect(updates, 1);
      if (change == 'success') {
        expect(await result, isA<PasswordRecoveryUpdateSuccess>());
        expect(client.auth.currentSession, isNull);
      } else if (change == 'failure') {
        expect(await result, isA<PasswordRecoveryUpdateFailed>());
        expect(client.auth.currentSession?.accessToken, original);
      } else {
        expect(await result, isA<PasswordRecoverySessionInvalid>());
        if (change == 'replacement' || change == 'same account') {
          expect(client.auth.currentSession?.accessToken, replacement);
        } else if (change == 'sign-out') {
          expect(client.auth.currentSession, isNull);
        }
      }
      expect(
          logoutRequests, change == 'success' || change == 'sign-out' ? 1 : 0);
    });
  }
}
