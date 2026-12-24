import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/rider_home/data/supabase_saved_places_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Visual category for a Rider saved place (matches Heritage Option B kinds).
enum SavedPlaceKind {
  home,
  work,
  shoppingBag,
  gradCap,
  bookmark;

  static SavedPlaceKind fromName(String? value) => switch (value) {
        'home' => SavedPlaceKind.home,
        'work' => SavedPlaceKind.work,
        'shoppingBag' => SavedPlaceKind.shoppingBag,
        'gradCap' => SavedPlaceKind.gradCap,
        _ => SavedPlaceKind.bookmark,
      };
}

/// A Rider-saved destination stored in user-scoped device-local storage.
///
/// Never fabricated from mock data in production: a new Rider starts with
/// zero saved places until they explicitly add one.
class SavedPlace extends Equatable {
  const SavedPlace({
    required this.id,
    required this.label,
    required this.kind,
    required this.location,
    required this.updatedAt,
    this.serverRevision = 0,
  });

  final String id;
  final String label;
  final SavedPlaceKind kind;
  final RideLocation location;
  final DateTime updatedAt;

  /// Server-controlled monotonic revision counter used for optimistic
  /// concurrency on atomic conditional deletes and conflict reconciliation.
  /// `0` indicates a local-only record that has not yet been assigned a server
  /// revision.
  final int serverRevision;

  bool get isHome => kind == SavedPlaceKind.home || id == 'home';
  bool get isWork => kind == SavedPlaceKind.work || id == 'work';

  SavedPlace copyWith({
    String? id,
    String? label,
    SavedPlaceKind? kind,
    RideLocation? location,
    DateTime? updatedAt,
    int? serverRevision,
  }) {
    return SavedPlace(
      id: id ?? this.id,
      label: label ?? this.label,
      kind: kind ?? this.kind,
      location: location ?? this.location,
      updatedAt: updatedAt ?? this.updatedAt,
      serverRevision: serverRevision ?? this.serverRevision,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'label': label,
        'kind': kind.name,
        'address': location.address,
        'locationLabel': location.label,
        'latitude': location.point.latitude,
        'longitude': location.point.longitude,
        'providerPlaceReference': location.providerPlaceReference,
        'providerName': location.providerName,
        'source': location.source.name,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'serverRevision': serverRevision,
      };

  static SavedPlace? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final label = raw['label'];
    final address = raw['address'];
    final lat = raw['latitude'];
    final lng = raw['longitude'];
    if (id is! String ||
        id.trim().isEmpty ||
        label is! String ||
        label.trim().isEmpty ||
        address is! String ||
        address.trim().isEmpty ||
        lat is! num ||
        lng is! num) {
      return null;
    }
    final locLabel = raw['locationLabel'] is String &&
            (raw['locationLabel'] as String).trim().isNotEmpty
        ? (raw['locationLabel'] as String).trim()
        : label.trim();
    final sourceName = raw['source'] as String?;
    final source = LocationSelectionSource.values.firstWhere(
      (s) => s.name == sourceName,
      orElse: () => LocationSelectionSource.map,
    );
    final updatedAt = raw['updatedAt'] is String
        ? DateTime.tryParse(raw['updatedAt'] as String)?.toUtc() ??
            DateTime.now().toUtc()
        : DateTime.now().toUtc();
    final serverRevision = raw['serverRevision'] is int
        ? raw['serverRevision'] as int
        : (raw['serverRevision'] is num
            ? (raw['serverRevision'] as num).toInt()
            : 0);
    return SavedPlace(
      id: id.trim(),
      label: label.trim(),
      kind: SavedPlaceKind.fromName(raw['kind'] as String?),
      location: RideLocation(
        label: locLabel,
        address: address.trim(),
        point: LocationPoint(
          latitude: lat.toDouble(),
          longitude: lng.toDouble(),
        ),
        source: source,
        providerPlaceReference: raw['providerPlaceReference'] is String
            ? raw['providerPlaceReference'] as String
            : null,
        providerName: raw['providerName'] as String?,
      ),
      updatedAt: updatedAt,
      serverRevision: serverRevision,
    );
  }

  @override
  List<Object?> get props =>
      [id, label, kind, location, updatedAt, serverRevision];
}

