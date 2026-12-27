import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_history_icons.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/trips/presentation/widgets/heritage_trip_illustrations.dart';

import 'heritage_rating_catalog.dart';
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
  bool _showStarHint = false;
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
    return formatHeritageRatingComment(
      selectedTags: _selectedTags,
      customComment: _commentController.text,
    );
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

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    final canPop = Navigator.of(context).canPop();
    final inactiveStarColor =
        isDark ? const Color(0xFF4A446C) : const Color(0xFFC8C4CE);
    final starLabelColor = _stars == 0
        ? palette.secondary
        : (isDark ? const Color(0xFFF5C942) : const Color(0xFFB47D00));

    final hasDriverName =
        widget.driverName != null && widget.driverName!.trim().isNotEmpty;
    final headingText = hasDriverName
        ? (isArabic
            ? 'كيف كانت رحلتك مع ${widget.driverName!.trim()}؟'
            : 'How was your ride with ${widget.driverName!.trim()}?')
        : (isArabic ? 'كيف كانت رحلتك؟' : 'How was your trip?');
    final semanticsGroupLabel = hasDriverName
        ? (isArabic
            ? 'قيّم رحلتك مع ${widget.driverName!.trim()}'
            : 'Rate your ride with ${widget.driverName!.trim()}')
        : (isArabic ? 'قيّم رحلتك' : 'Rate your trip');
    final hasFare =
        widget.fareDisplay != null && widget.fareDisplay!.trim().isNotEmpty;
    final hasTripId = widget.tripId.trim().isNotEmpty;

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
                                                width: 44,
                                                height: 44,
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
                                            color: palette.iris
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
                                fontFamily: fontFamily,
                                fontFamilyFallback:
                                    AppTextStyles.fontFamilyFallback,
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                height: 1.24,
                                letterSpacing: isArabic ? 0 : -0.6,
                                color: palette.ink,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 14),
                            Semantics(
                              container: true,
                              label: semanticsGroupLabel,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  for (var star = 1; star <= 5; star++)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      child: Semantics(
                                        inMutuallyExclusiveGroup: true,
                                        selected: _stars == star,
                                        checked: _stars == star,
                                        label: isArabic
                                            ? '$star نجوم'
                                            : '$star ${star == 1 ? 'star' : 'stars'}',
                                        child: IconButton(
                                          key: Key('p9-rating-star-$star'),
                                          onPressed: disabled
                                              ? null
                                              : () => setState(() {
                                                    _stars = star;
                                                    _showStarHint = false;
                                                  }),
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
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            SizedBox(
                              height: 22,
                              child: Center(
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  child: Text(
                                    heritageStarRatingLabel(
                                      _stars,
                                      isArabic: isArabic,
                                    ),
                                    key: _stars == 0
                                        ? const Key('p9-rating-star-prompt')
                                        : const Key('p9-rating-star-label'),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: fontFamily,
                                      fontFamilyFallback:
                                          AppTextStyles.fontFamilyFallback,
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
                                        icon: kHeritageRatingTags[0].icon,
                                        label: kHeritageRatingTags[0]
                                            .label(isArabic: isArabic),
                                        selected: _selectedTags.contains(
                                            kHeritageRatingTags[0].id),
                                        palette: palette,
                                        fontFamily: fontFamily,
                                        onTap: disabled
                                            ? null
                                            : () => _toggleTag(
                                                kHeritageRatingTags[0].id),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: _RatingTagPill(
                                        icon: kHeritageRatingTags[1].icon,
                                        label: kHeritageRatingTags[1]
                                            .label(isArabic: isArabic),
                                        selected: _selectedTags.contains(
                                            kHeritageRatingTags[1].id),
                                        palette: palette,
                                        fontFamily: fontFamily,
                                        onTap: disabled
                                            ? null
                                            : () => _toggleTag(
                                                kHeritageRatingTags[1].id),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _RatingTagPill(
                                        icon: kHeritageRatingTags[2].icon,
                                        label: kHeritageRatingTags[2]
                                            .label(isArabic: isArabic),
                                        selected: _selectedTags.contains(
                                            kHeritageRatingTags[2].id),
                                        palette: palette,
                                        fontFamily: fontFamily,
                                        onTap: disabled
                                            ? null
                                            : () => _toggleTag(
                                                kHeritageRatingTags[2].id),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: _RatingTagPill(
                                        icon: kHeritageRatingTags[3].icon,
                                        label: kHeritageRatingTags[3]
                                            .label(isArabic: isArabic),
                                        selected: _selectedTags.contains(
                                            kHeritageRatingTags[3].id),
                                        palette: palette,
                                        fontFamily: fontFamily,
                                        onTap: disabled
                                            ? null
                                            : () => _toggleTag(
                                                kHeritageRatingTags[3].id),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            if (hasFare) ...[
                              const SizedBox(height: 16),
                              Container(
                                key: const Key('p9-rating-summary-card'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.surface,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: palette.line),
                                  boxShadow: isDark
                                      ? null
                                      : [
                                          BoxShadow(
                                            color: const Color(0xFF242233)
                                                .withValues(alpha: 0.04),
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
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            isArabic ? 'الدفع' : 'Payment',
                                            style: TextStyle(
                                              fontFamily: fontFamily,
                                              fontFamilyFallback: AppTextStyles
                                                  .fontFamilyFallback,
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
                                                : 'Cash (to driver)',
                                            style: TextStyle(
                                              fontFamily: fontFamily,
                                              fontFamilyFallback: AppTextStyles
                                                  .fontFamilyFallback,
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
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      color: palette.line,
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          isArabic
                                              ? 'الأجرة النهائية'
                                              : 'Final Fare',
                                          style: TextStyle(
                                            fontFamily: fontFamily,
                                            fontFamilyFallback: AppTextStyles
                                                .fontFamilyFallback,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: palette.secondary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          widget.fareDisplay!.trim(),
                                          style: TextStyle(
                                            fontFamily: fontFamily,
                                            fontFamilyFallback: AppTextStyles
                                                .fontFamilyFallback,
                                            fontSize: 19,
                                            fontWeight: FontWeight.w800,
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
                            ],
                            if (hasTripId) ...[
                              const SizedBox(height: 12),
                              Material(
                                key: const Key('p9-rating-receipt-row'),
                                color: palette.surface,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(color: palette.line),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () {
                                    final router = GoRouter.maybeOf(context);
                                    if (router != null) {
                                      context.push(
                                        '/history/${widget.tripId.trim()}',
                                      );
                                    }
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 14,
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
                                                : 'View trip receipt',
                                            style: TextStyle(
                                              fontFamily: fontFamily,
                                              fontFamilyFallback: AppTextStyles
                                                  .fontFamilyFallback,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: palette.ink,
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          isArabic
                                              ? Icons.chevron_left_rounded
                                              : Icons.chevron_right_rounded,
                                          size: 20,
                                          color: palette.secondary,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            TextField(
                              key: const Key('p9-rating-comment'),
                              controller: _commentController,
                              enabled: !disabled,
                              maxLines: 2,
                              maxLength: 500,
                              style: TextStyle(
                                fontFamily: fontFamily,
                                fontFamilyFallback:
                                    AppTextStyles.fontFamilyFallback,
                                color: palette.ink,
                              ),
                              decoration: InputDecoration(
                                labelText: isArabic
                                    ? 'ملاحظة (اختياري)'
                                    : 'Comment (optional)',
                                labelStyle: TextStyle(
                                  fontFamily: fontFamily,
                                  fontFamilyFallback:
                                      AppTextStyles.fontFamilyFallback,
                                ),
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
                            if (_showStarHint && _stars == 0 && !submitted)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  isArabic
                                      ? 'اختر تقييماً بالنجوم أولاً، أو اضغط تخطي.'
                                      : 'Select a star rating first, or tap Skip.',
                                  key: const Key('p9-rating-star-hint'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: fontFamily,
                                    fontFamilyFallback:
                                        AppTextStyles.fontFamilyFallback,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: palette.coral,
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
                                            fontFamily: fontFamily,
                                            fontFamilyFallback: AppTextStyles
                                                .fontFamilyFallback,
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
                                  style: TextStyle(
                                    fontFamily: fontFamily,
                                    fontFamilyFallback:
                                        AppTextStyles.fontFamilyFallback,
                                    color: palette.coral,
                                  ),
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
                                  style: TextStyle(
                                    fontFamily: fontFamily,
                                    fontFamilyFallback:
                                        AppTextStyles.fontFamilyFallback,
                                    color: palette.coral,
                                  ),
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
                                  style: TextStyle(
                                    fontFamily: fontFamily,
                                    fontFamilyFallback:
                                        AppTextStyles.fontFamilyFallback,
                                    color: palette.coral,
                                  ),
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
                          if (success)
                            SizedBox(
                              width: double.infinity,
                              height: 54,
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
                                  backgroundColor: palette.iris,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: const StadiumBorder(),
                                ),
                                child: Text(
                                  isArabic ? 'العودة للرئيسية' : 'Back to Home',
                                  style: TextStyle(
                                    fontFamily: fontFamily,
                                    fontFamilyFallback:
                                        AppTextStyles.fontFamilyFallback,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            )
                          else ...[
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: !disabled && _stars == 0
                                  ? () => setState(() => _showStarHint = true)
                                  : null,
                              child: SizedBox(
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
                                    backgroundColor: palette.iris,
                                    foregroundColor: Colors.white,
                                    disabledBackgroundColor:
                                        palette.iris.withValues(alpha: 0.42),
                                    disabledForegroundColor: Colors.white,
                                    elevation: 0,
                                    shape: const StadiumBorder(),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        isArabic
                                            ? 'إرسال التقييم'
                                            : 'Submit rating',
                                        style: TextStyle(
                                          fontFamily: fontFamily,
                                          fontFamilyFallback:
                                              AppTextStyles.fontFamilyFallback,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const Icon(Icons.check_rounded, size: 19),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              height: 52,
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
                                  shape: const StadiumBorder(),
                                ),
                                child: Text(
                                  isArabic ? 'تخطي' : 'Skip',
                                  style: TextStyle(
                                    fontFamily: fontFamily,
                                    fontFamilyFallback:
                                        AppTextStyles.fontFamilyFallback,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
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
    required this.fontFamily,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final HeritageHomePalette palette;
  final String fontFamily;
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
                      fontFamily: fontFamily,
                      fontFamilyFallback: AppTextStyles.fontFamilyFallback,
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
