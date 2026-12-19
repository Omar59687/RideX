import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const riderAvatarMaxBytes = 1048576;
const _bucket = 'rider-avatars';

final riderAvatarRepositoryProvider = Provider<RiderAvatarRepository?>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null ? null : RiderAvatarRepository(client);
});

final riderAvatarPathProvider = FutureProvider.autoDispose<String?>((ref) {
  final owner = ref.watch(sessionControllerProvider.select((s) => s.user?.id));
  final repository = ref.watch(riderAvatarRepositoryProvider);
  return owner == null || repository == null ? null : repository.path(owner);
});

final riderAvatarUrlProvider = FutureProvider.autoDispose<String?>((ref) async {
  final owner = ref.watch(sessionControllerProvider.select((s) => s.user?.id));
  final repository = ref.watch(riderAvatarRepositoryProvider);
  if (owner == null || repository == null) return null;
  final pathFuture = ref.watch(riderAvatarPathProvider.future);
  Timer? renewal;
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    renewal?.cancel();
  });
  final path = await pathFuture;
  if (disposed || path == null) return null;
  var renewAfter = const Duration(seconds: 30);
  try {
    final url = await repository.signedUrl(owner, path);
    renewAfter = const Duration(seconds: 90);
    return url;
  } finally {
    if (!disposed) renewal = Timer(renewAfter, ref.invalidateSelf);
  }
});

class RiderAvatarRepository {
  RiderAvatarRepository(this._client);

  final SupabaseClient _client;

  void _checkOwner(String owner) {
    if (_client.auth.currentUser?.id != owner ||
        _client.auth.currentSession == null) {
      throw StateError('Rider session changed');
    }
  }

  Future<String?> path(String owner) async {
    _checkOwner(owner);
    final row = await _client
        .from('users')
        .select('rider_avatar_path')
        .eq('id', owner)
        .single();
    _checkOwner(owner);
    return row['rider_avatar_path'] as String?;
  }

  Future<String> signedUrl(String owner, String path) async {
    _checkOwner(owner);
    if (!path.startsWith('$owner/') ||
        !RegExp(r'^[0-9a-f]{32}[.]jpg$')
            .hasMatch(path.substring(owner.length + 1))) {
      throw StateError('Invalid avatar path');
    }
    final url = await _client.storage.from(_bucket).createSignedUrl(path, 120);
    _checkOwner(owner);
    return url;
  }

  Future<void> save(String owner, Uint8List? jpeg) async {
    final previous = await path(owner);
    final storage = _client.storage.from(_bucket);
    String? next;
    if (jpeg != null) {
      if (jpeg.length < 4 ||
          jpeg.length > riderAvatarMaxBytes ||
          jpeg[0] != 255 ||
          jpeg[1] != 216 ||
          jpeg[2] != 255) {
        throw const FormatException('Invalid avatar image');
      }
      final random = Random.secure();
      final suffix = List.generate(
              16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
      next = '$owner/$suffix.jpg';
      try {
        await storage.uploadBinary(next, jpeg,
            fileOptions: const FileOptions(
                contentType: 'image/jpeg', cacheControl: '0'));
      } catch (_) {
        await _delete(owner, next);
        rethrow;
      }
    }
    try {
      _checkOwner(owner);
      final applied = await _client.rpc('rider_set_avatar_path', params: {
        'expected_path': previous,
        'next_path': next,
      });
      if (applied != true) {
        if (next != null) await _delete(owner, next);
        throw StateError('Avatar changed on another device');
      }
    } on PostgrestException {
      if (next != null) await _delete(owner, next);
      rethrow;
    }
    if (previous != null) await _delete(owner, previous);
  }

  Future<void> _delete(String owner, String path) async {
    try {
      _checkOwner(owner);
      await _client.storage.from(_bucket).remove([path]);
    } catch (_) {
      // Cleanup is best-effort. Storage rejects deleting the active object.
    }
  }
}
