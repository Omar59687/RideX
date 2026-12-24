import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_colors.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/heritage_language_pill.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';

/// Approved Heritage Welcome — Option C:
/// Iris hero with white RideX branding + rounded Pearl lower panel.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final panelBg = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: AppColors.iris500,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg,
                            vertical: AppSpacing.md,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: HeritageLanguagePill(inverted: true),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: AppSpacing.lg,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const RideXHeritageWordmark(
                                      fontSize: 44,
                                      inverted: true,
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    Text(
                                      l10n.splashTagline,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyLarge
                                          ?.copyWith(
                                            color: Colors.white
                                                .withValues(alpha: 0.90),
                                          ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox.shrink(),
                            ],
                          ),
                        ),
                      ),
                      Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: panelBg,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(AppRadii.sheet + 4),
                          ),
                        ),
                        child: SafeArea(
                          top: false,
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  AppSpacing.lg,
                                  AppSpacing.xl,
                                  AppSpacing.lg,
                                  AppSpacing.xl,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      l10n.welcomeHeadline,
                                      style: Theme.of(context)
                                          .textTheme
                                          .displaySmall,
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      l10n.welcomeSubtitle,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                    const SizedBox(height: AppSpacing.xl),
                                    AppButton(
                                      label: l10n.signIn,
                                      onPressed: () => context.go('/sign-in'),
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    AppButton(
                                      label: l10n.createAccount,
                                      variant: AppButtonVariant.secondary,
                                      onPressed: () => context.push('/sign-up'),
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    AppButton(
                                      label: l10n.continueAsDemoRider,
                                      variant: AppButtonVariant.text,
                                      onPressed: () => ref
                                          .read(sessionControllerProvider
                                              .notifier)
                                          .continueAsDemo(),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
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
