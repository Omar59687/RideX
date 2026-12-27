import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/features/rider_home/data/saved_places_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Indicates whether Saved Places are currently synced with the backend or
/// operating in device-local fallback mode (e.g., before migration deployment
/// or while offline).
enum SavedPlacesSyncMode {
  localOnly,
  synced,
  pendingSync,
}

/// Result of an atomic conditional delete at the backend boundary.
enum RemoteSavedPlaceDeleteOutcome {
  deleted,
  notFound,
  conflictNewerVersion,
}

/// Abstract remote persistence contract for Rider Saved Places.
abstract interface class RemoteSavedPlacesRepository {
  Future<List<SavedPlace>> list(String userId);

  Future<SavedPlace> upsert(String userId, SavedPlace place,
      {String? operationId});

  /// Atomically deletes [placeId] owned by [userId] only when the server
  /// record has not advanced beyond [expectedRevision] / [expectedUpdatedAt].
  Future<RemoteSavedPlaceDeleteOutcome> delete(
    String userId,
    String placeId, {
    int? expectedRevision,
    DateTime? expectedUpdatedAt,
  });
}

/// Thrown when the remote Saved Places RPCs are not yet deployed in Supabase
/// (e.g., PostgREST `PGRST202` or Postgres `42883` / `42P01`).
final class SavedPlacesBackendUnavailableException implements Exception {
  const SavedPlacesBackendUnavailableException(this.reason);
  final String reason;
}

final class SavedPlaceWriteConflict implements Exception {
  const SavedPlaceWriteConflict();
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
    final rawRevision = row['revision'];
    final serverRevision = rawRevision is int
        ? rawRevision
        : (rawRevision is num ? rawRevision.toInt() : 0);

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
      serverRevision: serverRevision,
    );
  }

  @override
  Future<List<SavedPlace>> list(String userId) async {
    _ensureActorMatches(userId);
    try {
      final raw = await _client.rpc('rider_list_saved_places');
      _ensureActorMatches(userId);
      if (raw is! List ||
          raw.any((row) => row is! Map || row['rider_id'] != userId)) {
        throw const SavedPlacesBackendUnavailableException(
          'Saved places response does not belong to the rider.',
        );
      }
      return raw
          .map((row) => _fromRow(Map<String, dynamic>.from(row as Map)))
          .toList(growable: false);
    } on Object catch (error) {
      if (_isMissingBackendError(error)) {
        throw SavedPlacesBackendUnavailableException(error.toString());
      }
      rethrow;
    }
  }

  static String _clamp(String value, int maxLength) {
    final trimmed = value.trim();
    if (trimmed.runes.length <= maxLength) return trimmed;
    return String.fromCharCodes(trimmed.runes.take(maxLength)).trimRight();
  }

  static String? _nullableClamp(String? value, int maxLength) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.runes.length <= maxLength) return trimmed;
    return String.fromCharCodes(trimmed.runes.take(maxLength)).trimRight();
  }

  @override
  Future<SavedPlace> upsert(String userId, SavedPlace place,
      {String? operationId}) async {
    _ensureActorMatches(userId);
    final label = _clamp(place.label, 80);
    final locationLabelRaw = _clamp(place.location.label, 200);
    final locationLabel = locationLabelRaw.isEmpty ? label : locationLabelRaw;
    final addressRaw = _clamp(place.location.address, 240);
    final address = addressRaw.isEmpty ? locationLabel : addressRaw;
    final providerName = _nullableClamp(place.location.providerName, 40);
    final providerPlaceReference =
        _nullableClamp(place.location.providerPlaceReference, 255);
    try {
      final raw = await _client.rpc('rider_write_saved_place', params: {
        'expected_rider_id': userId,
        'operation_id': operationId,
        'place_id': place.id,
        'expected_revision': place.serverRevision,
        'requested_label': label,
        'requested_kind': _dbKind(place.kind),
        'requested_location': {
          'latitude': place.location.point.latitude,
          'longitude': place.location.point.longitude,
          'label': locationLabel,
          'address': address,
        },
        'requested_provider_name': providerName,
        'requested_provider_place_reference': providerPlaceReference,
      });
      _ensureActorMatches(userId);
      final result = Map<String, dynamic>.from(raw as Map);
      if (result['status'] == 'conflict') throw const SavedPlaceWriteConflict();
      if (result['status'] != 'applied') {
        throw StateError('Invalid saved place response.');
      }
      final row = Map<String, dynamic>.from(result['place'] as Map);
      if (row['rider_id'] != userId) {
        throw const SavedPlacesBackendUnavailableException(
          'Saved place response does not belong to the rider.',
        );
      }
      return _fromRow(row);
    } on Object catch (error) {
      if (_isMissingBackendError(error)) {
        throw SavedPlacesBackendUnavailableException(error.toString());
      }
      rethrow;
    }
  }

  @override
  Future<RemoteSavedPlaceDeleteOutcome> delete(
    String userId,
    String placeId, {
    int? expectedRevision,
    DateTime? expectedUpdatedAt,
  }) async {
    _ensureActorMatches(userId);
    if (!_uuidPattern.hasMatch(placeId)) {
      return RemoteSavedPlaceDeleteOutcome.notFound;
    }
    try {
      final raw = await _client.rpc(
        'rider_delete_saved_place_if_unmodified',
        params: {
          'target_place_id': placeId,
          'expected_revision': expectedRevision,
          'expected_updated_at': expectedUpdatedAt?.toUtc().toIso8601String(),
        },
      );
      _ensureActorMatches(userId);
      final status = raw is String ? raw.trim().toLowerCase() : '';
      return switch (status) {
        'deleted' => RemoteSavedPlaceDeleteOutcome.deleted,
        'not_found' => RemoteSavedPlaceDeleteOutcome.notFound,
        'conflict' => RemoteSavedPlaceDeleteOutcome.conflictNewerVersion,
        _ => throw StateError('Invalid saved place delete response.'),
      };
    } on Object catch (error) {
      if (_isMissingBackendError(error)) {
        throw SavedPlacesBackendUnavailableException(error.toString());
      }
      rethrow;
    }
  }
}

