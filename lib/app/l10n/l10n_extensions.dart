import 'package:flutter/widgets.dart';
import 'package:ridex/l10n/generated/app_localizations.dart';
import 'package:ridex/l10n/generated/app_localizations_en.dart';

extension RideXLocalizationsX on BuildContext {
  /// Returns the active [AppLocalizations] or falls back to English when a
  /// standalone widget test mounts a screen inside a bare [MaterialApp].
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      AppLocalizationsEn();
}
