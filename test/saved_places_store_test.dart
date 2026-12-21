import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/features/rider_home/data/saved_places_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferencesAsyncPlatform? previousPlatform;

  setUp(() {
    previousPlatform = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = previousPlatform;
  });

  test('saved places persist and remain scoped to their Rider account',
      () async {
    final store = SavedPlacesStore(SharedPreferencesAsync());
    final home = _place('Home', 31.95, 35.91, reference: 'place-home');
    await store.save('rider-a', home);
    await store.save('rider-b', _place('Work', 31.96, 35.92));

    final restored =
        await SavedPlacesStore(SharedPreferencesAsync()).read('rider-a');
    expect(restored, [home.copyWithSourceForTest()]);
    expect((await store.read('rider-b')).single.label, 'Work');
    expect(await store.read('rider-c'), isEmpty);
  });

  test('duplicate and over-limit saved destinations are bounded', () async {
    final store = SavedPlacesStore(SharedPreferencesAsync());
    for (var index = 0; index < 10; index++) {
      await store.save(
        'rider-a',
        _place('Place $index', 31.0 + index / 100, 35.0 + index / 100),
      );
    }
    await store.save('rider-a', _place('Place 9', 31.09, 35.09));
    final saved = await store.read('rider-a');
    expect(saved, hasLength(8));
    expect(saved.first.label, 'Place 9');
  });

  test('a saved destination can be removed', () async {
    final store = SavedPlacesStore(SharedPreferencesAsync());
    final home = _place('Home', 31.95, 35.91);
    await store.save('rider-a', home);
    await store.remove('rider-a', home);
    expect(await store.read('rider-a'), isEmpty);
  });
}

RideLocation _place(
  String label,
  double latitude,
  double longitude, {
  String? reference,
}) =>
    RideLocation(
      point: LocationPoint(latitude: latitude, longitude: longitude),
      label: label,
      address: '$label address',
      source: LocationSelectionSource.search,
      providerName: reference == null ? null : 'google',
      providerPlaceReference: reference,
    );

extension on RideLocation {
  RideLocation copyWithSourceForTest() => RideLocation(
        point: point,
        label: label,
        address: address,
        source: LocationSelectionSource.saved,
        providerName: providerName,
        providerPlaceReference: providerPlaceReference,
      );
}
