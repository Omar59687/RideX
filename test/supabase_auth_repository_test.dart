import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/errors/auth_exception.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_authority.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/repositories/supabase_auth_repository.dart';
import 'package:ridex/core/services/supabase/auth_service.dart';
import 'package:ridex/core/services/supabase/profile_service.dart';
import 'package:ridex/core/services/supabase/supabase_initialization_provenance.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supa;

void main() {
  const sampleUser = AppUser(
    id: 'user-1',
    name: 'Zaid Mansour',
    email: 'zaid@example.com',
    role: RideRole.rider,
  );

  supa.User makeSupaUser({String id = 'user-1'}) => supa.User(
        id: id,
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );

  supa.Session makeSession(supa.User user) => supa.Session(
        accessToken: 'access-token',
        tokenType: 'bearer',
        user: user,
      );

  group('SupabaseAuthRepository email normalization', () {
    test('normalizes email before calling AuthService.signIn', () async {
      final authService = _FakeAuthService(
        signInHandler: (email, password) async {
          final user = makeSupaUser();
          return supa.AuthResponse(session: makeSession(user), user: user);
        },
      );
      final repo = SupabaseAuthRepository(
        authService: authService,
        profileService: _FakeProfileService(user: sampleUser),
      );

      await repo.signIn(
        email: '  Zaid.Mansour@Example.COM  ',
        password: 'password123',
      );

      expect(authService.lastSignInEmail, 'zaid.mansour@example.com');
    });

    test('normalizes email before calling AuthService.signUp', () async {
      final authService = _FakeAuthService(
        signUpHandler: (email, password, metadata) async {
          final user = makeSupaUser();
          return supa.AuthResponse(session: makeSession(user), user: user);
        },
      );
      final repo = SupabaseAuthRepository(
        authService: authService,
        profileService: _FakeProfileService(user: sampleUser),
      );

      await repo.signUp(
        name: '  Zaid Mansour  ',
        email: '  Zaid.Mansour@Example.COM  ',
        password: 'password123',
      );

      expect(authService.lastSignUpEmail, 'zaid.mansour@example.com');
      expect(authService.lastSignUpMetadata?['display_name'], 'Zaid Mansour');
      expect(authService.lastSignUpMetadata?.containsKey('phone'), isFalse);
    });

    test('normalizes valid Jordan phone into signUp metadata', () async {
      final authService = _FakeAuthService(
        signUpHandler: (email, password, metadata) async {
          final user = makeSupaUser();
          return supa.AuthResponse(session: makeSession(user), user: user);
        },
      );
      final repo = SupabaseAuthRepository(
        authService: authService,
        profileService: _FakeProfileService(user: sampleUser),
      );

      for (final (input, expected) in [
        ('0791234567', '+962791234567'),
        ('781234567', '+962781234567'),
        ('+962 77 123 4567', '+962771234567'),
      ]) {
        await repo.signUp(
          name: 'Zaid Mansour',
          email: 'zaid@example.com',
          password: 'password123',
          phone: input,
        );
        expect(authService.lastSignUpMetadata?['phone'], expected);
      }
    });

    test('omits empty or invalid phone from signUp metadata', () async {
      final authService = _FakeAuthService(
        signUpHandler: (email, password, metadata) async {
          final user = makeSupaUser();
          return supa.AuthResponse(session: makeSession(user), user: user);
        },
      );
      final repo = SupabaseAuthRepository(
        authService: authService,
        profileService: _FakeProfileService(user: sampleUser),
      );

      for (final input in [null, '', '   ', '12345', '+962761234567']) {
        await repo.signUp(
          name: 'Zaid Mansour',
          email: 'zaid@example.com',
          password: 'password123',
          phone: input,
        );
        expect(authService.lastSignUpMetadata?.containsKey('phone'), isFalse);
      }
    });
  });

  group('SupabaseAuthRepository ProfileException propagation', () {
    test('rethrows ProfileException from signIn', () async {
      final authService = _FakeAuthService(
        signInHandler: (email, password) async {
          final user = makeSupaUser();
          return supa.AuthResponse(session: makeSession(user), user: user);
        },
      );
      final repo = SupabaseAuthRepository(
        authService: authService,
        profileService: _FakeProfileService(
          error: const ProfileException('Your account profile is missing.'),
        ),
      );

      await expectLater(
        repo.signIn(email: 'zaid@example.com', password: 'password123'),
        throwsA(
          isA<ProfileException>().having(
            (e) => e.message,
            'message',
            'Your account profile is missing.',
          ),
        ),
      );
    });

    test('rethrows ProfileException from signUp', () async {
      final authService = _FakeAuthService(
        signUpHandler: (email, password, metadata) async {
          final user = makeSupaUser();
          return supa.AuthResponse(session: makeSession(user), user: user);
        },
      );
      final repo = SupabaseAuthRepository(
        authService: authService,
        profileService: _FakeProfileService(
          error: const ProfileException('Your account profile is invalid.'),
        ),
      );

      await expectLater(
        repo.signUp(
          name: 'Zaid',
          email: 'zaid@example.com',
          password: 'password123',
        ),
        throwsA(
          isA<ProfileException>().having(
            (e) => e.message,
            'message',
            'Your account profile is invalid.',
          ),
        ),
      );
    });
  });

  group('SupabaseAuthRepository error mapping', () {
    final cases = <(supa.AuthException, String)>[
      (
        const supa.AuthApiException(
          'For security purposes, you can only request this after 60 seconds.',
          statusCode: '429',
          code: 'over_email_send_rate_limit',
        ),
        'Too many requests. Please wait a moment and try again.',
      ),
      (
        const supa.AuthApiException(
          'Password should be at least 6 characters.',
          statusCode: '422',
          code: 'weak_password',
        ),
        'Please choose a stronger password.',
      ),
      (
        const supa.AuthApiException(
          'Signups not allowed for this instance',
          statusCode: '422',
          code: 'signup_disabled',
        ),
        'New account sign-ups are currently disabled.',
      ),
      (
        const supa.AuthApiException(
          'Phone logins are disabled',
          statusCode: '422',
          code: 'phone_provider_disabled',
        ),
        'Phone sign-in is currently disabled.',
      ),
      (
        const supa.AuthApiException(
          'Unable to validate email address: invalid format',
          statusCode: '400',
          code: 'email_address_invalid',
        ),
        'Please enter a valid email address.',
      ),
      (
        const supa.AuthApiException(
          'Database error saving new user',
          statusCode: '500',
          code: 'unexpected_failure',
        ),
        'We could not finish setting up your account. Please try again.',
      ),
      (
        const supa.AuthException(
          'Authentication is unavailable.',
          statusCode: '503',
          code: 'over_email_send_rate_limit',
        ),
        'Too many requests. Please wait a moment and try again.',
      ),
      (
        const supa.AuthException('Authentication is unavailable.'),
        'Authentication is unavailable. Please try again.',
      ),
    ];

    for (final (sdkError, expectedMessage) in cases) {
      test(
          'maps ${sdkError.runtimeType}(code=${sdkError.code}, status=${sdkError.statusCode})',
          () async {
        final authService = _FakeAuthService(
          signUpHandler: (_, __, ___) async => throw sdkError,
        );
        final repo = SupabaseAuthRepository(
          authService: authService,
          profileService: _FakeProfileService(user: sampleUser),
        );

        await expectLater(
          repo.signUp(
            name: 'Zaid',
            email: 'zaid@example.com',
            password: 'password123',
          ),
          throwsA(
            isA<AuthException>().having(
              (e) => e.message,
              'message',
              expectedMessage,
            ),
          ),
        );
      });
    }

    test('signUp with null session throws confirmation-required message',
        () async {
      final authService = _FakeAuthService(
        signUpHandler: (_, __, ___) async =>
            supa.AuthResponse(session: null, user: makeSupaUser()),
      );
      final repo = SupabaseAuthRepository(
        authService: authService,
        profileService: _FakeProfileService(user: sampleUser),
      );

      await expectLater(
        repo.signUp(
          name: 'Zaid',
          email: 'zaid@example.com',
          password: 'password123',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            'Account created. Please confirm your email before signing in.',
          ),
        ),
      );
    });
  });
}

