import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';

Future<Uint8List?> pickRiderAvatar() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    requestFullMetadata: false,
  );
  if (file == null) return null;
  if (await file.length() > 12 * 1024 * 1024) {
    throw const FormatException('Image is too large');
  }
  return compute(prepareRiderAvatar, await file.readAsBytes());
}

Uint8List prepareRiderAvatar(Uint8List bytes) {
  if (bytes.length > 12 * 1024 * 1024) {
    throw const FormatException('Image is too large');
  }

  final jpeg = bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff;
  const pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];
  final png = bytes.length >= pngSignature.length &&
      listEquals(bytes.sublist(0, pngSignature.length), pngSignature);
  if (!jpeg && !png) throw const FormatException('Select a JPEG or PNG image');

  final image.Decoder decoder = jpeg ? image.JpegDecoder() : image.PngDecoder();
  final image.Image decoded;
  try {
    final info = decoder.startDecode(bytes);
    if (info == null ||
        info.width < 1 ||
        info.height < 1 ||
        info.width * info.height > 24000000) {
      throw const FormatException('Unsupported image dimensions');
    }
    final frame = decoder.decodeFrame(0);
    if (frame == null) throw const FormatException('Invalid image');
    decoded = frame;
  } on Exception {
    throw const FormatException('Invalid or oversized avatar image');
  } on RangeError {
    throw const FormatException('Invalid avatar image');
  }
  final oriented = image.bakeOrientation(decoded);
  final resized = oriented.width <= 512 && oriented.height <= 512
      ? oriented
      : image.copyResize(oriented,
          width: oriented.width >= oriented.height ? 512 : null,
          height: oriented.height > oriented.width ? 512 : null,
          interpolation: image.Interpolation.average);
  // Copy only pixels so the encoded photo carries no source EXIF or GPS data.
  final clean = image.Image(width: resized.width, height: resized.height);
  image.compositeImage(clean, resized);
  return image.encodeJpg(clean, quality: 85);
}
