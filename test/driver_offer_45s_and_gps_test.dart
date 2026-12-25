import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/diagnostics/app_error_reporter.dart';
import 'package:ridex/core/services/driver_location/driver_gps_stream_service.dart';
import 'package:ridex/core/services/driver_location/geolocator_driver_gps_stream_service.dart';
import 'package:ridex/features/driver_flow/data/canonical_driver_offer_discovery_port.dart';
import 'package:ridex/features/driver_flow/data/polling_canonical_driver_offer_delivery.dart';
import 'package:ridex/features/driver_flow/domain/canonical_driver_delivery.dart';

import 'helpers/canonical_driver_presentation_harness.dart' show driverSession;
import 'helpers/fake_canonical_driver_port.dart' as f;

class _DiscoveryPort extends f.FakeCanonicalDriverPort
    implements CanonicalDriverOfferDiscoveryPort {
  _DiscoveryPort(this.rows);

  final List<Map<String, Object?>> rows;

  @override
  Future<List<Map<String, Object?>>> readOfferedRows(DateTime after) async =>
      rows.map(Map<String, Object?>.of).toList();
}

Map<String, Object?> _offerRowWithTtl(Duration ttl) => {
      ...f.offerRow(),
      'offered_at': f.now.toIso8601String(),
      'expires_at': f.now.add(ttl).toIso8601String(),
    };

Position _position(DateTime observedAt) => Position(
      longitude: 35.9106,
      latitude: 31.9539,
      timestamp: observedAt,
      accuracy: 12,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 90,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

void main() {
  group('PollingCanonicalDriverOfferDelivery TTL bounds', () {
    for (final entry in <String, ({Duration ttl, bool shouldAccept})>{
      'accepts 45-second offer': (
        ttl: const Duration(seconds: 45),
        shouldAccept: true,
      ),
      'accepts 15-second offer': (
        ttl: const Duration(seconds: 15),
        shouldAccept: true,
      ),
      'rejects 10-second offer': (
        ttl: const Duration(seconds: 10),
        shouldAccept: false,
      ),
      'rejects 90-second offer': (
        ttl: const Duration(seconds: 90),
        shouldAccept: false,
      ),
    }.entries) {
      testWidgets(entry.key, (tester) async {
        final session = ValueNotifier<SessionState>(driverSession());
        final authority = ValueNotifier<int>(0);
        final events = <CanonicalDriverDeliverySignal>[];
        final delivery = PollingCanonicalDriverOfferDelivery(
          port: _DiscoveryPort([_offerRowWithTtl(entry.value.ttl)]),
          session: session,
          authorityInvalidations: authority,
          enabled: true,
          clock: () => f.now,
        );
        final sub = delivery.signals.listen(events.add);
        try {
          await tester.pump();
          await tester.pump();
          final offerHints = events.whereType<CanonicalDriverOfferHint>();
          if (entry.value.shouldAccept) {
            expect(offerHints, hasLength(1));
            expect(offerHints.single.offerId, f.offerId);
          } else {
            expect(offerHints, isEmpty);
          }
        } finally {
          unawaited(sub.cancel());
          delivery.dispose();
          session.dispose();
          authority.dispose();
          await tester.pump();
        }
      });
    }
  });

  group('GeolocatorDriverGpsStreamService Android fused settings', () {
    test('uses fused location (forceLocationManager: false) on Android', () {
      final previousPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = previousPlatform;
      });

      fakeAsync((time) {
        LocationSettings? streamSettings;
        LocationSettings? snapshotSettings;
        final now = DateTime.utc(2026, 12, 26, 10, 0);
        final source = StreamController<Position>();
        final service = GeolocatorDriverGpsStreamService(
          errorReporter: const NoopAppErrorReporter(),
          clock: () => now,
          positionStream: (settings) {
            streamSettings = settings;
            return source.stream;
          },
          currentPosition: (settings) async {
            snapshotSettings = settings;
            return _position(now);
          },
        );

        final sub = service
            .foregroundFixes(DriverGpsTrackingConfig.available)
            .listen((_) {});
        time.flushMicrotasks();
        time.elapse(const Duration(seconds: 20));

        expect(streamSettings, isA<AndroidSettings>());
        expect(
          (streamSettings! as AndroidSettings).forceLocationManager,
          isFalse,
        );
        expect(snapshotSettings, isA<AndroidSettings>());
        expect(
          (snapshotSettings! as AndroidSettings).forceLocationManager,
          isFalse,
        );

        sub.cancel();
        source.close();
        time.flushMicrotasks();
      });
    });
  });
}