/// Durable tombstone recording a Rider's offline deletion intent so deleted
/// records never resurrect on reconnect, app restart, lost server responses,
/// or stale replica reads — while preserving newer server edits via
/// server-controlled revision / updatedAt concurrency checks.
final class PendingSavedPlaceDeletion {
  const PendingSavedPlaceDeletion({
    required this.placeId,
    required this.kind,
    required this.label,
    required this.latitude,
    required this.longitude,
    required this.deletedAt,
    this.expectedRevision = 0,
    DateTime? expectedUpdatedAt,
    this.confirmedOnServer = false,
  }) : expectedUpdatedAt = expectedUpdatedAt ?? deletedAt;

  factory PendingSavedPlaceDeletion.fromPlace(
    SavedPlace place, {
    required DateTime deletedAt,
    bool confirmedOnServer = false,
  }) {
    return PendingSavedPlaceDeletion(
      placeId: place.id,
      kind: place.kind,
      label: place.label,
      latitude: place.location.point.latitude,
      longitude: place.location.point.longitude,
      deletedAt: deletedAt.toUtc(),
      expectedRevision: place.serverRevision,
      expectedUpdatedAt: place.updatedAt.toUtc(),
      confirmedOnServer: confirmedOnServer,
    );
  }

  final String placeId;
  final SavedPlaceKind kind;
  final String label;
  final double latitude;
  final double longitude;
  final DateTime deletedAt;
  final int expectedRevision;
  final DateTime expectedUpdatedAt;

  /// When true, the deletion has already been confirmed on the server; the
  /// tombstone is kept strictly as a stale-read guard so a lagging server read
  /// cannot resurrect the deleted revision.
  final bool confirmedOnServer;

