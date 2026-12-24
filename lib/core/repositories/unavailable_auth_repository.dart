import 'package:ridex/core/errors/auth_exception.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/repositories/auth_repository.dart';

/// Fails closed when a release build has no configured authentication backend.
class UnavailableAuthRepository implements AuthRepository {
  const UnavailableAuthRepository();

  static const _message = 'Authentication is unavailable in this build.';

  @override
  Stream<void> authStateChanges() => const Stream<void>.empty();

  @override
  Future<AppUser?> restoreSession() async => null;

  @override
  Future<AppUser> continueAsDemo() =>
      Future.error(const AuthException(_message));

  @override
  Future<AppUser> signIn({required String email, required String password}) =>
      Future.error(const AuthException(_message));

  @override
  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) =>
      Future.error(const AuthException(_message));

  @override
  Future<void> signOut() async {}
}
