import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/l10n/l10n_extensions.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_button.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_illustrations.dart';

class RatingScreen extends ConsumerStatefulWidget {
  const RatingScreen({
    super.key,
    this.initialRating = 0,
    this.initialTags = const {},
  });

  final int initialRating;
  final Set<String> initialTags;

  @override
  ConsumerState<RatingScreen> createState() => _RatingScreenState();
}

class _RatingScreenState extends ConsumerState<RatingScreen> {
  late int _rating;
  late final Set<String> _selectedTags;
  bool _submitting = false;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _rating = widget.initialRating;
    _selectedTags = Set<String>.from(widget.initialTags);
  }

  void _toggleTag(String id) {
    if (_submitting || _submitted) return;
    setState(() {
      if (!_selectedTags.remove(id)) {
        _selectedTags.add(id);
      }
    });
  }

  void _submitRating() {
    if (_submitting || _submitted || _rating <= 0) return;
    setState(() {
      _submitting = true;
      _submitted = true;
    });
    context.go('/history');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = HeritageHomePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final trip = ref.watch(activeTripControllerProvider);

    if (trip == null) {
      return AppScaffold(
        title: isArabic ? 'تقييم الرحلة' : 'Rate your trip',
        body: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('Driver details are unavailable for this session.'),
            const SizedBox(height: 16),
            AppButton(
              label: isArabic ? 'العودة للرئيسية' : 'Return home',
              onPressed: () => context.go('/rider/home'),
            ),
          ],
        ),
      );
    }

    final tags = [
      (
        id: 'professional',
        icon: Icons.thumb_up_outlined,
        label: isArabic ? 'محترف' : l10n.tagProfessional,
      ),
      (
        id: 'on_time',
        icon: Icons.schedule_rounded,
        label: isArabic ? 'في الوقت المحدد' : l10n.tagOnTime,
      ),
      (
        id: 'clean_car',
        icon: Icons.auto_awesome_outlined,
        label: isArabic ? 'سيارة نظيفة' : l10n.tagCleanCar,
      ),
      (
        id: 'friendly',
        icon: Icons.people_outline_rounded,
        label: isArabic ? 'ودود' : l10n.tagFriendly,
      ),
    ];

    final fareText = isArabic
        ? '${trip.finalFare.toStringAsFixed(2)} د.أ'
        : '${trip.finalFare.toStringAsFixed(2)} JOD';
    final inactiveStarColor =
        isDark ? const Color(0xFF4A446C) : const Color(0xFFC8C4CE);

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(
                  children: [
                    // Exact Option C Hero: Amman skyline + RideX arc wordmark + 104x104 ringed avatar
                    SizedBox(
                      height: 172,
                      width: double.infinity,
                      child: Stack(
                        alignment: Alignment.topCenter,
                        clipBehavior: Clip.none,
                        children: [
                          const Positioned(
                            top: 0,
                            left: -20,
                            right: -20,
                            child: HeritageAmmanSkyline(height: 164),
                          ),
                          const Positioned(
                            top: 10,
                            child: HeritageCompletionWordmark(),
                          ),
                          Positioned(
                            bottom: 2,
                            child: Container(
                              width: 104,
                              height: 104,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: palette.bg,
                                border: Border.all(
                                  color: palette.iris,
                                  width: 2.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: HeritageHomePalette.light.iris
                                        .withValues(alpha: 0.14),
                                    blurRadius: 22,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: const HeritageDriverAvatar(size: 94),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Exact .tc-heading (24px w800)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 290),
                      child: Text(
                        isArabic
                            ? 'كيف كانت رحلتك مع ${trip.driver.name}؟'
                            : 'How was your ride with\n${trip.driver.name}?',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          height: 1.24,
                          letterSpacing: isArabic ? 0 : -0.6,
                          color: palette.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Exact .tc-stars (34px stars, 8px gap)
                    Semantics(
                      label: 'Session rating for ${trip.driver.name}',
                      value: '$_rating of 5 stars',
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var star = 1; star <= 5; star++)
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              child: IconButton(
                                key: ValueKey('rating-star-$star'),
                                onPressed: (_submitting || _submitted)
                                    ? null
                                    : () => setState(() => _rating = star),
                                iconSize: 34,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 44,
                                  minHeight: 44,
                                ),
                                tooltip: '$star stars',
                                icon: Icon(
                                  Icons.star_rounded,
                                  color: star <= _rating
                                      ? const Color(0xFFF5B400)
                                      : inactiveStarColor,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Exact .tc-tags (2x2 grid, 46px height, pill radius)
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _FeedbackChip(
                                icon: tags[0].icon,
                                label: tags[0].label,
                                selected: _selectedTags.contains(tags[0].id),
                                palette: palette,
                                onTap: () => _toggleTag(tags[0].id),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _FeedbackChip(
                                icon: tags[1].icon,
                                label: tags[1].label,
                                selected: _selectedTags.contains(tags[1].id),
                                palette: palette,
                                onTap: () => _toggleTag(tags[1].id),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _FeedbackChip(
                                icon: tags[2].icon,
                                label: tags[2].label,
                                selected: _selectedTags.contains(tags[2].id),
                                palette: palette,
                                onTap: () => _toggleTag(tags[2].id),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _FeedbackChip(
                                icon: tags[3].icon,
                                label: tags[3].label,
                                selected: _selectedTags.contains(tags[3].id),
                                palette: palette,
                                onTap: () => _toggleTag(tags[3].id),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Exact .tc-summary-card with Cash Banknote SVG + Final Fare
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 15,
                      ),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: palette.line),
                        boxShadow: [
                          BoxShadow(
                            color:
                                const Color(0xFF242233).withValues(alpha: 0.04),
                            blurRadius: 14,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 36,
                            height: 36,
                            child: Center(
                              child: HeritageCashBanknoteIcon(
                                width: 34,
                                height: 28,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isArabic ? 'الدفع' : l10n.paymentLabel,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    height: 1.25,
                                    color: palette.ink,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isArabic
                                      ? 'نقداً (للسائق)'
                                      : l10n.cashToDriver,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: palette.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 38,
                            margin: const EdgeInsets.symmetric(horizontal: 14),
                            color: palette.line,
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                isArabic ? 'الأجرة النهائية' : 'Final Fare',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: palette.secondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                fareText,
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  color: palette.ink,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Exact .tc-receipt-row
                    Material(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => context.push('/history/${trip.id}'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 15,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: palette.line),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF242233)
                                    .withValues(alpha: 0.04),
                                blurRadius: 12,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.receipt_long_outlined,
                                size: 20,
                                color: palette.ink,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  isArabic
                                      ? 'عرض إيصال الرحلة'
                                      : l10n.viewTripReceipt,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: palette.ink,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 20,
                                color: palette.secondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Honest demo-session disclosure
                    Text(
                      isArabic
                          ? 'وضع تجريبي: يُحفظ هذا التقييم في الجلسة الحالية فقط.'
                          : 'Demo only: this rating stays in this session and is not saved.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: palette.secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Exact .tc-actions bottom full-pill buttons
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      key: const ValueKey('submit-rating-button'),
                      onPressed: (_rating > 0 && !_submitting && !_submitted)
                          ? _submitRating
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: HeritageHomePalette.light.iris,
                        disabledBackgroundColor: HeritageHomePalette.light.iris
                            .withValues(alpha: 0.48),
                        foregroundColor: Colors.white,
                        disabledForegroundColor:
                            Colors.white.withValues(alpha: 0.90),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isArabic ? 'إرسال التقييم' : 'Submit rating',
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.check_rounded, size: 18),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: TextButton(
                      key: const ValueKey('skip-rating-button'),
                      onPressed: () => context.go('/rider/home'),
                      style: TextButton.styleFrom(
                        backgroundColor: palette.chipBg,
                        foregroundColor: palette.ink,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: Text(
                        isArabic ? 'تخطي' : 'Skip',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: palette.ink,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedbackChip extends StatelessWidget {
  const _FeedbackChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? palette.soft : palette.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? palette.iris : palette.line,
              width: selected ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF242233).withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: palette.iris,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? palette.iris : palette.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
