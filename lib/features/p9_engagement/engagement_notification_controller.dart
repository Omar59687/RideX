import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ridex/features/p9_backend/supabase_notification_realtime.dart';

import 'engagement_notification_contract.dart';
import 'engagement_notification_pagination.dart';

enum NotificationViewStatus {
  initial,
  loading,
  ready,
  error,
  unauthorized,
  sessionExpired,
}

class EngagementNotificationController extends ChangeNotifier {
  EngagementNotificationController({
    required EngagementNotificationRepository repository,
    required EngagementRole role,
    Future<int> Function(EngagementRole role)? totalUnreadCountLoader,
    NotificationRealtimeSubscription? realtimeSubscription,
  })  : _repository = repository,
        _role = role,
        _totalUnreadCountLoader = totalUnreadCountLoader,
        _realtimeSubscription = realtimeSubscription;

  final EngagementNotificationRepository _repository;
  final EngagementRole _role;
  final Future<int> Function(EngagementRole role)? _totalUnreadCountLoader;
  final NotificationRealtimeSubscription? _realtimeSubscription;

  bool _pendingSilentRefresh = false;

  bool get isRealtimeActive => _realtimeSubscription?.isActive ?? false;

  /// Starts foreground Realtime listening (idempotent). Incoming signals
  /// always trigger [refreshSilent], keeping RPCs authoritative.
  void startRealtime() {
    if (_disposed) return;
    _realtimeSubscription?.start(() {
      unawaited(refreshSilent());
    });
  }

  int? totalUnreadCount;

  bool get hasExactUnreadCount => totalUnreadCount != null;

  NotificationViewStatus status = NotificationViewStatus.initial;
  List<EngagementNotification> notifications = const [];
  EngagementFailure? failure;

  String? nextCursor;
  bool isLoadingMore = false;
  bool loadMoreFailed = false;

  bool _disposed = false;
  bool _busy = false;
  int _generation = 0;

  EngagementRole get role => _role;

  int get unreadCount =>
      notifications.where((notification) => !notification.isRead).length;

  bool get isBusy => _busy;

  bool get hasMore => nextCursor != null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  void _handleFailure(EngagementFailure error) {
    failure = error;

    if (error == EngagementFailure.sessionExpired ||
        error == EngagementFailure.unauthorized) {
      notifications = const [];
      nextCursor = null;
      status = error == EngagementFailure.unauthorized
          ? NotificationViewStatus.unauthorized
          : NotificationViewStatus.sessionExpired;
    }
  }

  Future<void> load() async {
    if (_disposed || _busy) return;

    final generation = ++_generation;
    _busy = true;
    status = NotificationViewStatus.loading;
    totalUnreadCount = null;
    failure = null;
    loadMoreFailed = false;
    nextCursor = null;
    notifications = const [];
    _notify();

    try {
      if (_repository is PagedEngagementNotificationRepository) {
        final page = await _repository.listPage(role: _role, pageSize: 10);

        if (!_isCurrent(generation)) return;

        notifications = List.unmodifiable(page.items);
        nextCursor = page.nextCursor;
      } else {
        final result = await _repository.listNotifications(_role);

        if (!_isCurrent(generation)) return;

        notifications = List.unmodifiable(result);
      }

      // Fetch the exact unread count for all pages.
      // Never present the loaded-page count as an exact total.
      if (_totalUnreadCountLoader != null) {
        final count = await _totalUnreadCountLoader(_role);

        if (!_isCurrent(generation)) return;

        if (count < 0) {
          throw const EngagementException(
            EngagementFailure.unavailable,
          );
        }

        totalUnreadCount = count;
      }

      status = NotificationViewStatus.ready;
      startRealtime();
    } on EngagementException catch (error) {
      if (!_isCurrent(generation)) return;

      _handleFailure(error.failure);

      if (status != NotificationViewStatus.sessionExpired &&
          status != NotificationViewStatus.unauthorized) {
        status = NotificationViewStatus.error;
      }
    } catch (_) {
      if (!_isCurrent(generation)) return;

      failure = EngagementFailure.unavailable;
      status = NotificationViewStatus.error;
    } finally {
      if (_isCurrent(generation)) {
        _busy = false;
        _notify();
        if (_pendingSilentRefresh) {
          _pendingSilentRefresh = false;
          unawaited(refreshSilent());
        }
      }
    }
  }

  /// Authoritative background refresh triggered by foreground Realtime events
  /// or connectivity recovery. Re-reads from the RPCs, merges without
  /// duplicates, and updates [totalUnreadCount] without flickering the UI.
  Future<void> refreshSilent() async {
    if (_disposed) return;
    if (_busy) {
      _pendingSilentRefresh = true;
      return;
    }

    final generation = ++_generation;
    _busy = true;

    try {
      final List<EngagementNotification> freshPage;
      String? refreshedCursor = nextCursor;

      if (_repository is PagedEngagementNotificationRepository) {
        final page = await _repository.listPage(role: _role, pageSize: 10);
        if (!_isCurrent(generation)) return;
        freshPage = page.items;
        if (notifications.length <= page.items.length) {
          refreshedCursor = page.nextCursor;
        }
      } else {
        freshPage = await _repository.listNotifications(_role);
        if (!_isCurrent(generation)) return;
      }

      final freshIds = freshPage.map((e) => e.id).toSet();
      final preservedTail = notifications
          .where((existing) => !freshIds.contains(existing.id))
          .toList(growable: false);
      notifications = List.unmodifiable([...freshPage, ...preservedTail]);
      nextCursor = refreshedCursor;

      if (_totalUnreadCountLoader != null) {
        final count = await _totalUnreadCountLoader(_role);
        if (!_isCurrent(generation)) return;
        if (count >= 0) {
          totalUnreadCount = count;
        }
      }

      failure = null;
      status = NotificationViewStatus.ready;
    } on EngagementException catch (error) {
      if (!_isCurrent(generation)) return;
      if (error.failure == EngagementFailure.sessionExpired ||
          error.failure == EngagementFailure.unauthorized) {
        _handleFailure(error.failure);
      }
    } catch (_) {
      // Preserve last known ready state on transient silent-refresh errors.
    } finally {
      if (_isCurrent(generation)) {
        _busy = false;
        _notify();
        if (_pendingSilentRefresh) {
          _pendingSilentRefresh = false;
          unawaited(refreshSilent());
        }
      }
    }
  }

