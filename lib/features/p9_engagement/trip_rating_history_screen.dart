import 'package:flutter/material.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_history_icons.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

import 'heritage_rating_catalog.dart';
import 'trip_rating_contract.dart';
import 'trip_rating_controller.dart';

const List<String> _ratingArabicMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

const List<String> _ratingEnglishMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

class TripRatingHistoryScreen extends StatefulWidget {
  const TripRatingHistoryScreen({
    super.key,
    required this.controller,
    this.isDriverView = false,
  });

  final TripRatingController controller;
  final bool isDriverView;

  @override
  State<TripRatingHistoryScreen> createState() =>
      _TripRatingHistoryScreenState();
}

class _TripRatingHistoryScreenState extends State<TripRatingHistoryScreen> {
  static const Color _starGold = Color(0xFFF5B400);

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.controller.historyStatus == RatingHistoryStatus.initial) {
        widget.controller.loadHistory();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final canPop = Navigator.of(context).canPop();

    final titleText = widget.isDriverView
        ? (isArabic ? 'التقييمات المستلمة' : 'Received Ratings')
        : (isArabic ? 'تقييمات رحلاتي' : 'My Trip Ratings');

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: palette.bg,
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                      child: Row(
                        children: [
                          if (canPop) ...[
                            Transform.translate(
                              offset: Offset(isRtl ? 8 : -8, 0),
                              child: Semantics(
                                button: true,
                                label: isArabic ? 'رجوع' : 'Back',
                                child: InkWell(
                                  key: const Key('p9-rating-history-back'),
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => Navigator.of(context).maybePop(),
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Center(
                                      child: HeritageHistoryIcon.backArrow(
                                        size: 22,
                                        color: palette.ink,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                          ],
                          Expanded(
                            child: Text(
                              titleText,
                              style: TextStyle(
                                fontFamily: fontFamily,
                                fontFamilyFallback:
                                    AppTextStyles.fontFamilyFallback,
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                letterSpacing: isArabic ? 0 : -0.6,
                                color: palette.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _buildBody(
                        context,
                        widget.controller,
                        palette: palette,
                        isDark: isDark,
                        isArabic: isArabic,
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

  Widget _buildBody(
    BuildContext context,
    TripRatingController controller, {
    required HeritageHomePalette palette,
    required bool isDark,
    required bool isArabic,
  }) {
    if (controller.accessDenied) {
      return _StateCard(
        palette: palette,
        icon: Icons.lock_outline_rounded,
        iconColor: palette.coral,
        iconBackground: palette.coral.withValues(alpha: isDark ? 0.18 : 0.12),
        messageKey: const Key('p9-rating-history-unauthorized'),
        message: isArabic
            ? 'تم رفض الوصول. ليس لديك صلاحية عرض سجل التقييمات.'
            : 'Access denied. You are not authorized to view rating history.',
      );
    }

    if (controller.sessionExpired) {
      return _StateCard(
        palette: palette,
        icon: Icons.schedule_rounded,
        iconColor: palette.coral,
        iconBackground: palette.coral.withValues(alpha: isDark ? 0.18 : 0.12),
        messageKey: const Key('p9-rating-history-session-expired'),
        message: isArabic
            ? 'انتهت صلاحية جلستك. يرجى تسجيل الدخول مجدداً.'
            : 'Your session has expired. Please sign in again.',
      );
    }

    switch (controller.historyStatus) {
      case RatingHistoryStatus.initial:
      case RatingHistoryStatus.loading:
        return Center(
          child: CircularProgressIndicator(
            key: const Key('p9-rating-history-loading'),
            color: palette.iris,
          ),
        );

      case RatingHistoryStatus.unauthorized:
        return _StateCard(
          palette: palette,
          icon: Icons.lock_outline_rounded,
          iconColor: palette.coral,
          iconBackground: palette.coral.withValues(alpha: isDark ? 0.18 : 0.12),
          messageKey: const Key('p9-rating-history-unauthorized'),
          message: isArabic
              ? 'تم رفض الوصول. ليس لديك صلاحية عرض سجل التقييمات.'
              : 'Access denied. You are not authorized to view rating history.',
        );

      case RatingHistoryStatus.sessionExpired:
        return _StateCard(
          palette: palette,
          icon: Icons.schedule_rounded,
          iconColor: palette.coral,
          iconBackground: palette.coral.withValues(alpha: isDark ? 0.18 : 0.12),
          messageKey: const Key('p9-rating-history-session-expired'),
          message: isArabic
              ? 'انتهت صلاحية جلستك. يرجى تسجيل الدخول مجدداً.'
              : 'Your session has expired. Please sign in again.',
        );

      case RatingHistoryStatus.error:
        return _StateCard(
          palette: palette,
          icon: Icons.error_outline_rounded,
          iconColor: palette.coral,
          iconBackground: palette.coral.withValues(alpha: isDark ? 0.18 : 0.12),
          messageKey: const Key('p9-rating-history-error'),
          message: isArabic
              ? 'تعذر تحميل سجل التقييمات.'
              : 'Unable to load your rating history.',
          action: ElevatedButton(
            key: const Key('p9-rating-history-retry'),
            onPressed: controller.retryHistory,
            style: ElevatedButton.styleFrom(
              backgroundColor: palette.iris,
              foregroundColor: Colors.white,
              elevation: 0,
              minimumSize: const Size(148, 46),
              shape: const StadiumBorder(),
            ),
            child: Text(
              isArabic ? 'إعادة المحاولة' : 'Retry',
              style: TextStyle(
                fontFamily: isArabic
                    ? AppTextStyles.arabicFontFamily
                    : AppTextStyles.fontFamily,
                fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );

      case RatingHistoryStatus.ready:
        if (controller.ratings.isEmpty && !controller.hasMoreHistory) {
          return _StateCard(
            palette: palette,
            icon: Icons.star_rounded,
            iconColor: palette.iris,
            iconBackground: palette.soft,
            messageKey: const Key('p9-rating-history-empty'),
            message: widget.isDriverView
                ? (isArabic
                    ? 'لم تستلم تقييمات من الركاب بعد.'
                    : 'No passenger ratings received yet.')
                : (isArabic
                    ? 'لم تقم بتقييم أي رحلة بعد.'
                    : 'You have not rated any trips yet.'),
            subtitle: widget.isDriverView
                ? (isArabic
                    ? 'ستظهر تقييمات الركاب بعد إتمام الرحلات هنا.'
                    : 'Passenger ratings from completed trips will appear here.')
                : (isArabic
                    ? 'بعد إتمام رحلتك، ستظهر تقييماتك المرسلة هنا.'
                    : 'Your submitted ratings for completed trips will appear here.'),
          );
        }

        final inactiveStarColor =
            isDark ? const Color(0xFF4A446C) : const Color(0xFFC8C4CE);

        return Column(
          children: [
            if (controller.ratings.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                child: _SummaryHeroCard(
                  ratings: controller.ratings,
                  hasMoreHistory: controller.hasMoreHistory,
                  isDriverView: widget.isDriverView,
                  isArabic: isArabic,
                  isDark: isDark,
                  palette: palette,
                  starGold: _starGold,
                  inactiveStarColor: inactiveStarColor,
                ),
              ),
            Expanded(
              child: ListView.builder(
                key: const Key('p9-rating-history-list'),
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                itemCount: controller.ratings.length,
                itemBuilder: (context, index) {
                  final rating = controller.ratings[index];
                  return _RatingHistoryCard(
                    key: Key('p9-rating-history-item-${rating.id}'),
                    rating: rating,
                    isDriverView: widget.isDriverView,
                    isArabic: isArabic,
                    isDark: isDark,
                    palette: palette,
                    starGold: _starGold,
                    inactiveStarColor: inactiveStarColor,
                  );
                },
              ),
            ),
            if (controller.hasMoreHistory || controller.historyLoadMoreFailed)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (controller.historyLoadMoreFailed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          isArabic
                              ? 'تعذر تحميل المزيد من التقييمات. يرجى إعادة المحاولة.'
                              : 'Unable to load more ratings. Please retry.',
                          key: const Key('p9-rating-history-load-more-error'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: isArabic
                                ? AppTextStyles.arabicFontFamily
                                : AppTextStyles.fontFamily,
                            fontFamilyFallback:
                                AppTextStyles.fontFamilyFallback,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: palette.coral,
                          ),
                        ),
                      ),
                    if (controller.isLoadingMoreHistory)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: CircularProgressIndicator(
                            key: const Key(
                              'p9-rating-history-load-more-loading',
                            ),
                            color: palette.iris,
                          ),
                        ),
                      )
                    else
                      SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          key: const Key('p9-rating-history-load-more'),
                          onPressed: controller.isLoadingHistory
                              ? null
                              : controller.loadMoreHistory,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: palette.iris,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            controller.historyLoadMoreFailed
                                ? (isArabic
                                    ? 'إعادة تحميل المزيد'
                                    : 'Retry loading more')
                                : (isArabic ? 'تحميل المزيد' : 'Load More'),
                            style: TextStyle(
                              fontFamily: isArabic
                                  ? AppTextStyles.arabicFontFamily
                                  : AppTextStyles.fontFamily,
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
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
        );
    }
  }
}

class _SummaryHeroCard extends StatelessWidget {
  const _SummaryHeroCard({
    required this.ratings,
    required this.hasMoreHistory,
    required this.isDriverView,
    required this.isArabic,
    required this.isDark,
    required this.palette,
    required this.starGold,
    required this.inactiveStarColor,
  });

  final List<TripRating> ratings;
  final bool hasMoreHistory;
  final bool isDriverView;
  final bool isArabic;
  final bool isDark;
  final HeritageHomePalette palette;
  final Color starGold;
  final Color inactiveStarColor;

  @override
  Widget build(BuildContext context) {
    final total = ratings.length;
    final sum = ratings.fold<int>(0, (acc, r) => acc + r.stars);
    final average = total == 0 ? 0.0 : sum / total;

    final countLabel = _formatRatingCount(
      total,
      hasMore: hasMoreHistory,
      isArabic: isArabic,
      isDriverView: isDriverView,
    );
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;

    return Container(
      key: const Key('p9-rating-history-summary'),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            palette.soft.withValues(alpha: isDark ? 0.65 : 0.78),
            palette.surface,
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.line),
        boxShadow: isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0D242233),
                  blurRadius: 18,
                  offset: Offset(0, 6),
                ),
              ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  average.toStringAsFixed(1),
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                    letterSpacing: -0.6,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.star_rounded,
                  color: starGold,
                  size: 24,
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    for (var star = 1; star <= 5; star++)
                      Icon(
                        average >= star - 0.25
                            ? Icons.star_rounded
                            : (average >= star - 0.75
                                ? Icons.star_half_rounded
                                : Icons.star_rounded),
                        color: average >= star - 0.75
                            ? starGold
                            : inactiveStarColor,
                        size: 20,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  countLabel,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: palette.secondary,
                  ),
                ),
                if (hasMoreHistory) ...[
                  const SizedBox(height: 2),
                  Text(
                    isArabic
                        ? 'بناءً على التقييمات المحمّلة'
                        : 'Average based on loaded ratings',
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: palette.secondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RatingHistoryCard extends StatelessWidget {
  const _RatingHistoryCard({
    super.key,
    required this.rating,
    required this.isDriverView,
    required this.isArabic,
    required this.isDark,
    required this.palette,
    required this.starGold,
    required this.inactiveStarColor,
  });

  final TripRating rating;
  final bool isDriverView;
  final bool isArabic;
  final bool isDark;
  final HeritageHomePalette palette;
  final Color starGold;
  final Color inactiveStarColor;

  @override
  Widget build(BuildContext context) {
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    final rawComment = rating.comment?.trim();
    final parsed = rawComment != null && rawComment.isNotEmpty
        ? parseHeritageRatingComment(rawComment)
        : null;

    final tripLabel = formatHeritageTripRef(rating.tripId, isArabic: isArabic);
    final dateText = _formatRatingDate(
      rating.createdAt,
      isArabic: isArabic,
      isDriverView: isDriverView,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.line),
        boxShadow: isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0A242233),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var star = 1; star <= 5; star++)
                    Icon(
                      Icons.star_rounded,
                      color:
                          star <= rating.stars ? starGold : inactiveStarColor,
                      size: 21,
                    ),
                ],
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.soft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.star_rounded,
                      size: 13,
                      color: starGold,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '${rating.stars}.0',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: palette.soft,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.route_rounded,
                  size: 15,
                  color: palette.iris,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tripLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
              ),
            ],
          ),
          if (parsed != null && parsed.tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final tag in parsed.tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: palette.chipBg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: palette.line),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(tag.icon, size: 13, color: palette.iris),
                        const SizedBox(width: 5),
                        Text(
                          tag.label(isArabic: isArabic),
                          style: TextStyle(
                            fontFamily: fontFamily,
                            fontFamilyFallback:
                                AppTextStyles.fontFamilyFallback,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.chipInk,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          if (parsed != null &&
              parsed.customComment != null &&
              parsed.customComment!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: palette.chipBg.withValues(alpha: isDark ? 0.55 : 0.6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                parsed.customComment!,
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  height: 1.4,
                  color: palette.ink,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.schedule_rounded,
                size: 13.5,
                color: palette.secondary,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  dateText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: palette.secondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StateCard extends StatelessWidget {
  const _StateCard({
    required this.palette,
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.messageKey,
    required this.message,
    this.subtitle,
    this.action,
  });

  final HeritageHomePalette palette;
  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final Key messageKey;
  final String message;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: palette.line),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: iconBackground,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 30, color: iconColor),
              ),
              const SizedBox(height: 16),
              Text(
                message,
                key: messageKey,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                  color: palette.ink,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                    fontSize: 13.5,
                    height: 1.4,
                    color: palette.secondary,
                  ),
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: 18),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _formatRatingCount(
  int count, {
  required bool hasMore,
  required bool isArabic,
  required bool isDriverView,
}) {
  final countText = hasMore ? '$count+' : '$count';
  if (isArabic) {
    if (!hasMore && count == 1) {
      return isDriverView ? 'تقييم واحد مستلم' : 'تقييم واحد مرسل';
    }
    if (!hasMore && count >= 2 && count <= 10) {
      return isDriverView
          ? '$countText تقييمات مستلمة'
          : '$countText تقييمات مرسلة';
    }
    if (!hasMore && count >= 11 && count <= 99) {
      return isDriverView
          ? '$countText تقييماً مستلماً'
          : '$countText تقييماً مرسلاً';
    }
    return isDriverView ? '$countText تقييم مستلم' : '$countText تقييم مرسل';
  }
  final noun = (!hasMore && count == 1) ? 'rating' : 'ratings';
  return isDriverView
      ? '$countText $noun received'
      : '$countText $noun submitted';
}

String _formatRatingDate(
  DateTime timestamp, {
  required bool isArabic,
  required bool isDriverView,
}) {
  final dt = timestamp.toLocal();
  final month = isArabic
      ? _ratingArabicMonths[dt.month - 1]
      : _ratingEnglishMonths[dt.month - 1];
  final hour = dt.hour.toString().padLeft(2, '0');
  final minute = dt.minute.toString().padLeft(2, '0');
  if (isArabic) {
    final prefix = isDriverView ? 'تم الاستلام' : 'تم الإرسال';
    return '$prefix · ${dt.day} $month ${dt.year}، $hour:$minute';
  }
  final prefix = isDriverView ? 'Received' : 'Submitted';
  return '$prefix · $month ${dt.day}, ${dt.year} · $hour:$minute';
}
