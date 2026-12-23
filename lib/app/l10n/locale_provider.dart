import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final appLocaleProvider = NotifierProvider<AppLocaleController, Locale>(
  AppLocaleController.new,
);

class AppLocaleController extends Notifier<Locale> {
  static const _preferenceKey = 'appearance.locale.v1';

  SharedPreferencesAsync? _preferences;
  var _hasUserSelection = false;
  var _disposed = false;
  var _revision = 0;
  Future<void> _writeQueue = Future<void>.value();

  @override
  Locale build() {
    _disposed = false;
    try {
      _preferences = ref.watch(appearancePreferencesProvider);
    } on Object {
      _preferences = null;
    }
    final revision = ++_revision;
    ref.onDispose(() {
      _disposed = true;
      _revision++;
    });
    if (_preferences != null) {
      unawaited(_restore(revision));
    }
    return const Locale('en');
  }

  Future<void> setLocale(Locale locale) {
    final normalized = _decodeLocale(locale.languageCode);
    _hasUserSelection = true;
    _revision++;
    state = normalized;

    final prefs = _preferences;
    if (prefs == null) return Future<void>.value();

    Future<void> writePreference() async {
      if (_disposed) return;
      try {
        await prefs.setString(_preferenceKey, normalized.languageCode);
      } on Object {
        // Keep the in-memory selection if local storage is unavailable.
      }
    }

    final write = _writeQueue.then<void>(
      (_) => writePreference(),
      onError: (Object error, StackTrace stackTrace) => writePreference(),
    );
    _writeQueue = write;
    return write;
  }

  Future<void> toggleLocale() {
    final next =
        state.languageCode == 'ar' ? const Locale('en') : const Locale('ar');
    return setLocale(next);
  }

  Future<void> _restore(int revision) async {
    final prefs = _preferences;
    if (prefs == null) return;
    try {
      final savedValue = await prefs.getString(_preferenceKey);
      if (_disposed || revision != _revision || _hasUserSelection) return;
      state = _decodeLocale(savedValue);
    } on Object {
      // English is the safe default when local storage cannot be read.
    }
  }

  static Locale _decodeLocale(String? code) => switch (code) {
        'ar' => const Locale('ar'),
        _ => const Locale('en'),
      };
}
