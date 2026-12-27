import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_history_icons.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_saved_place_icons.dart';

import 'engagement_notification_contract.dart';
import 'engagement_notification_controller.dart';

const List<String> _notifArabicMonths = [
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

const List<String> _notifEnglishMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Production notifications screen backed by [EngagementNotificationController]
/// (`user_list_notifications`, `user_unread_notification_count`,
/// `user_mark_notification_read`, `user_mark_all_notifications_read`).
///
/// Renders the approved RideX Heritage Notifications — Option A design for
/// Riders while preserving all `p9-*` keys, authorization guards, and Driver
/// notification behavior.
class EngagementNotificationsScreen extends StatefulWidget {
  const EngagementNotificationsScreen({super.key, required this.controller});

  final EngagementNotificationController controller;

  @override
  State<EngagementNotificationsScreen> createState() =>
      _EngagementNotificationsScreenState();
}

class _EngagementNotificationsScreenState
    extends State<EngagementNotificationsScreen> {
  bool _unreadOnly = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.controller.status == NotificationViewStatus.initial) {
        widget.controller.load();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        if (controller.role == EngagementRole.rider) {
          return _buildHeritageRiderScaffold(context, controller);
        }
        return _buildDriverScaffold(context, controller);
      },
    );
  }

  Widget _buildHeritageRiderScaffold(
    BuildContext context,
    EngagementNotificationController controller,
  ) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final effectiveUnread =
        controller.totalUnreadCount ?? controller.unreadCount;
    final unreadLabel = controller.hasExactUnreadCount
        ? _formatUnreadLabel(effectiveUnread, isArabic: isArabic)
        : (isArabic ? 'عدد غير المقروء غير متاح' : 'Unread total unavailable');

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // .ntf-header (.td-back-btn flush -8px inline-start)
              Row(
                children: [
                  Transform.translate(
                    offset: Offset(isRtl ? 8 : -8, 0),
                    child: Semantics(
                      button: true,
                      label: isArabic ? 'رجوع' : 'Back',
                      child: InkWell(
                        key: const ValueKey('notifications-back-button'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          if (Navigator.of(context).canPop()) {
                            Navigator.of(context).pop();
                          } else {
                            context.go('/rider/home');
                          }
                        },
                        child: SizedBox(
                          width: 38,
                          height: 38,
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
                  Expanded(
                    child: Text(
                      isArabic ? 'الإشعارات' : 'Notifications',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: isArabic ? 0 : -0.6,
                        color: palette.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // .ntf-meta-row (only when ready or loading with existing count)
              if (controller.status == NotificationViewStatus.ready) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        unreadLabel,
                        key: const Key('p9-unread-count'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: palette.secondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    TextButton(
                      key: const Key('p9-mark-all-read'),
                      onPressed: controller.isBusy || effectiveUnread == 0
                          ? null
                          : controller.markAllRead,
                      style: TextButton.styleFrom(
                        foregroundColor: palette.iris,
                        disabledForegroundColor:
                            palette.iris.withValues(alpha: 0.45),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 4,
                        ),
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        isArabic ? 'تحديد الكل كمقروء' : 'Mark all read',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // .ntf-filters (All / Unread)
                Row(
                  children: [
                    Expanded(
                      child: _NotifFilterPill(
                        key: const ValueKey('notifications-filter-all'),
                        label: isArabic ? 'الكل' : 'All',
                        selected: !_unreadOnly,
                        palette: palette,
                        onTap: () => setState(() => _unreadOnly = false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _NotifFilterPill(
                        key: const ValueKey('notifications-filter-unread'),
                        label: isArabic ? 'غير مقروء' : 'Unread',
                        selected: _unreadOnly,
                        palette: palette,
                        onTap: () => setState(() => _unreadOnly = true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
              ],

              Expanded(
                child: _buildHeritageRiderBody(
                  context,
                  controller,
                  palette: palette,
                  isArabic: isArabic,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeritageRiderBody(
    BuildContext context,
    EngagementNotificationController controller, {
    required HeritageHomePalette palette,
    required bool isArabic,
  }) {
    switch (controller.status) {
      case NotificationViewStatus.initial:
      case NotificationViewStatus.loading:
        return const Center(
          child: CircularProgressIndicator(
            key: Key('p9-notifications-loading'),
          ),
        );

      case NotificationViewStatus.unauthorized:
        return Center(
          child: Text(
            isArabic
                ? 'تم رفض الوصول. ليست لديك صلاحية لعرض هذه الإشعارات.'
                : 'Access denied. You are not authorized to view these notifications.',
            key: const Key('p9-notifications-unauthorized'),
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.ink, fontSize: 14.5),
          ),
        );

      case NotificationViewStatus.sessionExpired:
        return Center(
          child: Text(
            isArabic
                ? 'انتهت جلستك. يرجى تسجيل الدخول مرة أخرى.'
                : 'Your session has expired. Please sign in again.',
            key: const Key('p9-session-expired'),
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.ink, fontSize: 14.5),
          ),
        );

      case NotificationViewStatus.error:
        return Center(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: palette.line),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isArabic
                      ? 'تعذر تحميل الإشعارات.'
                      : 'Unable to load notifications.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('p9-notifications-retry'),
                  onPressed: controller.retry,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF625BF6),
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(isArabic ? 'إعادة المحاولة' : 'Retry'),
                ),
              ],
            ),
          ),
        );

      case NotificationViewStatus.ready:
        if (controller.notifications.isEmpty) {
          return Center(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: palette.line),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isArabic ? 'لا توجد إشعارات بعد.' : 'No notifications yet.',
                    key: const Key('p9-notifications-empty'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isArabic
                        ? 'ستظهر تحديثات الرحلات والإيصالات هنا.'
                        : 'Ride updates and receipts will appear here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13.5, color: palette.secondary),
                  ),
                ],
              ),
            ),
          );
        }

        final visible = _unreadOnly
            ? controller.notifications.where((n) => !n.isRead).toList()
            : controller.notifications;

        if (visible.isEmpty && _unreadOnly) {
          return Center(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: palette.line),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isArabic ? 'لا توجد إشعارات جديدة' : "You're all caught up",
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isArabic
                        ? 'لا توجد إشعارات غير مقروءة حالياً.'
                        : 'No unread notifications right now.',
                    style: TextStyle(fontSize: 13.5, color: palette.secondary),
                  ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: () => setState(() => _unreadOnly = false),
                    child: Text(
                      isArabic
                          ? 'عرض كل الإشعارات'
                          : 'View all notifications',
                      style: TextStyle(
                        color: palette.iris,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final children = <Widget>[];
        if (controller.isBusy && !controller.isLoadingMore) {
          children.add(
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: LinearProgressIndicator(),
            ),
          );
        }
        if (controller.failure != null &&
            !controller.isBusy &&
            !controller.loadMoreFailed) {
          children.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                isArabic
                    ? 'تعذر تحديث الإشعار. يرجى المحاولة مرة أخرى.'
                    : 'Unable to update notification. Please retry.',
                key: const Key('p9-notification-mutation-error'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.coral,
                ),
              ),
            ),
          );
        }

        String? lastGroup;
        for (final notification in visible) {
          final group = _notifDateGroup(
            notification.createdAt,
            isArabic: isArabic,
          );
          if (group != lastGroup) {
            if (lastGroup != null) {
              children.add(const SizedBox(height: 18));
            }
            children.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  group,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
              ),
            );
            lastGroup = group;
          }
          children.add(
            _HeritageNotificationRow(
              key: Key('p9-notification-${notification.id}'),
              title: notification.title,
              body: notification.body,
              timeLabel: _formatRelativeTime(
                notification.createdAt,
                isArabic: isArabic,
              ),
              isRead: notification.isRead,
              iconKind: _iconKindForNotification(
                notification.title,
                notification.body,
              ),
              palette: palette,
              onTap: controller.isBusy
                  ? null
                  : () => _openDetails(context, notification),
            ),
          );
        }

        final hasLoadMoreFooter =
            controller.hasMore || controller.loadMoreFailed;

        if (!hasLoadMoreFooter) {
          return ListView(children: children);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: ListView(children: children)),
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (controller.loadMoreFailed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        isArabic
                            ? 'تعذر تحميل المزيد من الإشعارات. يرجى المحاولة مرة أخرى.'
                            : 'Could not load more notifications. Please retry.',
                        key: const Key('p9-load-more-error'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: palette.coral),
                      ),
                    ),
                  if (controller.isLoadingMore)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: CircularProgressIndicator(
                          key: Key('p9-load-more-loading'),
                        ),
                      ),
                    )
                  else
                    OutlinedButton(
                      key: const Key('p9-load-more-button'),
                      onPressed: controller.isBusy ? null : controller.loadMore,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 46),
                        backgroundColor: palette.surface,
                        foregroundColor: palette.iris,
                        side: BorderSide(color: palette.line),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        controller.loadMoreFailed
                            ? (isArabic
                                ? 'إعادة المحاولة'
                                : 'Retry loading more')
                            : (isArabic ? 'تحميل المزيد' : 'Load More'),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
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

  Widget _buildDriverScaffold(
    BuildContext context,
    EngagementNotificationController controller,
  ) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Driver Notifications'),
        actions: [
          if (controller.status == NotificationViewStatus.ready)
            TextButton(
              key: const Key('p9-mark-all-read'),
              onPressed: controller.isBusy ||
                      (controller.totalUnreadCount ?? controller.unreadCount) ==
                          0
                  ? null
                  : controller.markAllRead,
              child: const Text('Mark all read'),
            ),
        ],
      ),
      body: _buildHeritageRiderBody(
        context,
        controller,
        palette: HeritageHomePalette.of(context),
        isArabic: false,
      ),
    );
  }

  Future<void> _openDetails(
    BuildContext context,
    EngagementNotification notification,
  ) async {
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    if (!notification.isRead) {
      await widget.controller.markRead(notification.id);
    }
    final detail = await widget.controller.fetchDetail(notification.id);

    if (!context.mounted) return;

    // Never display cached details if authorization or lookup failed.
    if (detail == null) {
      if (widget.controller.status != NotificationViewStatus.sessionExpired &&
          widget.controller.status != NotificationViewStatus.unauthorized) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'تعذر فتح تفاصيل الإشعار.'
                  : 'Unable to open notification details.',
            ),
          ),
        );
      }
      return;
    }

    final palette = HeritageHomePalette.of(context);
    final tripMatch = RegExp(
      r'(?:trip|ride)[-_]([A-Za-z0-9-]{2,})',
      caseSensitive: false,
    ).firstMatch('${detail.title} ${detail.body}');
    final lowerText = '${detail.title} ${detail.body}'.toLowerCase();
    final isTripRelated = tripMatch != null ||
        lowerText.contains('trip') ||
        lowerText.contains('ride') ||
        lowerText.contains('driver') ||
        lowerText.contains('رحلت') ||
        lowerText.contains('سائق');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: Key('p9-notification-detail-${detail.id}'),
        backgroundColor: palette.surface,
        title: Text(
          detail.title,
          style: TextStyle(color: palette.ink, fontWeight: FontWeight.w800),
        ),
        content: Text(detail.body, style: TextStyle(color: palette.secondary)),
        actions: [
          if (isTripRelated)
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                final targetRoute = tripMatch != null
                    ? '/history/${tripMatch.group(0)}'
                    : '/history';
                context.push(targetRoute);
              },
              child: Text(
                isArabic ? 'عرض الرحلة' : 'View trip',
                style: TextStyle(
                  color: palette.iris,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(isArabic ? 'إغلاق' : 'Close'),
          ),
        ],
      ),
    );
  }
}

