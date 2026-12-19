import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:ridex/core/providers/rider_notification_preferences.dart';
import 'package:ridex/core/services/rider_avatar_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('avatar preparation rejects unsupported and oversized content', () {
    expect(() => prepareRiderAvatar(Uint8List.fromList([0, 1, 2])),
        throwsFormatException);
    expect(() => prepareRiderAvatar(Uint8List(12 * 1024 * 1024 + 1)),
        throwsFormatException);
    final gif = image.encodeGif(image.Image(width: 16, height: 16));
    expect(() => prepareRiderAvatar(gif), throwsFormatException);
  });

  test('avatar preparation converts PNG into a bounded JPEG', () {
    final png = image.encodePng(image.Image(width: 400, height: 800));
    final jpeg = prepareRiderAvatar(png);
    final decoded = image.decodeJpg(jpeg);
    expect(decoded?.width, 256);
    expect(decoded?.height, 512);
    expect(jpeg.length, lessThanOrEqualTo(1048576));
  });

  test('notification badge restores independently for each Rider', () async {
    SharedPreferences.setMockInitialValues({});
    final first =
        RiderNotificationPreferenceStore(SharedPreferences.getInstance);
    expect(await first.readBadge('rider-a'), isTrue);
    await first.setBadge('rider-a', false);

    final restarted = RiderNotificationPreferenceStore(() async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.reload();
      return preferences;
    });
    expect(await restarted.readBadge('rider-a'), isFalse);
    expect(await restarted.readBadge('rider-b'), isTrue);
    await restarted.setBadge('rider-b', true);
    expect(await first.readBadge('rider-a'), isFalse);
  });
}
