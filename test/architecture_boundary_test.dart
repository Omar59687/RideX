import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/driver_location.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/route_models.dart';

void main() {
  group('Phase 4 architecture boundaries', () {
    test('provider-neutral models do not import provider SDKs', () {
      for (final file in _dartFilesUnder('lib/core/models')) {
        final directives = _providerDirectives(file);
        expect(directives, isEmpty, reason: _relativePath(file));
      }
    });

    test('feature UI does not import provider SDKs directly', () {
      for (final file in _dartFilesUnder('lib/features')) {
        // The Yousuf-owned P9 backend namespace is an explicit infrastructure
        // boundary; feature presentation and contracts remain SDK-neutral.
        if (_supabaseInfrastructureFiles.contains(_relativePath(file))) {
          continue;
        }
        final directives = _providerDirectives(file);
        expect(directives, isEmpty, reason: _relativePath(file));
      }
    });

    test(
        'provider SDK directives remain within explicit infrastructure boundaries',
        () {
      final allFiles = _dartFilesUnder('lib');
      for (final file in allFiles) {
        for (final directive in _providerDirectives(file)) {
          final relativePath = _relativePath(file);
          final allowedFiles = _allowedFilesFor(directive.packageName);
          expect(
            allowedFiles,
            contains(relativePath),
            reason: '$directive in $relativePath',
          );
        }
      }
    });

    test('route contracts retain provider-neutral geometry and metrics', () {
      final origin = LocationPoint(latitude: 31.95, longitude: 35.91);
      final destination = LocationPoint(latitude: 31.96, longitude: 35.92);
      final request = RouteRequest(
        origin: origin,
        destination: destination,
      );
      final result = RouteResult(
        request: request,
        geometry: [origin, destination],
        distanceMeters: 1500,
        durationSeconds: 420,
      );

      expect(result.geometry, hasLength(2));
      expect(result.distanceMeters, 1500);
      expect(result.durationSeconds, 420);
      expect(result.origin, origin);
      expect(result.destination, destination);
    });

    test('Driver location contracts retain mobility fields and association',
        () {
      final recordedAt = DateTime.utc(2026, 9, 27, 10);
      final receivedAt = recordedAt.add(const Duration(seconds: 2));
      final point = LocationPoint(
        latitude: 31.95,
        longitude: 35.91,
        accuracyMeters: 8,
      );
      final sample = DriverLocationSample(
        point: point,
        sequence: 4,
        recordedAt: recordedAt,
        tripId: 'trip-1',
        headingDegrees: 90,
        speedMetersPerSecond: 8.5,
      );
      final saved = SavedDriverLocation(
        point: point,
        sequence: sample.sequence,
        recordedAt: sample.recordedAt,
        receivedAt: receivedAt,
        tripId: sample.tripId,
        headingDegrees: sample.headingDegrees,
        speedMetersPerSecond: sample.speedMetersPerSecond,
      );
      const availability = DriverAvailability(
        state: DriverAvailabilityState.onTrip,
        activeTripId: 'trip-1',
      );

      expect(saved.sequence, 4);
      expect(saved.recordedAt, recordedAt);
      expect(saved.receivedAt, receivedAt);
      expect(saved.point.accuracyMeters, 8);
      expect(saved.headingDegrees, 90);
      expect(saved.speedMetersPerSecond, 8.5);
      expect(availability.canShareLocation, isTrue);
      expect(availability.activeTripId, saved.tripId);
    });
  });
}

const _googleMapAdapterFiles = {
  'lib/core/widgets/google_admin_operations_map.dart',
  'lib/core/widgets/google_current_location_map.dart',
  'lib/core/widgets/google_location_selection_map.dart',
  'lib/core/widgets/google_rider_live_map_renderer.dart',
  'lib/core/widgets/google_canonical_driver_map.dart',
  'lib/core/widgets/google_driver_journey_map.dart',
};

const _geolocatorAdapterFiles = {
  'lib/core/services/location/geolocator_location_service.dart',
  'lib/core/services/driver_location/geolocator_driver_gps_stream_service.dart',
};

