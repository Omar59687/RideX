import 'package:ridex/core/providers/repositories_providers.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/services/rider_avatar_picker.dart';
import 'package:ridex/core/services/supabase/rider_avatar_repository.dart';

class RiderAvatarEditor extends ConsumerStatefulWidget {
  const RiderAvatarEditor(
      {super.key,
      required this.owner,
      required this.isArabic,
      required this.hasLegacyPhoto});

  final String owner;
  final bool isArabic;
  final bool hasLegacyPhoto;

  @override
  ConsumerState<RiderAvatarEditor> createState() => _RiderAvatarEditorState();
}

class _RiderAvatarEditorState extends ConsumerState<RiderAvatarEditor> {
  Uint8List? _pending;
  bool _busy = false;
  String? _message;

  String _text(String en, String ar) => widget.isArabic ? ar : en;

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final image = await pickRiderAvatar();
      if (mounted && image != null) setState(() => _pending = image);
    } catch (_) {
      if (mounted) {
        setState(() => _message = _text(
            'Choose a valid JPEG or PNG photo under 12 MB.',
            'اختر صورة JPEG أو PNG صالحة بحجم أقل من ١٢ ميغابايت.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(Uint8List? bytes) async {
    final repository = ref.read(riderAvatarRepositoryProvider);
    if (repository == null) return;
    final scope = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await repository.save(widget.owner, bytes);
      scope.invalidate(currentProfileProvider);
      scope.invalidate(riderAvatarPathProvider);
      scope.invalidate(riderAvatarUrlProvider);
      if (mounted) {
        setState(() {
          _pending = null;
          _message = bytes == null
              ? _text('Photo removed.', 'تمت إزالة الصورة.')
              : _text('Photo updated.', 'تم تحديث الصورة.');
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = _text('Could not save your photo. Try again.',
            'تعذر حفظ الصورة. حاول مرة أخرى.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final backend = ref.watch(riderAvatarRepositoryProvider);
    final path = ref.watch(riderAvatarPathProvider);
    final pending = _pending;
    final available = backend != null && path.hasValue && !path.isLoading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (pending != null)
          ClipOval(
            child: Image.memory(pending,
                height: 72,
                width: 72,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high),
          ),
        if (backend == null || path.hasError)
          Text(_text('Photo uploads are currently unavailable.',
              'تحميل صورة الملف الشخصي غير متاح حالياً.')),
        if (backend != null && path.isLoading || _busy)
          const LinearProgressIndicator(),
        if (available)
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                  onPressed: _busy ? null : _pick,
                  child: Text(_text('Choose photo', 'اختر صورة'))),
              if (pending != null) ...[
                TextButton(
                    onPressed: _busy ? null : () => _save(pending),
                    child: Text(_text('Save photo', 'حفظ الصورة'))),
                TextButton(
                    onPressed:
                        _busy ? null : () => setState(() => _pending = null),
                    child: Text(_text('Cancel', 'إلغاء'))),
              ] else if (path.valueOrNull != null || widget.hasLegacyPhoto)
                TextButton(
                    onPressed: _busy ? null : () => _save(null),
                    child: Text(_text('Remove photo', 'إزالة الصورة'))),
            ],
          ),
        if (_message != null)
          Semantics(liveRegion: true, child: Text(_message!)),
      ],
    );
  }
}

class RiderAvatarImage extends StatefulWidget {
  const RiderAvatarImage(
      {super.key, required this.url, required this.fallback});

  final String url;
  final Widget fallback;

  @override
  State<RiderAvatarImage> createState() => _RiderAvatarImageState();
}

class _RiderAvatarImageState extends State<RiderAvatarImage> {
  @override
  void dispose() {
    NetworkImage(widget.url).evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Image.network(
        widget.url,
        width: 62,
        height: 62,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        isAntiAlias: true,
        errorBuilder: (_, __, ___) => widget.fallback,
      );
}
