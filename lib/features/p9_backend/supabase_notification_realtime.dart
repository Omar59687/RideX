import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Foreground Realtime change signal abstraction for notifications.
///
/// Signals never replace the authoritative RPCs (`user_list_notifications`,
/// `user_unread_notification_count`, `user_mark_notification_read`,
/// `user_mark_all_notifications_read`); they notify the controller to refresh
/// safely from those RPCs.
///
/// Scope: Foreground Supabase Realtime only (NOT background OS push / FCM / APNs).
abstract interface class NotificationRealtimeSubscription {
  bool get isActive;

  void start(void Function() onNotificationChanged);

  void dispose();
}

/// Secure foreground Supabase Realtime subscription for `public.notifications`.
///
/// Security & reliability guarantees:
/// - Scoped strictly to [userId] via server-side filter
///   (`recipient_user_id=eq.$userId`), Supabase RLS
///   (`notifications_recipient_or_admin_select`), and a client-side payload
///   owner check before triggering any refresh.
/// - Idempotent [start]: never opens duplicate channels.
/// - Debounces bursty events to avoid redundant RPC storms.
/// - Recovers from connectivity drops (`channelError` / `timedOut`) with
///   bounded exponential backoff and triggers an authoritative refresh upon
///   re-subscribing.
/// - Disposes cleanly on sign-out and account switching.
final class SupabaseNotificationRealtimeSubscription
    implements NotificationRealtimeSubscription {
  SupabaseNotificationRealtimeSubscription({
    required SupabaseClient client,
    required String userId,
    Duration debounce = const Duration(milliseconds: 250),
  })  : _client = client,
        _userId = userId,
        _debounce = debounce;

  final SupabaseClient _client;
  final String _userId;
  final Duration _debounce;

  RealtimeChannel? _channel;
  void Function()? _onChanged;
  Timer? _debounceTimer;
  Timer? _reconnectTimer;
  bool _disposed = false;
  bool _hadDisconnect = false;
  int _reconnectAttempt = 0;

  @override
  bool get isActive => !_disposed && _channel != null;

  @override
  void start(void Function() onNotificationChanged) {
    if (_disposed || _channel != null) return;
    _onChanged = onNotificationChanged;
    _openChannel();
  }

  void _openChannel() {
    if (_disposed) return;

    // Never subscribe if the active Supabase user no longer matches [userId].
    final currentUserId = _client.auth.currentUser?.id;
    final currentSession = _client.auth.currentSession;
    if (currentUserId != _userId ||
        currentSession == null ||
        currentSession.isExpired) {
      return;
    }

    final channel = _client.channel('notifications:$_userId');
    _channel = channel;

    void handlePayload(PostgresChangePayload payload) {
      if (_disposed) return;
      final recipientId = (payload.newRecord['recipient_user_id'] ??
          payload.oldRecord['recipient_user_id']) as String?;
      // Defense-in-depth: ignore any payload not addressed to this user.
      if (recipientId != null && recipientId != _userId) return;
      _scheduleRefresh();
    }

    channel
      ..onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'notifications',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'recipient_user_id',
          value: _userId,
        ),
        callback: handlePayload,
      )
      ..onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'notifications',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'recipient_user_id',
          value: _userId,
        ),
        callback: handlePayload,
      )
      ..subscribe((status, [error]) {
        if (_disposed) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          final recovering = _hadDisconnect;
          _hadDisconnect = false;
          _reconnectAttempt = 0;
          if (recovering) {
            _scheduleRefresh();
          }
        } else if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut ||
            status == RealtimeSubscribeStatus.closed) {
          _hadDisconnect = true;
          _scheduleReconnect();
        }
      });
  }

  void _scheduleRefresh() {
    if (_disposed) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounce, () {
      if (!_disposed) {
        _onChanged?.call();
      }
    });
  }

  void _scheduleReconnect() {
    if (_disposed || _reconnectTimer?.isActive == true) return;
    final delaySeconds = switch (_reconnectAttempt) {
      0 => 2,
      1 => 4,
      2 => 8,
      _ => 15,
    };
    _reconnectAttempt++;
    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      if (_disposed) return;
      final old = _channel;
      _channel = null;
      if (old != null) {
        unawaited(_client.removeChannel(old));
      }
      _openChannel();
    });
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _onChanged = null;
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      unawaited(_client.removeChannel(ch));
    }
  }
}
