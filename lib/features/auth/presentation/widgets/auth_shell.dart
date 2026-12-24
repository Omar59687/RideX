import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/app/theme/ridex_theme.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';

class AuthShell extends StatelessWidget {
  const AuthShell({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.showBack = true,
    this.onBack,
    this.topBanner,
    this.overline,
    this.trailing,
    this.footer,
    this.useCard = false,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final bool showBack;
  final VoidCallback? onBack;
  final Widget? topBanner;
  final String? overline;
  final Widget? trailing;
  final Widget? footer;
  final bool useCard;

  void _handleBack(BuildContext context) {
    if (onBack != null) {
      onBack!();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
      } else {
        router.go('/welcome');
      }
      return;
    }
    Navigator.maybePop(context);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final heritage = context.rideXTheme;
    final l10n = context.l10n;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth >= 700
                ? AppSpacing.xxl
                : constraints.maxWidth < 360
                    ? AppSpacing.md
                    : AppSpacing.lg;

            final bodyContent = useCard
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(AppRadii.sheet),
                      border: Border.all(color: colors.outline),
                      boxShadow: heritage.cardShadows,
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(
                        constraints.maxWidth < 360
                            ? AppSpacing.md
                            : AppSpacing.lg,
                      ),
                      child: child,
                    ),
                  )
                : child;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                horizontal,
                AppSpacing.sm,
                horizontal,
                constraints.maxWidth < 360 ? AppSpacing.sm : AppSpacing.xl,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 48,
                        child: Row(
                          children: [
                            if (showBack)
                              IconButton(
                                tooltip: l10n.back,
                                onPressed: () => _handleBack(context),
                                icon: const Icon(
                                    Icons.arrow_back_ios_new_rounded,
                                    size: 20),
                              )
                            else
                              const SizedBox(width: 4),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (trailing != null) ...[
                                        trailing!,
                                        const SizedBox(width: AppSpacing.sm),
                                      ],
                                      const RideXHeritageWordmark(fontSize: 22),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (topBanner != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        topBanner!,
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      if (overline != null) ...[
                        Text(
                          overline!,
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                      Text(
                        title,
                        style: Theme.of(context).textTheme.displaySmall,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      bodyContent,
                      if (footer != null) ...[
                        SizedBox(
                          height: constraints.maxWidth < 360
                              ? AppSpacing.sm
                              : AppSpacing.md,
                        ),
                        Center(child: footer!),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
