import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ridex/app/theme/app_radii.dart';
import 'package:ridex/app/theme/app_spacing.dart';
import 'package:ridex/core/models/app_notification.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/widgets/app_empty_view.dart';
import 'package:ridex/core/widgets/app_scaffold.dart';
import 'package:ridex/core/widgets/mock_bottom_nav_bar.dart';
import 'package:ridex/features/history/presentation/widgets/heritage_history_icons.dart';
import 'package:ridex/features/p9_backend/p9_integration_providers.dart';
import 'package:ridex/features/p9_engagement/engagement_notifications_screen.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_saved_place_icons.dart';

/// Rider & Driver notifications entry screen (`/notifications`).
///
/// For authenticated Riders when the live Supabase engagement notification
/// controller ([p9EngagementNotificationControllerProvider]) is active, this
/// delegates directly to [EngagementNotificationsScreen]. Otherwise it renders
/// the matching Heritage Option A design backed by
/// [notificationsControllerProvider] (preserving existing unit/demo tests).
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  bool _unreadOnly = false;

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(sessionControllerProvider).role ?? RideRole.rider;
    final notifications = ref.watch(notificationsControllerProvider);
    if (role == RideRole.driver) {
      return _DriverNotificationsScreen(notifications: notifications);
    }

    // Prefer the real Supabase-backed P9 engagement controller when available.
    final p9Controller = ref.watch(p9EngagementNotificationControllerProvider);
    if (p9Controller != null) {
      return EngagementNotificationsScreen(
        key: ObjectKey(p9Controller),
        controller: p9Controller,
      );
    }

    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final unreadCount = notifications.where((item) => !item.isRead).length;
    final visible = _unreadOnly
        ? notifications.where((item) => !item.isRead).toList()
        : notifications;

    final unreadText = unreadCount == 0
        ? (isArabic ? 'لا توجد إشعارات غير مقروءة' : 'All caught up')
        : unreadCount == 1
            ? (isArabic ? '1 إشعار غير مقروء' : '1 unread notification')
            : (isArabic
                ? '$unreadCount إشعارات غير مقروءة'
                : '$unreadCount unread notifications');

    return Scaffold(
      backgroundColor: palette.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // .ntf-header
              Row(
                children: [
                  Transform.translate(
                    offset: Offset(isRtl ? 8 : -8, 0),
                    child: Semantics(
                      button: true,
                      label: isArabic ? 'رجوع' : 'Back',
                      child: InkWell(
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

              // .ntf-meta-row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      unreadText,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: palette.secondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  TextButton(
                    key: const Key('notifications-mark-all-read'),
                    onPressed: unreadCount == 0
                        ? null
                        : () => ref
                            .read(notificationsControllerProvider.notifier)
                            .markAllRead(),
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

              // .ntf-filters
              Row(
                children: [
                  Expanded(
                    child: _LocalFilterPill(
                      key: const ValueKey('notifications-filter-all'),
                      label: isArabic ? 'الكل' : 'All',
                      selected: !_unreadOnly,
                      palette: palette,
                      onTap: () => setState(() => _unreadOnly = false),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _LocalFilterPill(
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

              Expanded(
                child: notifications.isEmpty
                    ? Center(
                        child: Text(
                          isArabic
                              ? 'لا توجد إشعارات بعد.'
                              : 'No notifications yet.',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                      )
                    : visible.isEmpty
                        ? Center(
                            child: Text(
                              isArabic
                                  ? 'لا توجد إشعارات غير مقروءة.'
                                  : 'No unread notifications',
                              style: TextStyle(
                                fontSize: 15,
                                color: palette.secondary,
                              ),
                            ),
                          )
                        : ListView.builder(
                            itemCount: visible.length,
                            itemBuilder: (context, index) {
                              final item = visible[index];
                              return _LocalNotificationRow(
                                key: Key('notification-${item.id}'),
                                notification: item,
                                palette: palette,
                                onTap: item.isRead
                                    ? null
                                    : () => ref
                                        .read(notificationsControllerProvider
                                            .notifier)
                                        .markRead(item.id),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocalFilterPill extends StatelessWidget {
  const _LocalFilterPill({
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
    return Material(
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
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? Colors.white : palette.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _LocalNotificationRow extends StatelessWidget {
  const _LocalNotificationRow({
    super.key,
    required this.notification,
    required this.palette,
    this.onTap,
  });

  final AppNotification notification;
  final HeritageHomePalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isRead = notification.isRead;
    final iconBg = isRead ? palette.chipBg : palette.soft;
    final iconColor = isRead ? palette.secondary : palette.iris;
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
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: iconBg,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: HeritageBatch6Icon.car(size: 20, color: iconColor),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    notification.title,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: isRead ? FontWeight.w600 : FontWeight.w800,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    notification.body,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.42,
                      color: palette.secondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    notification.timeLabel,
                    style: TextStyle(fontSize: 12.5, color: palette.secondary),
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

class _DriverNotificationsScreen extends ConsumerWidget {
  const _DriverNotificationsScreen({required this.notifications});

  final List<AppNotification> notifications;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadCount = notifications.where((item) => !item.isRead).length;
    return AppScaffold(
      title: 'Notifications',
      showBack: true,
      bottomNavigationBar: const MockBottomNavBar(
        currentIndex: 0,
        profilePath: '/driver/profile',
      ),
      actions: [
        TextButton(
          key: const Key('notifications-mark-all-read'),
          onPressed: unreadCount == 0
              ? null
              : () => ref
                  .read(notificationsControllerProvider.notifier)
                  .markAllRead(),
          child: const Text('Mark all read'),
        ),
      ],
      body: notifications.isEmpty
          ? const AppEmptyView(
              title: 'No notifications',
              message: 'Trip requests and driver updates will appear here.',
            )
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: notifications.length,
              separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, index) {
                final notification = notifications[index];
                final isRead = notification.isRead;
                return Card(
                  key: Key('notification-${notification.id}'),
                  margin: EdgeInsets.zero,
                  color: isRead
                      ? null
                      : Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
                  child: ListTile(
                    onTap: isRead
                        ? null
                        : () => ref
                            .read(notificationsControllerProvider.notifier)
                            .markRead(notification.id),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.card),
                    ),
                    title: Text(notification.title),
                    subtitle: Text(notification.body),
                    trailing: Text(notification.timeLabel),
                  ),
                );
              },
            ),
    );
  }
}