  bool get isHome => kind == SavedPlaceKind.home || placeId == 'home';
  bool get isWork => kind == SavedPlaceKind.work || placeId == 'work';

  PendingSavedPlaceDeletion markConfirmed() => PendingSavedPlaceDeletion(
        placeId: placeId,
        kind: kind,
        label: label,
        latitude: latitude,
        longitude: longitude,
        deletedAt: deletedAt,
        expectedRevision: expectedRevision,
        expectedUpdatedAt: expectedUpdatedAt,
        confirmedOnServer: true,
      );

  /// Returns true when [serverPlace] represents a strictly newer server edit
  /// than the version that was deleted locally (preferring server-controlled
  /// monotonic [SavedPlace.serverRevision], falling back to server-assigned
  /// [SavedPlace.updatedAt]).
  bool isSupersededBy(SavedPlace serverPlace) {
    if (expectedRevision > 0 && serverPlace.serverRevision > 0) {
      return serverPlace.serverRevision > expectedRevision;
    }
    return serverPlace.updatedAt.toUtc().isAfter(expectedUpdatedAt.toUtc());
  }

  Map<String, dynamic> toJson() => {
        'placeId': placeId,
        'kind': kind.name,
        'label': label,
        'latitude': latitude,
        'longitude': longitude,
        'deletedAt': deletedAt.toUtc().toIso8601String(),
        'expectedRevision': expectedRevision,
        'expectedUpdatedAt': expectedUpdatedAt.toUtc().toIso8601String(),
        'confirmedOnServer': confirmedOnServer,
      };