class _NotifFilterPill extends StatelessWidget {
  const _NotifFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final HeritageHomePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? const Color(0xFF625BF6) : palette.chipBg,
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(15),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? Colors.white : palette.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _NotifIconKind { car, heart, shield, cancelled, bell }

_NotifIconKind _iconKindForNotification(String title, String body) {
  final lower = '$title $body'.toLowerCase();
  if (lower.contains('cancel') || lower.contains('إلغاء')) {
    return _NotifIconKind.cancelled;
  }
  if (lower.contains('sign-in') ||
      lower.contains('security') ||
      lower.contains('safety') ||
      lower.contains('السلامة') ||
      lower.contains('تسجيل دخول')) {
    return _NotifIconKind.shield;
  }
  if (lower.contains('welcome') || lower.contains('أهلاً')) {
    return _NotifIconKind.heart;
  }
  if (lower.contains('ride') ||
      lower.contains('trip') ||
      lower.contains('driver') ||
      lower.contains('رحل') ||
      lower.contains('سائق')) {
    return _NotifIconKind.car;
  }
  return _NotifIconKind.bell;
}

class _HeritageNotificationRow extends StatelessWidget {
  const _HeritageNotificationRow({
    super.key,
    required this.title,
    required this.body,
    required this.timeLabel,
    required this.isRead,
    required this.iconKind,
    required this.palette,
    required this.onTap,
  });

