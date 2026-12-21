import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final path = Platform.environment['RIDEX_A4_CAPTURE_DIR'];
  final root = Directory('.local/heritage-qa/a4').absolute.uri.normalizePath();
  if (path == null ||
      !Directory(path).absolute.uri
          .normalizePath()
          .toString()
          .toLowerCase()
          .startsWith(root.toString().toLowerCase())) {
    throw ArgumentError(
      'Set RIDEX_A4_CAPTURE_DIR inside .local/heritage-qa/a4.',
    );
  }
  final output = Directory(path);
  await output.create(recursive: true);
  String file(String name) => '${output.path}${Platform.pathSeparator}$name';
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      if (bytes.isEmpty) {
        return false;
      }
      await File(file('$name.png')).writeAsBytes(bytes, flush: true);
      return true;
    },
    responseDataCallback: (data) async {
      final captures = data?['a4Captures'];
      if (captures is! List || captures.length != 16) {
        throw StateError('Native capture did not report all sixteen scenes.');
      }
      await File(file('manifest.json')).writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'referenceCheckpoint': '4badc883599cb092c8fce4782f16a975bceccf98',
          'evidenceType': 'native Android, deterministic authorized fixture',
          'captures': captures,
        }),
        flush: true,
      );
    },
  );
}