abstract interface class SavedPlacesStorage {
  Future<List<SavedPlace>> load(String userId);
  Future<void> save(String userId, List<SavedPlace> places);
}

/// Device-local `SharedPreferences` persistence scoped per authenticated user ID.
class SharedPrefsSavedPlacesStorage implements SavedPlacesStorage {
  const SharedPrefsSavedPlacesStorage();

  static const _prefix = 'ridex.saved_places.v1.';

  @override
  Future<List<SavedPlace>> load(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_prefix$userId');
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .map(SavedPlace.fromJson)
          .whereType<SavedPlace>()
          .toList(growable: false);
    } on Object {
      return const [];
    }
  }

  @override
  Future<void> save(String userId, List<SavedPlace> places) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(places.map((p) => p.toJson()).toList());
    await prefs.setString('$_prefix$userId', encoded);
  }
}

/// In-memory storage for deterministic widget & unit tests.
class MemorySavedPlacesStorage implements SavedPlacesStorage {
  MemorySavedPlacesStorage([Map<String, List<SavedPlace>>? seed])
      : _store = {
          if (seed != null)
            for (final e in seed.entries) e.key: List.of(e.value),
        };

  final Map<String, List<SavedPlace>> _store;

  @override
  Future<List<SavedPlace>> load(String userId) async =>
      List.unmodifiable(_store[userId] ?? const []);

  @override
  Future<void> save(String userId, List<SavedPlace> places) async {
    _store[userId] = List.of(places);
  }
}

