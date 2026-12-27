import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/app/theme/app_colors.dart';
import 'package:ridex/app/theme/app_motion.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/onboarding/data/onboarding_preferences.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _completeOnboarding() async {
    await ref.read(onboardingPreferencesProvider).markCompleted();
    if (mounted) {
      context.go('/welcome');
    }
  }

  void _advance(int slideCount) {
    if (_index >= slideCount - 1) {
      _completeOnboarding();
      return;
    }
    final next = _index + 1;
    setState(() => _index = next);
    if (_pageController.hasClients) {
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      if (reduceMotion) {
        _pageController.jumpToPage(next);
      } else {
        _pageController.animateToPage(
          next,
          duration: AppMotion.standard,
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final colors = Theme.of(context).colorScheme;
    final slides = [
      _OnboardingSlide(
        title: l10n.onboardingSlide1Title,
        body: l10n.onboardingSlide1Body,
        artIndex: 0,
      ),
      _OnboardingSlide(
        title: l10n.onboardingSlide2Title,
        body: l10n.onboardingSlide2Body,
        artIndex: 1,
      ),
      _OnboardingSlide(
        title: l10n.onboardingSlide3Title,
        body: l10n.onboardingSlide3Body,
        artIndex: 2,
      ),
    ];
    final current = slides[_index];

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final artHeight = constraints.maxHeight < 620 ? 150.0 : 256.0;
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.xl,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 520,
                    minHeight: math.max(
                      0.0,
                      constraints.maxHeight - AppSpacing.xxxl,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: RideXHeritageWordmark(fontSize: 22),
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              TextButton(
                                onPressed: _completeOnboarding,
                                child: Text(l10n.skip),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          SizedBox(
                            height: artHeight,
                            child: PageView.builder(
                              controller: _pageController,
                              itemCount: slides.length,
                              onPageChanged: (value) {
                                if (_index != value) {
                                  setState(() => _index = value);
                                }
                              },
                              itemBuilder: (context, i) => Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                child: _HeritageOnboardingArt(
                                  slideIndex: slides[i].artIndex,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xl),
                          Text(
                            current.title,
                            style: Theme.of(context).textTheme.displaySmall,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            current.body,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xl),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(
                                slides.length,
                                (dotIndex) => AnimatedContainer(
                                  duration: reduceMotion
                                      ? AppMotion.reduced
                                      : AppMotion.fast,
                                  width: dotIndex == _index ? 28 : 8,
                                  height: 8,
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  decoration: BoxDecoration(
                                    color: dotIndex == _index
                                        ? colors.primary
                                        : colors.outline,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            AppButton(
                              label: _index == slides.length - 1
                                  ? l10n.continueAction
                                  : l10n.next,
                              onPressed: () => _advance(slides.length),
                            ),
                          ],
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

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.title,
    required this.body,
    required this.artIndex,
  });

  final String title;
  final String body;
  final int artIndex;
}

class _HeritageOnboardingArt extends StatelessWidget {
  const _HeritageOnboardingArt({required this.slideIndex});

  final int slideIndex;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF231F3A) : AppColors.iris50;
    final roadColor = isDark ? const Color(0xFF2F2A4D) : Colors.white;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.sheet),
      child: DecoratedBox(
        decoration: BoxDecoration(color: bg),
        child: CustomPaint(
          painter: _OnboardingIllustrationPainter(
            slideIndex: slideIndex,
            roadColor: roadColor,
            isDark: isDark,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _OnboardingIllustrationPainter extends CustomPainter {
  const _OnboardingIllustrationPainter({
    required this.slideIndex,
    required this.roadColor,
    required this.isDark,
  });

  final int slideIndex;
  final Color roadColor;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final roadPaint = Paint()
      ..isAntiAlias = true
      ..color = roadColor
      ..strokeWidth = 18
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (slideIndex == 0) {
      // Slide 1: Approved Heritage Amman route map (Coral pickup -> Aqua curve -> Iris dest).
      canvas.drawLine(
        Offset(size.width * 0.22, -10),
        Offset(size.width * 0.62, size.height + 10),
        roadPaint,
      );
      canvas.drawLine(
        Offset(size.width * 0.76, -10),
        Offset(size.width * 0.16, size.height + 10),
        roadPaint,
      );
      canvas.drawLine(
        Offset(-10, size.height * 0.34),
        Offset(size.width + 10, size.height * 0.78),
        roadPaint,
      );

      final path = Path()
        ..moveTo(size.width * 0.19, size.height * 0.76)
        ..cubicTo(
          size.width * 0.28,
          size.height * 0.24,
          size.width * 0.48,
          size.height * 0.68,
          size.width * 0.68,
          size.height * 0.44,
        )
        ..quadraticBezierTo(
          size.width * 0.76,
          size.height * 0.34,
          size.width * 0.81,
          size.height * 0.22,
        );
      final routePaint = Paint()
        ..color = AppColors.aqua700
        ..strokeWidth = 7
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(path, routePaint);

      _drawPin(canvas, Offset(size.width * 0.19, size.height * 0.76),
          AppColors.coral700);
      _drawPin(canvas, Offset(size.width * 0.81, size.height * 0.22),
          AppColors.iris500);
    } else if (slideIndex == 1) {
      // Slide 2: Clean Heritage vehicle & live tracking card motif.
      final cardRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(size.width * 0.5, size.height * 0.5),
          width: size.width * 0.74,
          height: size.height * 0.54,
        ),
        const Radius.circular(22),
      );
      canvas.drawRRect(
        cardRect,
        Paint()..color = isDark ? const Color(0xFF2D2847) : Colors.white,
      );
      final pillPaint = Paint()..color = AppColors.iris500;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            cardRect.left + 20,
            cardRect.top + 22,
            cardRect.width * 0.38,
            12,
          ),
          const Radius.circular(6),
        ),
        pillPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            cardRect.left + 20,
            cardRect.top + 46,
            cardRect.width * 0.62,
            10,
          ),
          const Radius.circular(5),
        ),
        Paint()..color = AppColors.aqua700.withValues(alpha: 0.45),
      );
      _drawPin(
        canvas,
        Offset(cardRect.right - 34, cardRect.bottom - 30),
        AppColors.aqua700,
      );
    } else {
      // Slide 3: Confident journey shield & check halo.
      final center = Offset(size.width * 0.5, size.height * 0.5);
      canvas.drawCircle(
        center,
        math.min(size.width, size.height) * 0.34,
        Paint()..color = AppColors.iris500.withValues(alpha: 0.14),
      );
      canvas.drawCircle(
        center,
        math.min(size.width, size.height) * 0.22,
        Paint()..color = AppColors.iris500,
      );
      final check = Path()
        ..moveTo(center.dx - 16, center.dy + 2)
        ..lineTo(center.dx - 4, center.dy + 14)
        ..lineTo(center.dx + 18, center.dy - 12);
      canvas.drawPath(
        check,
        Paint()
          ..color = Colors.white
          ..strokeWidth = 5.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  void _drawPin(Canvas canvas, Offset center, Color fill) {
    canvas.drawCircle(center, 15, Paint()..color = Colors.white);
    canvas.drawCircle(center, 10.5, Paint()..color = fill);
  }

  @override
  bool shouldRepaint(covariant _OnboardingIllustrationPainter oldDelegate) =>
      oldDelegate.slideIndex != slideIndex || oldDelegate.isDark != isDark;
}
