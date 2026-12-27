import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

final riderNotificationPreferenceStoreProvider = Provider(
    (ref) => RiderNotificationPreferenceStore(SharedPreferences.getInstance));

final riderNotificationBadgeProvider = FutureProvider.autoDispose<bool?>((ref) {
  final owner = ref.watch(sessionControllerProvider.select((s) => s.user?.id));
  if (owner == null) return null;
  return ref.watch(riderNotificationPreferenceStoreProvider).readBadge(owner);
});

class RiderNotificationPreferenceStore {
  const RiderNotificationPreferenceStore(this._preferences);

  final Future<SharedPreferences> Function() _preferences;

  String _key(String owner) => 'rider.notifications.badge.v1.$owner';

  Future<bool> readBadge(String owner) async =>
      (await _preferences()).getBool(_key(owner)) ?? true;

  Future<void> setBadge(String owner, bool value) async {
    if (!await (await _preferences()).setBool(_key(owner), value)) {
      throw StateError('Could not save notification preference');
    }
  }
}
