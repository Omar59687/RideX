import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/l10n/locale_provider.dart';
import 'package:ridex/app/theme/app_radii.dart';

/// Compact persisted EN / العربية language toggle pill for Welcome & Auth.
class HeritageLanguagePill extends ConsumerWidget {
  const HeritageLanguagePill({
    super.key,
    this.inverted = false,
  });

  final bool inverted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(appLocaleProvider);
    final isArabic = locale.languageCode == 'ar';
    final colors = Theme.of(context).colorScheme;
    final bg = inverted
        ? Colors.white.withValues(alpha: 0.16)
        : colors.surfaceContainerHighest.withValues(alpha: 0.72);
    final fg = inverted ? Colors.white : colors.onSurface;
    final border = inverted
        ? Colors.white.withValues(alpha: 0.30)
        : colors.outline.withValues(alpha: 0.85);

    return Tooltip(
      message: context.l10n.switchLanguageTooltip,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.pill),
          side: BorderSide(color: border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.pill),
          onTap: () => ref.read(appLocaleProvider.notifier).toggleLocale(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.language_rounded, size: 16, color: fg),
                const SizedBox(width: 6),
                Text(
                  isArabic ? 'EN' : 'العربية',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