class SavedPlacesState extends Equatable {
  const SavedPlacesState({
    this.places = const [],
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final List<SavedPlace> places;
  final bool loading;
  final bool loaded;
  final String? error;

  SavedPlace? get homePlace {
    for (final p in places) {
      if (p.isHome) return p;
    }
    return null;
  }

  SavedPlace? get workPlace {
    for (final p in places) {
      if (p.isWork) return p;
    }
    return null;
  }

  SavedPlacesState copyWith({
    List<SavedPlace>? places,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return SavedPlacesState(
      places: places ?? this.places,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  List<Object?> get props => [places, loading, loaded, error];
}

final savedPlacesStorageProvider = Provider<SavedPlacesStorage>((ref) {
  final remote = ref.watch(remoteSavedPlacesRepositoryProvider);
  // Always route through HybridSavedPlacesStorage even when remote is null so
  // offline deletions durably persist tombstones and synchronize atomically on
  // reconnect or app restart.
  return HybridSavedPlacesStorage(
    local: const SharedPrefsSavedPlacesStorage(),
    remote: remote,
  );
});

final savedPlacesControllerProvider =
    NotifierProvider<SavedPlacesController, SavedPlacesState>(
  SavedPlacesController.new,
);

/// Authorized recent destinations for Rider Home and Plan Your Ride.
///
/// Never conflates unrelated Saved Places with recent trip destinations.
/// Returns an empty list in configured production builds until backed by an
/// authorized recent-destinations history contract with coordinates.
final riderRecentDestinationsProvider = Provider<List<RideLocation>>((ref) {
  return const <RideLocation>[];
});

/// Manages Rider saved places with strict per-user scoping and device-local
/// persistence. Automatically reloads when the authenticated user changes.
class SavedPlacesController extends Notifier<SavedPlacesState> {
  static const int maxSavedPlaces = 12;

  String? _loadedUserId;
  int _generation = 0;

  @override
  SavedPlacesState build() {
    final userId = ref.watch(
      sessionControllerProvider.select((session) => session.user?.id),
    );
    _loadedUserId = userId;
    final generation = ++_generation;
    ref.onDispose(() => _generation++);
    if (userId == null || userId.trim().isEmpty) {
      return const SavedPlacesState(places: [], loading: false, loaded: true);
    }
    Future.microtask(() {
      if (_generation == generation) return _loadForUser(userId);
    });
    return const SavedPlacesState(places: [], loading: true, loaded: false);
  }

  Future<void> _loadForUser(String userId) async {
    final gen = ++_generation;
    final storage = ref.read(savedPlacesStorageProvider);
    try {
      final loaded = await storage.load(userId);
      if (gen != _generation || _loadedUserId != userId) return;
      state = SavedPlacesState(
        places: _sorted(loaded),
        loading: false,
        loaded: true,
      );
    } on Object {
      if (gen != _generation || _loadedUserId != userId) return;
      state = const SavedPlacesState(
        places: [],
        loading: false,
        loaded: true,
        error: 'Unable to load saved places from device storage.',
      );
    }
  }

  Future<void> reload() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null || userId.trim().isEmpty) return;
    state = state.copyWith(loading: true, clearError: true);
    await _loadForUser(userId);
  }

  Future<void> addOrUpdatePlace({
    String? existingId,
    required String label,
    required SavedPlaceKind kind,
    required RideLocation location,
  }) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null || userId.trim().isEmpty) return;

    ++_generation;
    final trimmedLabel = label.trim();
    if (trimmedLabel.isEmpty || trimmedLabel.length > 80) {
      state = state.copyWith(
        error: 'Label must be between 1 and 80 characters.',
      );
      return;
    }

    final lat = location.point.latitude;
    final lng = location.point.longitude;
    if (!lat.isFinite ||
        !lng.isFinite ||
        lat < -90.0 ||
        lat > 90.0 ||
        lng < -180.0 ||
        lng > 180.0) {
      state = state.copyWith(
        error: 'Location coordinates are invalid.',
      );
      return;
    }

    final previous = state.places;
    final current = List<SavedPlace>.of(previous);
    final now = DateTime.now().toUtc();

    // Preserve Home/Work uniqueness even when editing an existing custom place
    // into Home or Work.
    String targetId;
    if (kind == SavedPlaceKind.home || kind == SavedPlaceKind.work) {
      final existingSlot = current.where((p) => p.kind == kind).firstOrNull;
      if (existingId != null &&
          existingSlot != null &&
          existingSlot.id != existingId) {
        current.removeWhere((p) => p.id == existingId);
        targetId = existingSlot.id;
      } else {
        targetId = existingSlot?.id ?? existingId ?? newSavedPlaceUuid();
      }
    } else {
      targetId = existingId ?? newSavedPlaceUuid();
    }

    final updated = SavedPlace(
      id: targetId,
      label: trimmedLabel,
      kind: kind,
      location: RideLocation(
        point: location.point,
        label: trimmedLabel,
        address: location.address.trim().isEmpty
            ? trimmedLabel
            : location.address.trim(),
        source: location.source,
        providerName: location.providerName,
        providerPlaceReference: location.providerPlaceReference,
      ),
      updatedAt: now,
      serverRevision:
          previous.where((p) => p.id == targetId).firstOrNull?.serverRevision ??
              0,
    );

    final index = current.indexWhere((p) => p.id == targetId);
    if (index >= 0) {
      current[index] = updated;
    } else {
      if (current.length >= maxSavedPlaces) {
        state = state.copyWith(
          error: 'Maximum of $maxSavedPlaces saved places reached.',
        );
        return;
      }
      current.add(updated);
    }

    final sorted = _sorted(current);
    state = state.copyWith(places: sorted, loaded: true, clearError: true);
    await _persistChanges(userId, previous, sorted);
  }

  Future<void> deletePlace(String id) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null || userId.trim().isEmpty) return;

    ++_generation;
    final previous = state.places;
    final next = previous.where((p) => p.id != id).toList(growable: false);
    state = state.copyWith(places: next, clearError: true);
    await _persistChanges(userId, previous, next);
  }

  Future<void> _persistChanges(
    String userId,
    List<SavedPlace> previous,
    List<SavedPlace> next,
  ) async {
    final generation = _generation;
    final storage = ref.read(savedPlacesStorageProvider);
    if (storage is HybridSavedPlacesStorage) {
      final saved = await storage.saveChanges(userId, previous, next);
      if (generation == _generation && userId == _loadedUserId) {
        state = state.copyWith(places: _sorted(saved));
      }
    } else {
      await storage.save(userId, next);
    }
  }

  List<SavedPlace> _sorted(List<SavedPlace> input) {
    final list = List<SavedPlace>.of(input);
    int rank(SavedPlace p) {
      if (p.isHome) return 0;
      if (p.isWork) return 1;
      return 2;
    }

    list.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return List.unmodifiable(list);
  }
}