const _supabaseInfrastructureFiles = {
  'lib/app/bootstrap.dart',
  'lib/core/providers/driver_tracking_providers.dart',
  'lib/core/providers/repositories_providers.dart',
  'lib/core/repositories/canonical_payment_repository.dart',
  'lib/core/repositories/supabase_home_availability_repository.dart',
  'lib/core/repositories/supabase_driver_completion_source.dart',
  'lib/core/repositories/canonical_trip_reconciliation_repository.dart',
  // A05 uses only session-bound, participant-RLS SELECTs; no matching RPCs.
  'lib/core/repositories/cash_booking_assignment_repository.dart',
  // Phase 7 Rider adapters: authenticated Supabase reads and guarded commands.
  'lib/core/repositories/supabase_rider_booking_search_repository.dart',
  'lib/core/repositories/supabase_rider_matching_request_repository.dart',
  'lib/core/repositories/supabase_rider_trip_tracking_repository.dart',
  'lib/core/repositories/supabase_rider_trip_cancellation_repository.dart',
  'lib/core/repositories/supabase_admin_payment_reader.dart',
  // Admin and Driver account repositories own their Supabase clients.
  'lib/core/repositories/supabase_admin_console.dart',
  'lib/core/repositories/supabase_admin_directory.dart',
  'lib/core/repositories/supabase_admin_trip_finance.dart',
  'lib/core/repositories/supabase_admin_operations_reader.dart',
  'lib/core/repositories/supabase_driver_account_repository.dart',
  'lib/core/repositories/rider_canonical_trip_detail_repository.dart',
  'lib/core/repositories/supabase_auth_repository.dart',
  'lib/core/repositories/supabase_driver_trip_completion_repository.dart',
  // The R03 receipt RPC remains inside this verified infrastructure adapter.
  'lib/core/repositories/supabase_driver_cash_completion_composition.dart',
  'lib/core/repositories/supabase_profile_repository.dart',
  // Phase 8 explicit read adapters; both keep provider SDK usage out of
  // presentation and use authenticated, scoped database reads.
  'lib/core/repositories/supabase_driver_trip_history_repository.dart',
  'lib/core/repositories/supabase_rider_history_summary_repository.dart',
  'lib/features/rider_payments/data/supabase_rider_financial_reader.dart',
  'lib/features/driver_application/data/become_driver_repository.dart',
  'lib/core/services/driver_location/supabase_driver_location_service.dart',
  'lib/core/services/driver_location/supabase_driver_tracking_connection.dart',
  'lib/core/services/fare/supabase_fare_lock_reader.dart',
  'lib/core/services/places/supabase_place_service.dart',
  'lib/core/services/routes/supabase_route_service.dart',
  'lib/core/services/supabase/auth_service.dart',
  'lib/core/services/supabase/password_recovery_service.dart',
  'lib/core/services/supabase/profile_service.dart',
  'lib/core/services/supabase/rider_avatar_repository.dart',
  'lib/features/p9_backend/supabase_notification_realtime.dart',
  'lib/features/rider_home/data/supabase_saved_places_storage.dart',
  'lib/core/services/supabase/supabase_client_provider.dart',
  'lib/core/services/supabase/supabase_initialization_provenance.dart',
  // P7-D02/D04: authenticated, read-only Realtime infrastructure adapters.
  'lib/core/services/trips/supabase_trip_realtime_source.dart',
  'lib/core/services/trips/supabase_rider_trip_location_source.dart',
  // P9-Y01 concrete adapter; presentation contracts remain SDK-neutral.
  'lib/features/p9_backend/supabase_rider_profile_adapter.dart',
  // P9-Y02 through Y05 adapters are concrete infrastructure; feature
  // presentation contracts remain SDK-neutral.
  'lib/features/p9_backend/supabase_notification_adapter.dart',
  'lib/features/p9_backend/supabase_rating_adapter.dart',
  'lib/features/p9_backend/supabase_help_request_adapter.dart',
  'lib/features/p9_backend/supabase_admin_adapter.dart',
  'lib/features/p9_backend/supabase_driver_admin_bridge.dart',
  // P9-Y06B bridges bind Sanad's presentation API to authenticated backend
  // adapters and resolve role/session state from Supabase infrastructure.
  'lib/features/p9_backend/engagement_actor_source.dart',
  'lib/features/p9_backend/supabase_engagement_notification_bridge.dart',
  'lib/features/p9_backend/supabase_trip_rating_bridge.dart',
};

Iterable<File> _dartFilesUnder(String relativeDirectory) {
  return Directory(_path(relativeDirectory))
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'));
}

Set<_ProviderDirective> _providerDirectives(File file) {
  final source = file.readAsStringSync();
  final directives = <_ProviderDirective>{};
  for (final packageName in const [
    'google_maps_flutter',
    'geolocator',
    'supabase',
    'supabase_flutter',
  ]) {
    final pattern = RegExp(
      "^\\s*(?:import|export)\\s+['\"]package:$packageName/[^'\"]+['\"]",
      multiLine: true,
    );
    if (pattern.hasMatch(source)) {
      directives.add(_ProviderDirective(packageName));
    }
  }
  return directives;
}

Set<String> _allowedFilesFor(String packageName) {
  return switch (packageName) {
    'google_maps_flutter' => _googleMapAdapterFiles,
    'geolocator' => _geolocatorAdapterFiles,
    'supabase' || 'supabase_flutter' => _supabaseInfrastructureFiles,
    _ => const {},
  };
}

String _path(String relativePath) =>
    Directory.current.uri.resolve(relativePath).toFilePath();

String _relativePath(File file) {
  final root = Directory.current.uri.toFilePath();
  return file.absolute.path.substring(root.length).replaceAll('\\', '/');
}

class _ProviderDirective {
  const _ProviderDirective(this.packageName);

  final String packageName;

  @override
  bool operator ==(Object other) =>
      other is _ProviderDirective && other.packageName == packageName;

  @override
  int get hashCode => packageName.hashCode;

  @override
  String toString() => 'package:$packageName';
}