  static PendingSavedPlaceDeletion? fromJson(Map<String, dynamic> json) {
    final placeId = json['placeId'] as String?;
    final label = json['label'] as String?;
    final lat = json['latitude'];
    final lng = json['longitude'];
    if (placeId == null || label == null || lat is! num || lng is! num) {
      return null;
    }
    final deletedAt =
        DateTime.tryParse(json['deletedAt'] as String? ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final expectedUpdatedAt =
        DateTime.tryParse(json['expectedUpdatedAt'] as String? ?? '')
                ?.toUtc() ??
            deletedAt;
    final rawRev = json['expectedRevision'];
    final expectedRevision =
        rawRev is int ? rawRev : (rawRev is num ? rawRev.toInt() : 0);
    return PendingSavedPlaceDeletion(
      placeId: placeId,
      kind: SavedPlaceKind.fromName(json['kind'] as String?),
      label: label,
      latitude: lat.toDouble(),
      longitude: lng.toDouble(),
      deletedAt: deletedAt,
      expectedRevision: expectedRevision,
      expectedUpdatedAt: expectedUpdatedAt,
      confirmedOnServer: json['confirmedOnServer'] == true,
    );
  }
}

/// Account-scoped durable storage for pending Saved Places deletions.
abstract interface class PendingSavedPlaceDeletionsStorage {
  Future<List<PendingSavedPlaceDeletion>> load(String userId);
  Future<void> save(String userId, List<PendingSavedPlaceDeletion> deletions);
}

final class SharedPreferencesPendingDeletionsStorage
    implements PendingSavedPlaceDeletionsStorage {
  const SharedPreferencesPendingDeletionsStorage();

  static const _prefix = 'ridex_saved_places_pending_deletes_v1_';

  String _key(String userId) => '$_prefix$userId';

  @override
  Future<List<PendingSavedPlaceDeletion>> load(String userId) async {
    if (userId.trim().isEmpty) return const [];
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(userId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) =>
              PendingSavedPlaceDeletion.fromJson(Map<String, dynamic>.from(e)))
          .whereType<PendingSavedPlaceDeletion>()
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> save(
    String userId,
    List<PendingSavedPlaceDeletion> deletions,
  ) async {
    if (userId.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    if (deletions.isEmpty) {
      await prefs.remove(_key(userId));
      return;
    }
    final encoded = jsonEncode(deletions.map((d) => d.toJson()).toList());
    await prefs.setString(_key(userId), encoded);
  }
}

final class MemoryPendingDeletionsStorage
    implements PendingSavedPlaceDeletionsStorage {
  final Map<String, List<PendingSavedPlaceDeletion>> _byUser = {};

  @override
  Future<List<PendingSavedPlaceDeletion>> load(String userId) async =>
      List.unmodifiable(_byUser[userId] ?? const []);

  @override
  Future<void> save(
    String userId,
    List<PendingSavedPlaceDeletion> deletions,
  ) async {
    if (deletions.isEmpty) {
      _byUser.remove(userId);
    } else {
      _byUser[userId] = List.unmodifiable(deletions);
    }
  }
}

/// Hybrid storage that preserves device-local saved places seamlessly while
/// synchronizing with [RemoteSavedPlacesRepository] whenever the backend
/// migration is deployed and the user is authenticated.
///
/// Guarantees:
/// - Durable account-scoped deletion tombstones prevent offline-deleted records
///   from resurrecting on reconnect, app restart, or lost server responses.
/// - Concurrent newer server edits (strictly newer updatedAt) win cleanly over
///   older tombstones; stale server reads never resurrect deleted items.
/// - Strict per-user isolation on local places, pending deletions, and remote RPCs.
/// Stable identities for local creations and replayable write commands.
String newSavedPlaceUuid() {
  final random = math.Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex =
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

typedef _PendingWrite = ({
  String operationId,
  String localId,
  SavedPlace place,
  bool conflicted,
});

class HybridSavedPlacesStorage implements SavedPlacesStorage {
  HybridSavedPlacesStorage({
    required SavedPlacesStorage local,
    RemoteSavedPlacesRepository? remote,
    PendingSavedPlaceDeletionsStorage? pendingDeletions,
    DateTime Function()? clock,
  })  : _local = local,
        _remote = remote,
        _pendingDeletions = pendingDeletions ??
            (local is MemorySavedPlacesStorage
                ? MemoryPendingDeletionsStorage()
                : const SharedPreferencesPendingDeletionsStorage()),
        _clock = clock ?? DateTime.now;

  final SavedPlacesStorage _local;
  final RemoteSavedPlacesRepository? _remote;
  final PendingSavedPlaceDeletionsStorage _pendingDeletions;
  final DateTime Function() _clock;

  SavedPlacesSyncMode _lastSyncMode = SavedPlacesSyncMode.localOnly;
  SavedPlacesSyncMode get lastSyncMode => _lastSyncMode;

  final _memoryWrites = <String, List<_PendingWrite>>{};
  final _memoryTails = <String, Future<void>>{};
  static final _persistentTails = <String, Future<void>>{};

  Future<T> _serialize<T>(String userId, Future<T> Function() action) {
    final tails =
        _local is MemorySavedPlacesStorage ? _memoryTails : _persistentTails;
    final result =
        (tails[userId] ?? Future<void>.value()).then((_) => action());
    final tail =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    tails[userId] = tail;
    tail.then((_) {
      if (identical(tails[userId], tail)) tails.remove(userId);
    });
    return result;
  }

  String _writeKey(String userId) => 'ridex_saved_place_writes_v1_$userId';

  Future<List<_PendingWrite>> _readWrites(String userId) async {
    if (_local is MemorySavedPlacesStorage) {
      return List.of(_memoryWrites[userId] ?? const []);
    }
    final prefs = await SharedPreferences.getInstance();
    final encoded = prefs.getString(_writeKey(userId));
    if (encoded == null) return [];
    return [
      for (final item in jsonDecode(encoded) as List)
        (
          operationId: item['operationId'] as String,
          localId: item['localId'] as String,
          place: SavedPlace.fromJson(item['place'])!,
          conflicted: item['conflicted'] == true,
        ),
    ];
  }

  Future<void> _storeWrites(String userId, List<_PendingWrite> writes) async {
    if (_local is MemorySavedPlacesStorage) {
      _memoryWrites[userId] = List.of(writes);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(
        _writeKey(userId),
        jsonEncode([
          for (final write in writes)
            {
              'operationId': write.operationId,
              'localId': write.localId,
              'place': write.place.toJson(),
              'conflicted': write.conflicted,
            },
        ]));
    if (!saved) throw StateError('Unable to persist saved place changes.');
  }

  _PendingWrite _newWrite(SavedPlace place) => (
        operationId: newSavedPlaceUuid(),
        localId: place.id,
        place: SupabaseSavedPlacesRepository._uuidPattern.hasMatch(place.id) ||
                place.serverRevision > 0
            ? place
            : place.copyWith(id: newSavedPlaceUuid()),
        conflicted: false,
      );

  @override
  Future<List<SavedPlace>> load(String userId) =>
      _serialize(userId, () => _load(userId));

  Future<List<SavedPlace>> _load(String userId) async {
    final cached = await _local.load(userId);
    final pending = List<PendingSavedPlaceDeletion>.of(
      await _pendingDeletions.load(userId),
    );
    final writes = await _readWrites(userId);
    // A delete written just before an interruption takes precedence over any
    // older write that was still in the queue on disk.
    writes.removeWhere((write) =>
        pending.any((deletion) => _matchesDeletion(write.place, deletion)));
    final visibleOffline = {
      for (final place in cached)
        if (!pending.any((d) => _matchesDeletion(place, d))) place.id: place,
      for (final write in writes)
        if (!write.conflicted)
          write.localId: write.place.copyWith(id: write.localId),
    };
    final localPlaces = visibleOffline.values.toList();
    final remote = _remote;
    if (remote == null) {
      _lastSyncMode = pending.isNotEmpty || writes.isNotEmpty
          ? SavedPlacesSyncMode.pendingSync
          : SavedPlacesSyncMode.localOnly;
      return localPlaces;
    }

    try {
      // 1. Read authoritative server state BEFORE any destructive delete so a
      //    newer concurrent server edit is never destroyed by a blind retry.
      final rawServerPlaces = await remote.list(userId);
      final effectiveServerPlaces = <SavedPlace>[];
      final nextTombstones = <PendingSavedPlaceDeletion>[];
      final remainingPending = List<PendingSavedPlaceDeletion>.of(pending);
      var hadDeleteFailure = false;

      for (final serverPlace in rawServerPlaces) {
        final matchIdx = remainingPending.indexWhere(
          (d) => _matchesDeletion(serverPlace, d),
        );
        if (matchIdx < 0) {
          effectiveServerPlaces.add(serverPlace);
          continue;
        }

        final deletion = remainingPending.removeAt(matchIdx);
        if (deletion.isSupersededBy(serverPlace)) {
          // Newer server revision / edit supersedes the older deletion intent.
          effectiveServerPlaces.add(serverPlace);
          continue;
        }

        if (deletion.confirmedOnServer) {
          // Stale server read returning an already-deleted revision: suppress
          // resurrection without re-issuing a redundant destructive call.
          nextTombstones.add(deletion);
          continue;
        }

        // 2. Atomic conditional delete at the backend boundary. If a concurrent
        //    update raced between list() and delete(), the backend returns
        //    conflictNewerVersion without deleting the newer row.
        try {
          final outcome = await remote.delete(
            userId,
            serverPlace.id,
            expectedRevision: deletion.expectedRevision > 0
                ? deletion.expectedRevision
                : null,
            expectedUpdatedAt: deletion.expectedUpdatedAt,
          );
          switch (outcome) {
            case RemoteSavedPlaceDeleteOutcome.deleted:
            case RemoteSavedPlaceDeleteOutcome.notFound:
              nextTombstones.add(deletion.markConfirmed());
            case RemoteSavedPlaceDeleteOutcome.conflictNewerVersion:
              // Concurrent update won on the server; fetch the latest row so
              // the newer edit is preserved locally.
              final refreshed = await remote.list(userId);
              final freshMatch = refreshed
                  .where((p) => p.id == serverPlace.id)
                  .cast<SavedPlace?>()
                  .firstWhere((_) => true, orElse: () => null);
              effectiveServerPlaces.add(freshMatch ?? serverPlace);
          }
        } on SavedPlacesBackendUnavailableException {
          rethrow;
        } on Object {
          hadDeleteFailure = true;
          nextTombstones.add(deletion);
        }
      }

      // Any tombstone whose target is already absent from the authoritative
      // server list (e.g., lost delete response or deleted on another device)
      // is marked confirmed as a stale-read guard.
      for (final absent in remainingPending) {
        nextTombstones.add(absent.markConfirmed());
      }

      await _pendingDeletions.save(userId, nextTombstones);

      // Import legacy device-only places once. A synced row missing from
      // the server represents a remote deletion, not a new local creation.
      for (final place in localPlaces) {
        if (place.serverRevision != 0 ||
            writes
                .any((w) => w.localId == place.id || w.place.id == place.id) ||
            nextTombstones.any((d) => _matchesDeletion(place, d))) {
          continue;
        }
        final match = effectiveServerPlaces
            .where((server) => _sameLogicalPlace(server, place))
            .firstOrNull;
        if (match == null) {
          writes.add(_newWrite(place));
        } else if (!_sameContent(match, place)) {
          final draft = _newWrite(place);
          writes.add((
            operationId: draft.operationId,
            localId: match.id,
            place: draft.place,
            conflicted: true,
          ));
        }
      }
      await _storeWrites(userId, writes);
      final remainingWrites = <_PendingWrite>[];
      final reconciled = {for (final p in effectiveServerPlaces) p.id: p};
      for (final write in writes) {
        if (write.conflicted) {
          remainingWrites.add(write);
          continue;
        }
        try {
          final saved = await remote.upsert(userId, write.place,
              operationId: write.operationId);
          // Read current authority even on receipt replay. An acknowledged
          // operation may have since been updated or deleted elsewhere.
          final current = await remote.list(userId);
          reconciled.remove(write.localId);
          reconciled.remove(saved.id);
          for (final row in current) {
            if (!nextTombstones.any((d) => _matchesDeletion(row, d))) {
              reconciled[row.id] = row;
            }
          }
        } on SavedPlaceWriteConflict {
          remainingWrites.add((
            operationId: write.operationId,
            localId: write.localId,
            place: write.place,
            conflicted: true,
          ));
          final current = await remote.list(userId);
          reconciled.remove(write.localId);
          reconciled.remove(write.place.id);
          for (final row in current) {
            if (!nextTombstones.any((d) => _matchesDeletion(row, d))) {
              reconciled[row.id] = row;
            }
          }
        } on SavedPlacesBackendUnavailableException {
          rethrow;
        } on Object {
          remainingWrites.add(write);
        }
      }
      for (final write in remainingWrites.where((w) => !w.conflicted)) {
        reconciled[write.localId] = write.place.copyWith(id: write.localId);
      }
      // Cache first. If interrupted before trimming the queue, replay is safe.
      final result = reconciled.values.toList();
      await _local.save(userId, result);
      await _storeWrites(userId, remainingWrites);
      _lastSyncMode = nextTombstones.any((d) => !d.confirmedOnServer) ||
              hadDeleteFailure ||
              remainingWrites.isNotEmpty
          ? SavedPlacesSyncMode.pendingSync
          : SavedPlacesSyncMode.synced;
      return List.unmodifiable(result);
    } on SavedPlacesBackendUnavailableException {
      _lastSyncMode = SavedPlacesSyncMode.localOnly;
      return localPlaces;
    } on Object {
      _lastSyncMode = SavedPlacesSyncMode.pendingSync;
      return localPlaces;
    }
  }

  @override
  Future<void> save(String userId, List<SavedPlace> places) =>
      _serialize(userId, () async {
        await _saveChanges(userId, await _local.load(userId), places);
      });

  Future<List<SavedPlace>> saveChanges(
    String userId,
    List<SavedPlace> previous,
    List<SavedPlace> next,
  ) =>
      _serialize(userId, () => _saveChanges(userId, previous, next));

  Future<List<SavedPlace>> _saveChanges(
    String userId,
    List<SavedPlace> previous,
    List<SavedPlace> places,
  ) async {
    final writes = await _readWrites(userId);
    final pending = List<PendingSavedPlaceDeletion>.of(
      await _pendingDeletions.load(userId),
    );
    final cache = {for (final p in await _local.load(userId)) p.id: p};
    final oldById = {for (final p in previous) p.id: p};
    final newIds = places.map((p) => p.id).toSet();

    for (final old in previous.where((p) => !newIds.contains(p.id))) {
      final staged = writes.where((w) => w.localId == old.id).firstOrNull;
      writes.removeWhere((w) => w.localId == old.id);
      cache.remove(old.id);
      // A create response may have been lost. Its stable remote ID and initial
      // revision let deletion retire it without touching a newer remote edit.
      final target = staged != null && old.serverRevision == 0
          ? old.copyWith(id: staged.place.id, serverRevision: 1)
          : old;
      pending.removeWhere((d) => _matchesDeletion(target, d));
      pending.add(PendingSavedPlaceDeletion.fromPlace(target,
          deletedAt: _clock().toUtc()));
    }

    for (final current in places) {
      final old = oldById[current.id];
      if (old != null && _sameContent(old, current)) continue;
      final cachedPlace = cache[current.id];
      final revision =
          old != null && cachedPlace != null && _sameContent(old, cachedPlace)
              ? cachedPlace.serverRevision
              : old?.serverRevision ?? 0;
      final staged = writes.where((w) => w.localId == current.id).firstOrNull;
      final place = current.copyWith(serverRevision: revision);
      var write = _newWrite(place);
      if (staged != null && revision == 0) {
        write = (
          operationId: write.operationId,
          localId: current.id,
          place: place.copyWith(id: staged.place.id),
          conflicted: false,
        );
      }
      writes.removeWhere((w) => w.localId == current.id);
      pending.removeWhere((d) => _matchesDeletion(place, d));
      writes.add(write);
      cache[current.id] = place;
    }

    await _pendingDeletions.save(userId, pending);
    await _storeWrites(userId, writes);
    await _local.save(userId, cache.values.toList());
    return _load(userId);
  }

  static bool _sameContent(SavedPlace a, SavedPlace b) =>
      a.kind == b.kind &&
      a.label == b.label &&
      a.location.point.latitude == b.location.point.latitude &&
      a.location.point.longitude == b.location.point.longitude &&
      a.location.label == b.location.label &&
      a.location.address == b.location.address &&
      a.location.providerName == b.location.providerName &&
      a.location.providerPlaceReference == b.location.providerPlaceReference;

  static bool _matchesDeletion(
    SavedPlace place,
    PendingSavedPlaceDeletion deletion,
  ) {
    if (place.id == deletion.placeId) return true;
    if (SupabaseSavedPlacesRepository._uuidPattern.hasMatch(deletion.placeId)) {
      return false;
    }
    if (place.isHome && deletion.isHome) return true;
    if (place.isWork && deletion.isWork) return true;
    final sameLabel =
        place.label.trim().toLowerCase() == deletion.label.trim().toLowerCase();
    final closeCoords = _approxDistanceMeters(
          place.location.point,
          LocationPoint(
            latitude: deletion.latitude,
            longitude: deletion.longitude,
          ),
        ) <=
        15.0;
    return sameLabel && closeCoords;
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
