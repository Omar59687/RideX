import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/app/router/route_guards.dart';
import 'package:ridex/core/mocks/mock_data.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';

void main() {
  test('canonical Driver journey paths remain available to Drivers', () {
    final driver = SessionState.fromUser(MockData.demoDriver);
    expect(redirectForLocation('/driver/home', driver), isNull);
    for (final journeyRoute in ['/driver/arrival', '/driver/trip']) {
      expect(redirectForLocation(journeyRoute, driver), isNull);
    }
    expect(driver.role, RideRole.driver);
    final rider = SessionState.fromUser(MockData.demoRider);
    for (final journeyRoute in ['/driver/arrival', '/driver/trip']) {
      expect(redirectForLocation(journeyRoute, rider), '/rider/home');
    }
  });
}
