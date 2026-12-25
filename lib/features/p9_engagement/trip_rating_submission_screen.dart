import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_history_icons.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_illustrations.dart';

import 'trip_rating_contract.dart';
import 'trip_rating_controller.dart';

class TripRatingSubmissionScreen extends StatefulWidget {
  const TripRatingSubmissionScreen({
    super.key,
    required this.controller,
    required this.tripId,
    this.driverName,
    this.fareDisplay,
  });

  final TripRatingController controller;
  final String tripId;
  final String? driverName;
  final String? fareDisplay;

  @override
  State<TripRatingSubmissionScreen> createState() =>
      _TripRatingSubmissionScreenState();
}

class _TripRatingSubmissionScreenState
    extends State<TripRatingSubmissionScreen> {
  int _stars = 0;
  final Set<String> _selectedTags = <String>{};
  final TextEditingController _commentController = TextEditingController();

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  void _toggleTag(String id) {
    setState(() {
      if (!_selectedTags.remove(id)) {
        _selectedTags.add(id);
      }
    });
  }

  String? _buildComment() {
    final text = _commentController.text.trim();
    if (text.isNotEmpty) return text;
    if (_selectedTags.isNotEmpty) return _selectedTags.join(', ');
    return null;
  }

  String _errorMessage(RatingFailure? failure, {required bool isArabic}) {
    switch (failure) {
      case RatingFailure.alreadyRated:
        return isArabic
            ? 'تم تقييم هذه الرحلة مسبقاً.'
            : 'This trip has already been rated.';
      case RatingFailure.tripNotCompleted:
        return isArabic
            ? 'يمكن تقييم الرحلات المكتملة فقط.'
            : 'Only completed trips can be rated.';
      case RatingFailure.invalidRating:
        return isArabic
            ? 'يرجى اختيار تقييم من 1 إلى 5 نجوم.'
            : 'Please select between 1 and 5 stars.';
      case RatingFailure.unauthorized:
        return isArabic
            ? 'تم رفض الوصول. ليس لديك صلاحية تقييم هذه الرحلة.'
            : 'Access denied. You are not authorized to rate this trip.';
      case RatingFailure.sessionExpired:
        return isArabic
            ? 'انتهت صلاحية جلستك. يرجى تسجيل الدخول مجدداً.'
            : 'Your session has expired. Please sign in again.';
      case RatingFailure.unavailable:
      case null:
        return isArabic
            ? 'تعذر إرسال التقييم. يرجى المحاولة مجدداً.'
            : 'Unable to submit rating. Please retry.';
    }
  }

  String _starRatingLabel(int stars, {required bool isArabic}) {
    return switch (stars) {
      1 => isArabic ? 'سيئ' : 'Poor',
      2 => isArabic ? 'مقبول' : 'Fair',
      3 => isArabic ? 'جيد' : 'Good',
      4 => isArabic ? 'رائع' : 'Great',
      5 => isArabic ? 'ممتاز!' : 'Excellent!',
      _ => isArabic ? 'اضغط على نجمة للتقييم' : 'Tap a star to rate',
    };
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final canPop = Navigator.of(context).canPop();
    final inactiveStarColor =
        isDark ? const Color(0xFF4A446C) : const Color(0xFFC8C4CE);
    final starLabelColor = _stars == 0
        ? palette.secondary
        : (isDark ? const Color(0xFFF5C942) : const Color(0xFFB47D00));

    final tags = [
      (
        id: 'professional',
        icon: Icons.thumb_up_outlined,
        label: isArabic ? 'محترف' : 'Professional',
      ),
      (
        id: 'on_time',
        icon: Icons.schedule_rounded,
        label: isArabic ? 'في الوقت المحدد' : 'On time',
      ),
      (
        id: 'clean_car',
        icon: Icons.auto_awesome_outlined,
        label: isArabic ? 'سيارة نظيفة' : 'Clean car',
      ),
      (
        id: 'friendly',
        icon: Icons.people_outline_rounded,
        label: isArabic ? 'ودود' : 'Friendly',
      ),
    ];

    final headingText = widget.driverName != null
        ? (isArabic
            ? 'كيف كانت رحلتك مع ${widget.driverName}؟'
            : 'How was your ride with\n${widget.driverName}?')
        : (isArabic ? 'كيف كانت رحلتك؟' : 'How was your trip?');

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final submitted = controller.hasSubmitted(widget.tripId);
        final submitting = controller.isSubmitting;
        final expired = controller.sessionExpired;
        final denied = controller.accessDenied;
        final disabled = submitting || submitted || expired || denied;

        final success = submitted &&
            controller.submissionStatus == RatingSubmissionStatus.success;

        return Scaffold(
          backgroundColor: palette.bg,
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Heritage Option C Hero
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
                                  if (canPop)
                                    PositionedDirectional(
                                      top: 10,
                                      start: 0,
                                      child: Semantics(
                                        button: true,
                                        label: isArabic ? 'رجوع' : 'Back',
                                        child: Material(
                                          color: palette.surface
                                              .withValues(alpha: 0.92),
                                          shape: CircleBorder(
                                            side:
                                                BorderSide(color: palette.line),
                                          ),
                                          elevation: 0,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              boxShadow: isDark
                                                  ? null
                                                  : palette.controlShadow,
                                            ),
                                            child: InkWell(
                                              key: const Key('p9-rating-back'),
                                              customBorder:
                                                  const CircleBorder(),
                                              onTap: () => Navigator.of(context)
                                                  .maybePop(),
                                              child: SizedBox(
                                                width: 40,
                                                height: 40,
                                                child: Center(
                                                  child: HeritageHistoryIcon
                                                      .backArrow(
                                                    size: 20,
                                                    color: palette.ink,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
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
                                            color: HeritageHomePalette
                                                .light.iris
                                                .withValues(alpha: 0.14),
                                            blurRadius: 22,
                                            offset: const Offset(0, 8),
                                          ),
                                        ],
                                      ),
                                      child:
                                          const HeritageDriverAvatar(size: 94),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              headingText,
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                height: 1.24,
                                letterSpacing: isArabic ? 0 : -0.6,
                                color: palette.ink,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 14),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (var star = 1; star <= 5; star++)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: IconButton(
                                      key: Key('p9-rating-star-$star'),
                                      onPressed: disabled
                                          ? null
                                          : () => setState(() => _stars = star),
                                      iconSize: 34,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 44,
                                        minHeight: 44,
                                      ),
                                      icon: Icon(
                                        Icons.star_rounded,
                                        color: star <= _stars
                                            ? const Color(0xFFF5B400)
                                            : inactiveStarColor,
                                      ),
                                      tooltip: isArabic
                                          ? '$star نجوم'
                                          : '$star ${star == 1 ? 'star' : 'stars'}',
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            SizedBox(
                              height: 22,
                              child: Center(
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  child: Text(
                                    _starRatingLabel(
                                      _stars,
                                      isArabic: isArabic,
                                    ),
                                    key: _stars == 0
                                        ? const Key('p9-rating-star-prompt')
                                        : const Key('p9-rating-star-label'),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: _stars == 0 ? 13 : 14.5,
                                      fontWeight: _stars == 0
                                          ? FontWeight.w500
                                          : FontWeight.w700,
                                      color: starLabelColor,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Column(
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: _RatingTagPill(
                                        icon: tags[0].icon,
                                        label: tags[0].label,
                                        selected:
                                            _selectedTags.contains(tags[0].id),
                                        palette: palette,
                                        onTap: disabled
                                            ? null
                                            : () => _toggleTag(tags[0].id),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: _RatingTagPill(
                                        icon: tags[1].icon,
                                        label: tags[1].label,
                                        selected:
                                            _selectedTags.contains(tags[1].id),
                                        palette: palette,
                                        onTap: disabled
                                            ? null
                                            : () => _toggleTag(tags[1].id),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _RatingTagPill(
                                        icon: tags[2].icon,
                                        label: tags[2].label,
                                        selected:
                                            _selectedTags.contains(tags[2].id),
                                        palette: palette,
                                        onTap: disabled
                                            ? null
                                            : () => _toggleTag(tags[2].id),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: _RatingTagPill(
                                        icon: tags[3].icon,
                                        label: tags[3].label,
                                        selected:
                                            _selectedTags.contains(tags[3].id),
                                        palette: palette,
                                        onTap: disabled
                                            ? null
                                            : () => _toggleTag(tags[3].id),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              key: const Key('p9-rating-comment'),
                              controller: _commentController,
                              enabled: !disabled,
                              maxLines: 2,
                              maxLength: 500,
                              style: TextStyle(color: palette.ink),
                              decoration: InputDecoration(
                                labelText: isArabic
                                    ? 'ملاحظة (اختياري)'
                                    : 'Comment (optional)',
                                filled: true,
                                fillColor: palette.surface,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide(color: palette.line),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide(color: palette.line),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide(
                                    color: palette.iris,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                            if (submitting)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    key: const Key('p9-rating-submitting'),
                                    color: palette.iris,
                                  ),
                                ),
                              ),
                            if (success)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.aqua.withValues(
                                      alpha: isDark ? 0.16 : 0.11,
                                    ),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color:
                                          palette.aqua.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.check_circle_rounded,
                                        size: 18,
                                        color: palette.aqua,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          isArabic
                                              ? 'شكراً! تم إرسال تقييمك.'
                                              : 'Thank you! Your rating has been submitted.',
                                          key: const Key('p9-rating-success'),
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: palette.aqua,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (denied)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Text(
                                  isArabic
                                      ? 'تم رفض الوصول. ليس لديك صلاحية تقييم هذه الرحلة.'
                                      : 'Access denied. You are not authorized to rate this trip.',
                                  key: const Key('p9-rating-unauthorized'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: palette.coral),
                                ),
                              ),
                            if (expired)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Text(
                                  isArabic
                                      ? 'انتهت صلاحية جلستك. يرجى تسجيل الدخول مجدداً.'
                                      : 'Your session has expired. Please sign in again.',
                                  key: const Key('p9-rating-session-expired'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: palette.coral),
                                ),
                              ),
                            if (controller.submissionStatus ==
                                    RatingSubmissionStatus.error &&
                                !expired)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Text(
                                  _errorMessage(
                                    controller.submissionFailure,
                                    isArabic: isArabic,
                                  ),
                                  key: const Key('p9-rating-error'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: palette.coral),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: double.infinity,
                            height: 54,
                            child: ElevatedButton(
                              key: const Key('p9-rating-submit'),
                              onPressed: disabled || _stars == 0
                                  ? null
                                  : () => controller.submit(
                                        tripId: widget.tripId,
                                        stars: _stars,
                                        comment: _buildComment(),
                                      ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: HeritageHomePalette.light.iris,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              child: Text(
                                success
                                    ? (isArabic
                                        ? 'تم إرسال التقييم'
                                        : 'Rating Submitted')
                                    : (isArabic
                                        ? 'إرسال التقييم'
                                        : 'Submit Rating'),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (success)
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton(
                                key: const Key('p9-rating-done'),
                                onPressed: () {
                                  if (GoRouter.maybeOf(context) != null) {
                                    context.go('/rider/home');
                                  } else if (Navigator.of(context).canPop()) {
                                    Navigator.of(context).pop();
                                  }
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor:
                                      HeritageHomePalette.light.iris,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                child: Text(
                                  isArabic ? 'العودة للرئيسية' : 'Back to Home',
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            )
                          else
                            SizedBox(
                              width: double.infinity,
                              height: 48,
                              child: OutlinedButton(
                                onPressed: () {
                                  if (Navigator.of(context).canPop()) {
                                    Navigator.of(context).pop();
                                  } else if (GoRouter.maybeOf(context) !=
                                      null) {
                                    context.go('/rider/home');
                                  }
                                },
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: palette.chipBg,
                                  foregroundColor: palette.ink,
                                  side: BorderSide(color: palette.line),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                child: Text(
                                  isArabic ? 'تخطي' : 'Skip',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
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
            ),
          ),
        );
      },
    );
  }
}

class _RatingTagPill extends StatelessWidget {
  const _RatingTagPill({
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
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? palette.soft : palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: selected ? palette.iris : palette.line,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 46,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 17, color: palette.iris),
                const SizedBox(width: 7),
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
      ),
    );
  }
}
