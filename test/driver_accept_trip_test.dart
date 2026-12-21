import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';

void main() {
  test('legacy Driver preview paths redirect to canonical Driver Home', () {
    final driver = SessionState.fromUser(MockData.demoDriver);
    expect(redirectForLocation('/driver/home', driver), isNull);
    for (final previewRoute in ['/driver/arrival', '/driver/trip']) {
      expect(redirectForLocation(previewRoute, driver), '/driver/home');
    }
    expect(driver.role, RideRole.driver);
  });
}
