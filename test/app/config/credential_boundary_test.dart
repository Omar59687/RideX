import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('credential names do not match inside longer SDK identifiers', () {
    for (final source in [
      'autoRefreshToken: authOptions.autoRefreshToken',
      'autoRefreshToken: autoRefreshToken',
      'cachedAccessToken = syntheticCredential123',
      'myServiceRole: syntheticCredential123',
      'prefixsb_secret_ = syntheticCredential123',
      'v2refresh_token: syntheticCredential123',
    ]) {
      expect(source, isNot(matches(_secretValuePattern)), reason: source);
    }
  });

  test('credential values retain baseline detection across file formats', () {
    // Build synthetic assignments at runtime: this file is itself scanned.
    const value = 'syntheticCredential123';
    for (final source in [
      'SUPABASE_ACCESS_TOKEN=$value',
      'SUPABASE_REFRESH_TOKEN="$value"',
      "accessToken: '$value'",
      'refresh_token = "$value"',
      'service_role: $value',
      'sb_secret_ = $value',
      'README example: access_token=$value',
      'auth: {refresh_token: $value, retries: 2}',
      'access_token = $value // xcconfig comment',
      '<string>access_token=$value\$literal</string>',
      "refresh_token = '$value\$literal'", // Groovy literal dollar.
      "service-role = '$value!()'",
      'accessToken = "$value\${configuredSuffix}";',
      'refreshToken = "\${configuredPrefix}"; accessToken = "$value";',
    ]) {
      expect(source, matches(_secretValuePattern), reason: source);
    }
  });

  test('tracked application configuration uses injection and no credentials',
      () {
    final trackedFiles = _trackedFiles();

    expect(
      trackedFiles.where((path) => path.startsWith('supabase/.temp/')),
      isEmpty,
      reason: 'generated Supabase metadata must not be tracked',
    );
    expect(trackedFiles, isNot(contains('android/local.properties')));
    expect(trackedFiles, isNot(contains('ios/Flutter/config.local.xcconfig')));
    expect(trackedFiles, isNot(contains('supabase/functions/.env')));
    expect(trackedFiles, isNot(contains('.env.json')));
    expect(_isIgnored('.env.json'), isTrue);

    final environmentExample =
        jsonDecode(_read('.env.example.json')) as Map<String, dynamic>;
    expect(
      environmentExample.keys.toSet(),
      {
        'SUPABASE_URL',
        'SUPABASE_PUBLISHABLE_KEY',
        'GOOGLE_MAPS_ENABLED',
        'GOOGLE_MAPS_API_KEY',
      },
    );

    final androidGradle = _read('android/app/build.gradle');
    expect(androidGradle, contains('project.hasProperty("dart-defines")'));
    expect(androidGradle, contains('dartDefines.get("GOOGLE_MAPS_API_KEY")'));
    final androidManifest = _read('android/app/src/main/AndroidManifest.xml');
    expect(androidGradle, contains('getProperty("MAPS_API_KEY", "")'));
    expect(androidGradle, contains('manifestPlaceholders["MAPS_API_KEY"]'));
    expect(androidGradle, contains('dartDefines.get("GOOGLE_MAPS_ENABLED")'));
    expect(androidGradle, contains('mapsKeyConfigured &&'));
    expect(androidGradle, contains('manifestPlaceholders["MAPS_ENABLED"]'));
    expect(androidManifest, contains(r'android:value="${MAPS_API_KEY}"'));
    expect(androidManifest, contains('com.ridex.maps.ENABLED'));
    expect(androidManifest, contains(r'android:value="${MAPS_ENABLED}"'));
    expect(androidManifest, isNot(matches(_literalMapsKeyPattern)));
    final androidActivity =
        _read('android/app/src/main/kotlin/com/ridex/app/MainActivity.kt');
    expect(androidActivity,
        contains('metadata.getBoolean("com.ridex.maps.ENABLED"'));
    expect(androidActivity,
        contains('metadata.getString("com.google.android.geo.API_KEY")'));
    expect(
        androidActivity,
        contains(
            'return enabled && normalizedKey.isNotEmpty() && !isPlaceholder'));

    final iosInfo = _read('ios/Runner/Info.plist');
    expect(iosInfo, contains(r'$(GOOGLE_MAPS_API_KEY)'));
    expect(iosInfo, isNot(matches(_literalMapsKeyPattern)));

    final envConfig = _read('lib/app/config/env_config.dart');
    expect(envConfig, contains("String.fromEnvironment('SUPABASE_URL'"));
    expect(
      envConfig,
      contains("String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'"),
    );
    expect(envConfig, contains("bool.fromEnvironment('GOOGLE_MAPS_ENABLED'"));
    expect(envConfig, contains("String.fromEnvironment('GOOGLE_MAPS_API_KEY'"));
    expect(envConfig,
        contains('googleMapsEnabled && _hasUsableMapsKey(googleMapsApiKey)'));
    expect(envConfig, contains("key.contains('replace_with')"));

    final placesFunction = _read('supabase/functions/places/index.ts');
    expect(
      placesFunction,
      contains('Deno.env.get("GOOGLE_PLACES_API_KEY")'),
    );
    expect(
      placesFunction,
      contains('Deno.env.get("GOOGLE_ROUTES_API_KEY")'),
    );
    expect(
      placesFunction,
      isNot(contains('GOOGLE_MAPS_WEB_SERVICES_API_KEY')),
    );

    for (final relativePath in trackedFiles) {
      final normalized = relativePath.toLowerCase();
      if (!_configurationFile(normalized)) continue;

      final source = File(_path(relativePath)).readAsStringSync();
      expect(source, isNot(matches(_secretValuePattern)), reason: relativePath);
      expect(source, isNot(matches(_databaseCredentialPattern)),
          reason: relativePath);
      if (relativePath.startsWith('lib/') ||
          relativePath.startsWith('android/') ||
          relativePath.startsWith('ios/')) {
        expect(source, isNot(contains('GOOGLE_MAPS_WEB_SERVICES_API_KEY')),
            reason: relativePath);
        expect(source, isNot(contains('GOOGLE_PLACES_API_KEY')),
            reason: relativePath);
        expect(source, isNot(contains('GOOGLE_ROUTES_API_KEY')),
            reason: relativePath);
      }
    }
  });
}

