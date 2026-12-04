import 'package:flutter/material.dart';

import 'engagement_notification_contract.dart';
import 'engagement_notification_controller.dart';

class EngagementNotificationsScreen extends StatefulWidget {
  const EngagementNotificationsScreen({super.key, required this.controller});

  final EngagementNotificationController controller;

  @override
  State<EngagementNotificationsScreen> createState() =>
      _EngagementNotificationsScreenState();
}

class _EngagementNotificationsScreenState
    extends State<EngagementNotificationsScreen> {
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

        return Scaffold(
          appBar: AppBar(
            title: Text(
              controller.role == EngagementRole.rider
                  ? 'Rider Notifications'
                  : 'Driver Notifications',
            ),
            actions: [
              if (controller.status == NotificationViewStatus.ready)
                TextButton(
                  key: const Key('p9-mark-all-read'),
                  onPressed: controller.isBusy ||
                          (controller.totalUnreadCount ??
                                  controller.unreadCount) ==
                              0
                      ? null
                      : controller.markAllRead,
                  child: const Text('Mark all read'),
                ),
            ],
          ),
          body: _buildBody(context, controller),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    EngagementNotificationController controller,
  ) {
    switch (controller.status) {
      case NotificationViewStatus.initial:
      case NotificationViewStatus.loading:
        return const Center(
          child: CircularProgressIndicator(
            key: Key('p9-notifications-loading'),
          ),
        );

      case NotificationViewStatus.unauthorized:
        return const Center(
          child: Text(
            'Access denied. You are not authorized to view these notifications.',
            key: Key('p9-notifications-unauthorized'),
            textAlign: TextAlign.center,
          ),
        );

      case NotificationViewStatus.sessionExpired:
        return const Center(
          child: Text(
            'Your session has expired. Please sign in again.',
            key: Key('p9-session-expired'),
            textAlign: TextAlign.center,
          ),
        );

      case NotificationViewStatus.error:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Unable to load notifications.'),
              const SizedBox(height: 12),
              ElevatedButton(
                key: const Key('p9-notifications-retry'),
                onPressed: controller.retry,
                child: const Text('Retry'),
              ),
            ],
          ),
        );

      case NotificationViewStatus.ready:
        if (controller.notifications.isEmpty) {
          return const Center(
            child: Text(
              'No notifications yet.',
              key: Key('p9-notifications-empty'),
            ),
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                controller.hasExactUnreadCount
                    ? '${controller.totalUnreadCount} unread notifications'
                    : 'Unread total unavailable',
                key: const Key('p9-unread-count'),
              ),
            ),

            // Show progress while updating notification state.
            if (controller.isBusy && !controller.isLoadingMore)
              const LinearProgressIndicator(),

            // Show mutation errors without removing existing data.
            if (controller.failure != null &&
                !controller.isBusy &&
                !controller.loadMoreFailed)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  'Unable to update notification. Please retry.',
                  key: Key('p9-notification-mutation-error'),
                ),
              ),

            // Notifications list.
            Expanded(
              child: ListView.builder(
                itemCount: controller.notifications.length,
                itemBuilder: (context, index) {
                  final notification = controller.notifications[index];

                  return ListTile(
                    key: Key('p9-notification-${notification.id}'),
                    leading: Icon(
                      notification.isRead
                          ? Icons.notifications_none
                          : Icons.notifications_active,
                    ),
                    title: Text(notification.title),
                    subtitle: Text(
                      notification.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: notification.isRead
                        ? null
                        : const Icon(Icons.circle, size: 10),
                    onTap: controller.isBusy
                        ? null
                        : () => _openDetails(context, notification),
                  );
                },
              ),
            ),

            // Pagination: Load More, loading indicator and retry.
            if (controller.hasMore || controller.loadMoreFailed)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (controller.loadMoreFailed)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Could not load more notifications. Please retry.',
                          key: Key('p9-load-more-error'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (controller.isLoadingMore)
                      const CircularProgressIndicator(
                        key: Key('p9-load-more-loading'),
                      )
                    else
                      ElevatedButton(
                        key: const Key('p9-load-more-button'),
                        onPressed:
                            controller.isBusy ? null : controller.loadMore,
                        child: Text(
                          controller.loadMoreFailed
                              ? 'Retry loading more'
                              : 'Load More',
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
    }
  }

  Future<void> _openDetails(
    BuildContext context,
    EngagementNotification notification,
  ) async {
    final detail = await widget.controller.fetchDetail(notification.id);

    if (!context.mounted) return;

    // Never display cached details if authorization or lookup failed.
    if (detail == null) {
      if (widget.controller.status != NotificationViewStatus.sessionExpired &&
          widget.controller.status != NotificationViewStatus.unauthorized) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to open notification details.')),
        );
      }
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: Key('p9-notification-detail-${detail.id}'),
        title: Text(detail.title),
        content: Text(detail.body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );

    if (!context.mounted ||
        widget.controller.status != NotificationViewStatus.ready) {
      return;
    }

    await widget.controller.markRead(detail.id);
  }
}
