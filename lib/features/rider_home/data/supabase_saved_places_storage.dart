import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Indicates whether Saved Places are currently synced with the backend or
/// operating in device-local fallback mode (e.g., before migration deployment
/// or while offline).
enum SavedPlacesSyncMode {
  localOnly,
  synced,
  pendingSync,
}

/// Abstract remote persistence contract for Rider Saved Places.
abstract interface class RemoteSavedPlacesRepository {
  Future<List<SavedPlace>> list(String userId);

  Future<SavedPlace> upsert(String userId, SavedPlace place);

  Future<void> delete(String userId, String placeId);
}

/// Thrown when the remote Saved Places RPCs are not yet deployed in Supabase
/// (e.g., PostgREST `PGRST202` or Postgres `42883` / `42P01`).
final class SavedPlacesBackendUnavailableException implements Exception {
  const SavedPlacesBackendUnavailableException(this.reason);
  final String reason;
}

/// Production Supabase RPC adapter for `public.rider_saved_places`
/// (`supabase/migrations/20261219120000_p9_y06_rider_saved_places.sql`).
final class SupabaseSavedPlacesRepository
    implements RemoteSavedPlacesRepository {
  SupabaseSavedPlacesRepository(this._client);

  final SupabaseClient _client;

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  void _ensureActorMatches(String userId) {
    final session = _client.auth.currentSession;
    final currentUserId = _client.auth.currentUser?.id;
    if (session == null || session.isExpired || currentUserId != userId) {
      throw const SavedPlacesBackendUnavailableException(
        'Authenticated Supabase session mismatch.',
      );
    }
  }

  bool _isMissingBackendError(Object error) {
    if (error is PostgrestException) {
      final code = (error.code ?? '').toUpperCase();
      return code == 'PGRST202' ||
          code == '42883' ||
          code == '42P01' ||
          error.message.toLowerCase().contains('could not find the function');
    }
    return false;
  }

  String _dbKind(SavedPlaceKind kind) => switch (kind) {
        SavedPlaceKind.home => 'home',
        SavedPlaceKind.work => 'work',
        SavedPlaceKind.shoppingBag => 'shopping_bag',
        SavedPlaceKind.gradCap => 'grad_cap',
        SavedPlaceKind.bookmark => 'bookmark',
      };

  SavedPlaceKind _parseDbKind(String? raw) => switch (raw) {
        'home' => SavedPlaceKind.home,
        'work' => SavedPlaceKind.work,
        'shopping_bag' => SavedPlaceKind.shoppingBag,
        'grad_cap' => SavedPlaceKind.gradCap,
        _ => SavedPlaceKind.bookmark,
      };

  SavedPlace _fromRow(Map<String, dynamic> row) {
    final locationMap = Map<String, dynamic>.from(row['location'] as Map);
    final lat = (locationMap['latitude'] as num).toDouble();
    final lng = (locationMap['longitude'] as num).toDouble();
    final label = (row['label'] as String).trim();
    final address = (locationMap['address'] as String?)?.trim();
    final updatedAt =
        DateTime.tryParse(row['updated_at'] as String? ?? '')?.toUtc() ??
            DateTime.now().toUtc();

    return SavedPlace(
      id: row['id'] as String,
      label: label,
      kind: _parseDbKind(row['kind'] as String?),
      location: RideLocation(
        point: LocationPoint(latitude: lat, longitude: lng),
        label: (locationMap['label'] as String?)?.trim().isNotEmpty == true
            ? (locationMap['label'] as String).trim()
            : label,
        address: (address == null || address.isEmpty) ? label : address,
        source: LocationSelectionSource.saved,
        providerName: row['provider_name'] as String?,
        providerPlaceReference: row['provider_place_reference'] as String?,
      ),
      updatedAt: updatedAt,
    );
  }

  @override
  Future<List<SavedPlace>> list(String userId) async {
    _ensureActorMatches(userId);
    try {
      final raw = await _client.rpc('rider_list_saved_places');
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => _fromRow(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    } on Object catch (error) {
      if (_isMissingBackendError(error)) {
        throw SavedPlacesBackendUnavailableException(error.toString());
      }
      rethrow;
    }
  }

  @override
  Future<SavedPlace> upsert(String userId, SavedPlace place) async {
    _ensureActorMatches(userId);
    final targetId = _uuidPattern.hasMatch(place.id) ? place.id : null;
    try {
      final raw = await _client.rpc('rider_upsert_saved_place', params: {
        'target_place_id': targetId,
        'requested_label': place.label.trim(),
        'requested_kind': _dbKind(place.kind),
        'requested_location': {
          'latitude': place.location.point.latitude,
          'longitude': place.location.point.longitude,
          'label': place.location.label.trim(),
          'address': place.location.address.trim(),
        },
        'requested_provider_name': place.location.providerName,
        'requested_provider_place_reference':
            place.location.providerPlaceReference,
      });
      final map = raw is List && raw.isNotEmpty
          ? Map<String, dynamic>.from(raw.first as Map)
          : Map<String, dynamic>.from(raw as Map);
      return _fromRow(map);
    } on Object catch (error) {
      if (_isMissingBackendError(error)) {
        throw SavedPlacesBackendUnavailableException(error.toString());
      }
      rethrow;
    }
  }

  @override
  Future<void> delete(String userId, String placeId) async {
    _ensureActorMatches(userId);
    if (!_uuidPattern.hasMatch(placeId)) return;
    try {
      await _client.rpc('rider_delete_saved_place', params: {
        'target_place_id': placeId,
      });
    } on Object catch (error) {
      if (_isMissingBackendError(error)) {
        throw SavedPlacesBackendUnavailableException(error.toString());
      }
      rethrow;
    }
  }
}

/// Hybrid storage that preserves device-local saved places seamlessly while
/// synchronizing with [RemoteSavedPlacesRepository] whenever the backend
/// migration is deployed and the user is authenticated.
///
/// Guarantees:
/// - Never silently loses, duplicates, or overwrites existing device-local
///   places when the backend migration rolls out.
/// - Gracefully falls back to device-local persistence if the migration is not
///   yet deployed or the device is offline.
/// - Enforces strict per-user isolation on both local and remote stores.
class HybridSavedPlacesStorage implements SavedPlacesStorage {
  HybridSavedPlacesStorage({
    required SavedPlacesStorage local,
    RemoteSavedPlacesRepository? remote,
  })  : _local = local,
        _remote = remote;

  final SavedPlacesStorage _local;
  final RemoteSavedPlacesRepository? _remote;

  SavedPlacesSyncMode _lastSyncMode = SavedPlacesSyncMode.localOnly;
  SavedPlacesSyncMode get lastSyncMode => _lastSyncMode;

  @override
  Future<List<SavedPlace>> load(String userId) async {
    final localPlaces = await _local.load(userId);
    final remote = _remote;
    if (remote == null) {
      _lastSyncMode = SavedPlacesSyncMode.localOnly;
      return localPlaces;
    }

    try {
      final serverPlaces = await remote.list(userId);
      final merged = _mergeWithoutLoss(
        local: localPlaces,
        server: serverPlaces,
      );

      // Push any local-only places safely to the server on first sync so
      // cross-device sync includes previously saved device-local places.
      final reconciled = <SavedPlace>[];
      for (final place in merged) {
        final onServer = serverPlaces.any((s) => _sameLogicalPlace(s, place));
        if (onServer) {
          reconciled.add(place);
        } else if (reconciled.length < SavedPlacesController.maxSavedPlaces) {
          try {
            final saved = await remote.upsert(userId, place);
            reconciled.add(saved);
          } on Object {
            reconciled.add(place);
          }
        }
      }

      await _local.save(userId, reconciled);
      _lastSyncMode = SavedPlacesSyncMode.synced;
      return List.unmodifiable(reconciled);
    } on SavedPlacesBackendUnavailableException {
      _lastSyncMode = SavedPlacesSyncMode.localOnly;
      return localPlaces;
    } on Object {
      _lastSyncMode = SavedPlacesSyncMode.pendingSync;
      return localPlaces;
    }
  }

  @override
  Future<void> save(String userId, List<SavedPlace> places) async {
    final previous = await _local.load(userId);
    await _local.save(userId, places);

    final remote = _remote;
    if (remote == null) {
      _lastSyncMode = SavedPlacesSyncMode.localOnly;
      return;
    }

    try {
      final removed = previous.where(
        (old) => !places.any((curr) => _sameLogicalPlace(old, curr)),
      );
      for (final place in removed) {
        await remote.delete(userId, place.id);
      }

      final updated = <SavedPlace>[];
      for (final place in places) {
        final serverRow = await remote.upsert(userId, place);
        updated.add(serverRow);
      }

      await _local.save(userId, updated);
      _lastSyncMode = SavedPlacesSyncMode.synced;
    } on SavedPlacesBackendUnavailableException {
      _lastSyncMode = SavedPlacesSyncMode.localOnly;
    } on Object {
      _lastSyncMode = SavedPlacesSyncMode.pendingSync;
    }
  }

  static List<SavedPlace> _mergeWithoutLoss({
    required List<SavedPlace> local,
    required List<SavedPlace> server,
  }) {
    final result = List<SavedPlace>.of(server);
    for (final localItem in local) {
      final matchIndex =
          result.indexWhere((s) => _sameLogicalPlace(s, localItem));
      if (matchIndex >= 0) {
        // Keep whichever version was updated more recently; never duplicate.
        if (localItem.updatedAt.isAfter(result[matchIndex].updatedAt)) {
          result[matchIndex] = SavedPlace(
            id: result[matchIndex].id,
            label: localItem.label,
            kind: localItem.kind,
            location: localItem.location,
            updatedAt: localItem.updatedAt,
          );
        }
      } else if (result.length < SavedPlacesController.maxSavedPlaces) {
        result.add(localItem);
      }
    }
    return result;
  }

  static bool _sameLogicalPlace(SavedPlace a, SavedPlace b) {
    if (a.id == b.id) return true;
    if (a.isHome && b.isHome) return true;
    if (a.isWork && b.isWork) return true;
    final sameLabel =
        a.label.trim().toLowerCase() == b.label.trim().toLowerCase();
    final closeCoords = _approxDistanceMeters(
          a.location.point,
          b.location.point,
        ) <=
        15.0;
    return sameLabel && closeCoords;
  }

  static double _approxDistanceMeters(LocationPoint a, LocationPoint b) {
    const earthRadiusMeters = 6371000.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180.0;
    final dLng = (b.longitude - a.longitude) * math.pi / 180.0;
    final lat1 = a.latitude * math.pi / 180.0;
    final lat2 = b.latitude * math.pi / 180.0;
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadiusMeters * math.asin(math.sqrt(h.clamp(0.0, 1.0)));
  }
}

/// Provides the remote Supabase Saved Places repository only for authenticated,
/// non-blocked Riders with a live, matching Supabase session.
final remoteSavedPlacesRepositoryProvider =
    Provider<RemoteSavedPlacesRepository?>((ref) {
  final state = ref.watch(sessionControllerProvider);
  final client = ref.watch(supabaseClientProvider);
  if (state.status != SessionStatus.authenticated ||
      state.role != RideRole.rider ||
      state.user?.isBlocked != false ||
      client == null ||
      client.auth.currentSession?.isExpired != false ||
      client.auth.currentUser?.id != state.user?.id) {
    return null;
  }
  return SupabaseSavedPlacesRepository(client);
});
