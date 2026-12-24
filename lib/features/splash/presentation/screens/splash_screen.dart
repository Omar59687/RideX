import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/onboarding/data/onboarding_preferences.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(sessionControllerProvider, (previous, next) {
      if (!mounted || next.status == SessionStatus.loading) return;
      if (next.status == SessionStatus.unauthenticated) {
        _routeUnauthenticated();
      }
    });
  }

  Future<void> _routeUnauthenticated() async {
    final completed =
        await ref.read(onboardingPreferencesProvider).isCompleted();
    if (!mounted) return;
    context.go(completed ? '/welcome' : '/onboarding');
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const RideXBrand(
                  variant: RideXBrandVariant.routeMark,
                  width: 68,
                  height: 68,
                ),
                const SizedBox(height: AppSpacing.md),
                const RideXHeritageWordmark(fontSize: 38),
                const SizedBox(height: AppSpacing.xl),
                SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: colors.primary.withValues(alpha: 0.72),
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
