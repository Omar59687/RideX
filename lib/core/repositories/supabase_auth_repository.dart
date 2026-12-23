import 'package:flutter/foundation.dart';
import 'package:ridex/core/errors/auth_exception.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/repositories/auth_repository.dart';
import 'package:ridex/core/services/supabase/auth_service.dart';
import 'package:ridex/core/services/supabase/profile_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supa;

class SupabaseAuthRepository
    implements AuthRepository, PasswordRecoveryRepository {
  const SupabaseAuthRepository({
    required AuthService authService,
    required ProfileService profileService,
  })  : _authService = authService,
        _profileService = profileService;

  final AuthService _authService;
  final ProfileService _profileService;

  @override
  Stream<void> authStateChanges() => _authService.authStateChanges();

  @override
  Future<AppUser?> restoreSession() async {
    final session = _authService.currentSession;
    final user = session?.user;
    if (user == null) {
      return null;
    }
    return _profileService.fetchAppUser(user.id);
  }

  @override
  Future<AppUser> continueAsDemo() async {
    throw const AuthException(
        'Demo authentication is unavailable when Supabase is configured.');
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    try {
      final response = await _authService.signIn(
        email: normalizedEmail,
        password: password,
      );
      final user = response.user;
      if (user == null) {
        throw const AuthException(
            'Unable to sign in right now. Please try again.');
      }
      return _profileService.fetchAppUser(user.id);
    } on ProfileException {
      rethrow;
    } on AuthException {
      rethrow;
    } on supa.AuthApiException catch (error) {
      throw AuthException(_mapAuthError(error));
    } on supa.AuthException catch (error) {
      throw AuthException(_mapAuthError(error));
    } catch (_) {
      throw const AuthException('Something went wrong while signing in.');
    }
  }

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final normalizedPhone = _normalizeOptionalJordanPhone(phone);
    final metadata = <String, dynamic>{
      'display_name': name.trim(),
      if (normalizedPhone != null) 'phone': normalizedPhone,
    };
    try {
      final response = await _authService.signUp(
        email: normalizedEmail,
        password: password,
        metadata: metadata,
      );
      final user = response.user;
      if (user == null) {
        throw const AuthException(
            'Account creation did not complete. Please try again.');
      }
      if (response.session == null) {
        throw const AuthException(
            'Account created. Please confirm your email before signing in.');
      }
      return _profileService.fetchAppUser(user.id);
    } on ProfileException {
      rethrow;
    } on AuthException {
      rethrow;
    } on supa.AuthApiException catch (error) {
      throw AuthException(_mapAuthError(error));
    } on supa.AuthException catch (error) {
      throw AuthException(_mapAuthError(error));
    } catch (_) {
      throw const AuthException(
          'Something went wrong while creating your account.');
    }
  }

  @override
  Future<void> signOut() => _authService.signOut();

  @override
  Future<void> resetPasswordForEmail({required String email}) async {
    try {
      await _authService.resetPasswordForEmail(email);
    } on AuthException {
      rethrow;
    } on supa.AuthApiException catch (error) {
      throw AuthException(_mapAuthError(error));
    } on supa.AuthException catch (error) {
      throw AuthException(_mapAuthError(error));
    } catch (_) {
      throw const AuthException(
          'Unable to send a password reset link right now.');
    }
  }

  String _mapAuthError(supa.AuthException error) {
    final code = error.code?.toLowerCase();
    final statusCode = error.statusCode;
    final message = error.message.toLowerCase();
    debugPrint(
      'Supabase auth error: code=${error.code}, statusCode=$statusCode',
    );
    if (message.contains('invalid login credentials')) {
      return 'Incorrect email or password.';
    }
    if (message.contains('email not confirmed')) {
      return 'Please confirm your email before signing in.';
    }
    if (message.contains('user already registered')) {
      return 'This email is already registered.';
    }
    if (code == 'over_email_send_rate_limit' ||
        statusCode == '429' ||
        message.contains('over_email_send_rate_limit') ||
        message.contains('rate limit')) {
      return 'Too many requests. Please wait a moment and try again.';
    }
    if (code == 'weak_password' ||
        message.contains('weak_password') ||
        message.contains('weak password') ||
        message.contains('password is too weak') ||
        message.contains('password should be at least')) {
      return 'Please choose a stronger password.';
    }
    if (code == 'signup_disabled' ||
        message.contains('signup_disabled') ||
        message.contains('signups not allowed') ||
        message.contains('sign up is disabled')) {
      return 'New account sign-ups are currently disabled.';
    }
    if (code == 'phone_provider_disabled' ||
        message.contains('phone_provider_disabled') ||
        message.contains('phone logins are disabled')) {
      return 'Phone sign-in is currently disabled.';
    }
    if (code == 'email_address_invalid' ||
        message.contains('email_address_invalid') ||
        message.contains('invalid email') ||
        message.contains('unable to validate email')) {
      return 'Please enter a valid email address.';
    }
    if (code == 'unexpected_failure' ||
        message.contains('database error saving new user') ||
        message.contains('unexpected_failure')) {
      return 'We could not finish setting up your account. Please try again.';
    }
    return 'Authentication is unavailable. Please try again.';
  }

  String? _normalizeOptionalJordanPhone(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    var digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('00962')) {
      digits = digits.substring(2);
    }
    if (digits.startsWith('0')) {
      digits = '962${digits.substring(1)}';
    }
    if (digits.startsWith('7')) {
      digits = '962$digits';
    }
    final normalized = digits.startsWith('962') ? '+$digits' : trimmed;
    if (!RegExp(r'^\+9627[789]\d{7}$').hasMatch(normalized)) {
      return null;
    }
    return normalized;
  }
}