  final String title;
  final String body;
  final String timeLabel;
  final bool isRead;
  final _NotifIconKind iconKind;
  final HeritageHomePalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final iconBg = isRead ? palette.chipBg : palette.soft;
    final iconColor = isRead ? palette.secondary : palette.iris;
    final iconWidget = switch (iconKind) {
      _NotifIconKind.car => HeritageBatch6Icon.car(size: 20, color: iconColor),
      _NotifIconKind.heart =>
        HeritageBatch6Icon.heart(size: 20, color: iconColor),
      _NotifIconKind.shield =>
        HeritageBatch6Icon.shield(size: 20, color: iconColor),
      _NotifIconKind.cancelled =>
        HeritageBatch6Icon.xCircle(size: 20, color: iconColor),
      _NotifIconKind.bell =>
        HeritageBatch6Icon.bell(size: 20, color: iconColor),
    };

    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: palette.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconBg,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: iconWidget,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: isRead ? FontWeight.w600 : FontWeight.w800,
                      height: 1.3,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.42,
                      color: palette.secondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    timeLabel,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.secondary,
                    ),
                  ),
                ],
              ),
            ),
            if (!isRead) ...[
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: palette.iris,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatUnreadLabel(int count, {required bool isArabic}) {
  if (count == 0) {
    return isArabic ? 'لا توجد إشعارات غير مقروءة' : '0 unread notifications';
  }
  if (count == 1) {
    return isArabic ? '1 إشعار غير مقروء' : '1 unread notification';
  }
  return isArabic ? '$count إشعارات غير مقروءة' : '$count unread notifications';
}

String _notifDateGroup(DateTime value, {required bool isArabic}) {
  final date = value.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  if (day == today) return isArabic ? 'اليوم' : 'Today';
  if (day == today.subtract(const Duration(days: 1))) {
    return isArabic ? 'أمس' : 'Yesterday';
  }
  final month = isArabic
      ? _notifArabicMonths[date.month - 1]
      : _notifEnglishMonths[date.month - 1];
  return '${date.day} $month';
}

String _formatRelativeTime(DateTime value, {required bool isArabic}) {
  final diff = DateTime.now().difference(value.toLocal());
  if (diff.inMinutes < 1) return isArabic ? 'الآن' : 'Just now';
  if (diff.inMinutes < 60) {
    final m = diff.inMinutes;
    return isArabic
        ? (m == 1
            ? 'قبل دقيقة'
            : (m == 2
                ? 'قبل دقيقتين'
                : (m <= 10 ? 'قبل $m دقائق' : 'قبل $m دقيقة')))
        : '$m min ago';
  }
  if (diff.inHours < 24) {
    final h = diff.inHours;
    return isArabic
        ? (h == 1 ? 'قبل ساعة' : (h == 2 ? 'قبل ساعتين' : 'قبل $h ساعات'))
        : (h == 1 ? '1 hour ago' : '$h hours ago');
  }
  return _notifDateGroup(value, isArabic: isArabic);
}
