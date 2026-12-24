import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/errors/auth_exception.dart';
import 'package:ridex/core/repositories/unavailable_auth_repository.dart';

void main() {
  const repository = UnavailableAuthRepository();

  test('release fallback cannot create a local or demo session', () async {
    expect(await repository.restoreSession(), isNull);
    await expectLater(
        repository.continueAsDemo(), throwsA(isA<AuthException>()));
    await expectLater(
      repository.signIn(email: 'demo@ridex.app', password: '123456'),
      throwsA(isA<AuthException>()),
    );
    await expectLater(
      repository.signUp(
        name: 'Rider',
        email: 'rider@example.test',
        password: 'password',
      ),
      throwsA(isA<AuthException>()),
    );
  });
}
