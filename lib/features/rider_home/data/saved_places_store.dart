import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';

final savedPlacesStoreProvider = Provider<SavedPlacesStore>((ref) {
  return SavedPlacesStore(SharedPreferencesAsync());
});

final savedPlacesProvider = FutureProvider.family<List<RideLocation>, String>(
  (ref, riderId) => ref.read(savedPlacesStoreProvider).read(riderId),
);

final class SavedPlacesStore {
  SavedPlacesStore(this._preferences);

  final SharedPreferencesAsync _preferences;

  static String keyForRider(String riderId) => 'saved_places.v1.$riderId';

  Future<List<RideLocation>> read(String riderId) async {
    if (riderId.trim().isEmpty) return const [];
    final raw = await _preferences.getString(keyForRider(riderId));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const FormatException('Invalid saved places data');
    }
    if (decoded.any((value) => value is! Map)) {
      throw const FormatException('Invalid saved place entry');
    }
    return List.unmodifiable(decoded.cast<Map>().map(_decode));
  }

  Future<void> save(String riderId, RideLocation location) async {
    if (riderId.trim().isEmpty) {
      throw ArgumentError.value(riderId, 'riderId', 'must not be empty');
    }
    final current = await read(riderId);
    final samePlace = current.where((item) => _samePlace(item, location));
    final next = [
      location,
      ...current.where((item) => !_samePlace(item, location)),
    ].take(8).toList(growable: false);
    if (samePlace.isNotEmpty && current.first == samePlace.first) return;
    await _preferences.setString(
      keyForRider(riderId),
      jsonEncode(next.map(_encode).toList()),
    );
  }

  Future<void> remove(String riderId, RideLocation location) async {
    if (riderId.trim().isEmpty) return;
    final next = (await read(riderId))
        .where((item) => !_samePlace(item, location))
        .toList(growable: false);
    await _preferences.setString(
      keyForRider(riderId),
      jsonEncode(next.map(_encode).toList()),
    );
  }

  bool _samePlace(RideLocation left, RideLocation right) {
    final leftReference = left.providerPlaceReference;
    final rightReference = right.providerPlaceReference;
    if (leftReference != null && rightReference != null) {
      return leftReference == rightReference;
    }
    return left.point.latitude == right.point.latitude &&
        left.point.longitude == right.point.longitude;
  }

  Map<String, Object?> _encode(RideLocation location) => {
        'lat': location.point.latitude,
        'lng': location.point.longitude,
        'label': location.label,
        'address': location.address,
        'provider': location.providerName,
        'reference': location.providerPlaceReference,
      };

  RideLocation _decode(Map<dynamic, dynamic> value) {
    final latitude = value['lat'];
    final longitude = value['lng'];
    final label = value['label'];
    final address = value['address'];
    if (latitude is! num ||
        longitude is! num ||
        label is! String ||
        address is! String) {
      throw const FormatException('Invalid saved place');
    }
    return RideLocation(
      point: LocationPoint(
          latitude: latitude.toDouble(), longitude: longitude.toDouble()),
      label: label,
      address: address,
      source: LocationSelectionSource.saved,
      providerName: value['provider'] as String?,
      providerPlaceReference: value['reference'] as String?,
    );
  }
}