class _FakeAuthService implements AuthService {
  _FakeAuthService({
    this.signInHandler,
    this.signUpHandler,
  });

  final Future<supa.AuthResponse> Function(String email, String password)?
      signInHandler;
  final Future<supa.AuthResponse> Function(
    String email,
    String password,
    Map<String, dynamic> metadata,
  )? signUpHandler;

  String? lastSignInEmail;
  String? lastSignUpEmail;
  Map<String, dynamic>? lastSignUpMetadata;

  @override
  supa.Session? get currentSession => null;

  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();

  @override
  Future<supa.AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    lastSignInEmail = email;
    return signInHandler!(email, password);
  }

  @override
  Future<supa.AuthResponse> signUp({
    required String email,
    required String password,
    required Map<String, dynamic> metadata,
  }) {
    lastSignUpEmail = email;
    lastSignUpMetadata = metadata;
    return signUpHandler!(email, password, metadata);
  }

  @override
  Future<void> signOut() async {}

  @override
  Future<void> resetPasswordForEmail(String email) async {}

  @override
  Future<void> dispose() async {}

  @override
  Stream<DriverAuthEvent> driverAuthEvents() =>
      const Stream<DriverAuthEvent>.empty();

  @override
  SupabaseDriverAuthorityBinding driverBinding(
          VerifiedSupabaseDriverAccess access) =>
      throw UnimplementedError();

  @override
  DriverAuthorityLifecycle get driverLifecycle => throw UnimplementedError();

  @override
  void revokeSession() {}
}

class _FakeProfileService implements ProfileService {
  _FakeProfileService({this.user, this.error});

  final AppUser? user;
  final Object? error;

  @override
  Future<AppUser> fetchAppUser(String userId) async {
    if (error != null) throw error!;
    return user!;
  }
}