final _secretValuePattern = RegExp(
  r'''(?<![A-Za-z0-9])(?:service[_-]?role|sb_secret_|access[_-]?token|refresh[_-]?token)\s*[:=]\s*['"]?[A-Za-z0-9._-]{12,}''',
  caseSensitive: false,
);

final _databaseCredentialPattern = RegExp(
  r'''(?:post'''
  'gres(?:ql)?|pool'
  r'''er)[^\r\n]{0,80}(?:pass'''
  'word'
  r'''|://[^\s]+:[^\s@]+@)''',
  caseSensitive: false,
);

final _literalMapsKeyPattern = RegExp(
  r'''(?:AIza[0-9A-Za-z_-]{20,}|GOOGLE_MAPS_API_KEY\s*[=:]\s*[^$\{\s][^\r\n]*)''',
);

bool _configurationFile(String path) {
  return path.endsWith('.dart') ||
      path.endsWith('.gradle') ||
      path.endsWith('.plist') ||
      path.endsWith('.xml') ||
      path.endsWith('.json') ||
      path.endsWith('.properties') ||
      path.endsWith('.xcconfig') ||
      path.endsWith('.yaml') ||
      path.endsWith('.yml') ||
      path.endsWith('.toml') ||
      path == 'readme.md';
}

Set<String> _trackedFiles() {
  final result = Process.runSync(
    'git',
    ['ls-files'],
    workingDirectory: Directory.current.path,
    runInShell: true,
  );
  if (result.exitCode != 0) {
    throw StateError('Unable to inspect tracked files.');
  }
  return (result.stdout as String)
      .split(RegExp(r'\r?\n'))
      .where((path) => path.isNotEmpty)
      .toSet();
}

bool _isIgnored(String relativePath) {
  final result = Process.runSync(
    'git',
    ['check-ignore', '--quiet', relativePath],
    workingDirectory: Directory.current.path,
    runInShell: true,
  );
  return result.exitCode == 0;
}

String _path(String relativePath) =>
    Directory.current.uri.resolve(relativePath).toFilePath();

String _read(String relativePath) =>
    File(_path(relativePath)).readAsStringSync();
