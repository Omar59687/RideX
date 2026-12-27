import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/services/diagnostics/app_error_reporter.dart';
import 'package:ridex/core/widgets/google_current_location_map.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';

void main() {
  group('HeritageMapMarkers.currentLocationBlueDot', () {
    test('builds a valid BitmapDescriptor and caches by rounded DPR', () async {
      final first = await HeritageMapMarkers.currentLocationBlueDot(2.0);
      final cached = await HeritageMapMarkers.currentLocationBlueDot(2.1);

      expect(first, isA<BitmapDescriptor>());
      expect(cached, same(first));
    });
  });

  group('GoogleCurrentLocationMap', () {
    testWidgets(
      'enables native blue dot, removes red pin, and adds blue halo when point is present',
      (tester) async {
        final point = LocationPoint(latitude: 31.9539, longitude: 35.9106);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GoogleCurrentLocationMap(
                point: point,
                errorReporter: const NoopAppErrorReporter(),
              ),
            ),
          ),
        );

        final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
        expect(map.myLocationEnabled, isTrue);
        expect(map.myLocationButtonEnabled, isFalse);
        expect(map.markers, isEmpty);
        expect(map.circles, hasLength(1));

        final halo = map.circles.single;
        expect(halo.circleId, const CircleId('current-location-halo'));
        expect(halo.center, LatLng(point.latitude, point.longitude));
        expect(halo.radius, 28);
        expect(halo.fillColor.toARGB32(),
            const Color(0xFF1A73E8).withValues(alpha: 0.12).toARGB32());
      },
    );

    testWidgets(
      'disables myLocationEnabled and leaves markers/circles empty when point is null',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GoogleCurrentLocationMap(
                point: null,
                errorReporter: const NoopAppErrorReporter(),
              ),
            ),
          ),
        );

        final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
        expect(map.myLocationEnabled, isFalse);
        expect(map.myLocationButtonEnabled, isFalse);
        expect(map.markers, isEmpty);
        expect(map.circles, isEmpty);
      },
    );
  });
}