  Future<void> retry() => load();

  Future<void> loadMore() async {
    if (_disposed ||
        _busy ||
        status != NotificationViewStatus.ready ||
        !hasMore ||
        _repository is! PagedEngagementNotificationRepository) {
      return;
    }

    final generation = ++_generation;
    final cursor = nextCursor;

    _busy = true;
    isLoadingMore = true;
    loadMoreFailed = false;
    failure = null;
    _notify();

    try {
      final page = await _repository.listPage(
        role: _role,
        cursor: cursor,
        pageSize: 10,
      );

      if (!_isCurrent(generation)) return;

      final existingIds = notifications.map((item) => item.id).toSet();

      final newItems = page.items.where((item) => existingIds.add(item.id));

      notifications = List.unmodifiable([...notifications, ...newItems]);

      // A backend must advance its cursor. Never loop indefinitely.
      if (page.nextCursor == cursor) {
        nextCursor = null;
        failure = EngagementFailure.unavailable;
        loadMoreFailed = true;
      } else {
        nextCursor = page.nextCursor;
      }
    } on EngagementException catch (error) {
      if (!_isCurrent(generation)) return;

      _handleFailure(error.failure);

      if (status == NotificationViewStatus.ready) {
        loadMoreFailed = true;
      }
    } catch (_) {
      if (!_isCurrent(generation)) return;

      failure = EngagementFailure.unavailable;
      loadMoreFailed = true;
    } finally {
      if (_isCurrent(generation)) {
        isLoadingMore = false;
        _busy = false;
        _notify();
      }
    }
  }

  Future<void> markRead(String id) async {
    if (_disposed || _busy || status != NotificationViewStatus.ready) {
      return;
    }

    final index = notifications.indexWhere((item) => item.id == id);

    if (index == -1) return;

    final generation = ++_generation;
    _busy = true;
    _notify();

    try {
      await _repository.markRead(_role, id);
      if (!_isCurrent(generation)) return;

      final updated = [...notifications];
      updated[index] = updated[index].copyWith(isRead: true);

      notifications = List.unmodifiable(updated);
      // Refresh the server-wide count after the persisted mutation.
      // Do not show the previous count as though it were still exact.
      totalUnreadCount = null;
      if (_totalUnreadCountLoader != null) {
        final count = await _totalUnreadCountLoader(_role);
        if (!_isCurrent(generation)) return;
        if (count < 0) {
          throw const EngagementException(EngagementFailure.unavailable);
        }
        totalUnreadCount = count;
      }
      failure = null;
    } on EngagementException catch (error) {
      if (!_isCurrent(generation)) return;
      _handleFailure(error.failure);
    } catch (_) {
      if (!_isCurrent(generation)) return;
      failure = EngagementFailure.unavailable;
    } finally {
      if (_isCurrent(generation)) {
        _busy = false;
        _notify();
      }
    }
  }

  Future<void> markAllRead() async {
    if (_disposed || _busy || status != NotificationViewStatus.ready) {
      return;
    }

    final generation = ++_generation;
    _busy = true;
    _notify();

    try {
      await _repository.markAllRead(_role);
      if (!_isCurrent(generation)) return;

      notifications = List.unmodifiable(
        notifications.map((item) => item.copyWith(isRead: true)),
      );
      // Refresh the server-wide count after the persisted mutation.
      // Do not show the previous count as though it were still exact.
      totalUnreadCount = null;
      if (_totalUnreadCountLoader != null) {
        final count = await _totalUnreadCountLoader(_role);
        if (!_isCurrent(generation)) return;
        if (count < 0) {
          throw const EngagementException(EngagementFailure.unavailable);
        }
        totalUnreadCount = count;
      }
      failure = null;
    } on EngagementException catch (error) {
      if (!_isCurrent(generation)) return;
      _handleFailure(error.failure);
    } catch (_) {
      if (!_isCurrent(generation)) return;
      failure = EngagementFailure.unavailable;
    } finally {
      if (_isCurrent(generation)) {
        _busy = false;
        _notify();
      }
    }
  }

  Future<EngagementNotification?> fetchDetail(String id) async {
    if (_disposed ||
        _busy ||
        status != NotificationViewStatus.ready ||
        !notifications.any((item) => item.id == id)) {
      return null;
    }

    final generation = ++_generation;
    _busy = true;
    failure = null;
    _notify();

    try {
      final detail = await _repository.getNotification(_role, id);

      if (!_isCurrent(generation)) return null;

      return detail;
    } on EngagementException catch (error) {
      if (!_isCurrent(generation)) return null;

      _handleFailure(error.failure);
      return null;
    } catch (_) {
      if (!_isCurrent(generation)) return null;

      failure = EngagementFailure.unavailable;
      return null;
    } finally {
      if (_isCurrent(generation)) {
        _busy = false;
        _notify();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    _realtimeSubscription?.dispose();
    super.dispose();
  }
}
