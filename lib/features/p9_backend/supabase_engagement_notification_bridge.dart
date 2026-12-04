import 'dart:convert';

import 'package:ridex/features/p9_backend/engagement_actor_source.dart';
import 'package:ridex/features/p9_backend/notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_contract.dart';
import 'package:ridex/features/p9_engagement/engagement_notification_pagination.dart';
import 'package:ridex/core/models/ride_role.dart';

/// Optional exact-count capability. Sanad's current UI counts only loaded
/// rows; it must consume this method before showing a total unread badge.
abstract interface class TotalUnreadEngagementNotificationRepository {
  Future<int> totalUnreadCount(EngagementRole role);
}

/// Adapts the persistent, recipient-scoped backend to Sanad's feature API.
/// The role argument is checked against the live database profile and never
/// used as an identity or authorization claim.
final class SupabaseEngagementNotificationBridge
    implements
        PagedEngagementNotificationRepository,
        TotalUnreadEngagementNotificationRepository {
  SupabaseEngagementNotificationBridge({
    required NotificationRepository backend,
    required EngagementActorSource actors,
  })  : _backend = backend,
        _actors = actors;

  static const _pageSizeForLegacyList = 100;
  static const _legacyListPageCap = 10;

  final NotificationRepository _backend;
  final EngagementActorSource _actors;

  @override
  Future<EngagementNotificationPage> listPage({
    required EngagementRole role,
    String? cursor,
    int pageSize = 10,
  }) {
    if (pageSize < 1 || pageSize > 100) {
      throw const EngagementException(EngagementFailure.unavailable);
    }
    final decodedCursor = _decodeCursor(cursor);
    return _run(role, (actor) async {
      final page = await _backend.listNotifications(
        actor.userId,
        limit: pageSize,
        cursor: decodedCursor,
      );
      if (page.items.length > pageSize) _unavailable();
      _validateOrdering(page.items, decodedCursor);

      final next = page.nextCursor;
      if (next == null) {
        return EngagementNotificationPage(
          items: page.items.map((item) => _toEngagement(item, role)).toList(),
          nextCursor: null,
        );
      }
      if (page.items.length != pageSize || page.items.isEmpty) _unavailable();
      final last = page.items.last;
      if (!next.createdAt.isAtSameMomentAs(last.createdAt) ||
          next.id != last.id) {
        _unavailable();
      }
      final opaqueNext = _encodeCursor(next);
      if (opaqueNext == cursor) _unavailable();
      return EngagementNotificationPage(
        items: page.items.map((item) => _toEngagement(item, role)).toList(),
        nextCursor: opaqueNext,
      );
    });
  }

  @override
  Future<List<EngagementNotification>> listNotifications(
    EngagementRole role,
  ) async {
    // Legacy unpaged callers receive a complete list only when it fits within
    // this explicit bound. A larger list fails instead of silently truncating.
    final all = <EngagementNotification>[];
    String? cursor;
    for (var pageNumber = 0; pageNumber < _legacyListPageCap; pageNumber++) {
      final page = await listPage(
        role: role,
        cursor: cursor,
        pageSize: _pageSizeForLegacyList,
      );
      all.addAll(page.items);
      if (!page.hasMore) return List.unmodifiable(all);
      if (page.nextCursor == cursor) _unavailable();
      cursor = page.nextCursor;
    }
    _unavailable();
  }

  @override
  Future<EngagementNotification> getNotification(
    EngagementRole role,
    String id,
  ) =>
      _run(role, (actor) async {
        final notification = await _backend.getNotification(actor.userId, id);
        if (notification.id != id) _unavailable();
        return _toEngagement(notification, role);
      });

  @override
  Future<void> markRead(EngagementRole role, String id) async {
    await _run(role, (actor) async {
      final notification = await _backend.markRead(actor.userId, id);
      if (notification.id != id || !notification.isRead) _unavailable();
    });
  }

  @override
  Future<void> markAllRead(EngagementRole role) async {
    await _run(role, (actor) async {
      await _backend.markAllRead(actor.userId);
    });
  }

  @override
  Future<int> totalUnreadCount(EngagementRole role) =>
      _run(role, (actor) => _backend.unreadCount(actor.userId));

  Future<T> _run<T>(
    EngagementRole requestedRole,
    Future<T> Function(VerifiedEngagementActor actor) operation,
  ) async {
    final actor = await _readAllowedActor(requestedRole);
    try {
      final result = await operation(actor);
      await _verifyUnchanged(actor, requestedRole);
      return result;
    } on EngagementException {
      rethrow;
    } on NotificationAdapterException catch (error) {
      await _verifyAfterFailure(actor, requestedRole);
      throw EngagementException(switch (error.failure) {
        NotificationFailure.expired => EngagementFailure.sessionExpired,
        NotificationFailure.unauthorized => EngagementFailure.unauthorized,
        NotificationFailure.unavailable => EngagementFailure.unavailable,
      });
    } on EngagementActorReadException catch (error) {
      throw _mapActorFailure(error.failure);
    } on Object {
      await _verifyAfterFailure(actor, requestedRole);
      throw const EngagementException(EngagementFailure.unavailable);
    }
  }

  Future<VerifiedEngagementActor> _readAllowedActor(
    EngagementRole requestedRole,
  ) async {
    try {
      final actor = await _actors.readCurrentActor();
      if (!_matches(actor.role, requestedRole)) {
        throw const EngagementException(EngagementFailure.unauthorized);
      }
      return actor;
    } on EngagementException {
      rethrow;
    } on EngagementActorReadException catch (error) {
      throw _mapActorFailure(error.failure);
    } on Object {
      throw const EngagementException(EngagementFailure.unavailable);
    }
  }

  Future<void> _verifyUnchanged(
    VerifiedEngagementActor original,
    EngagementRole requestedRole,
  ) async {
    final current = await _readAllowedActor(requestedRole);
    if (current.userId != original.userId ||
        current.sessionId != original.sessionId ||
        current.role != original.role) {
      throw const EngagementException(EngagementFailure.sessionExpired);
    }
  }

  Future<void> _verifyAfterFailure(
    VerifiedEngagementActor original,
    EngagementRole requestedRole,
  ) async {
    try {
      await _verifyUnchanged(original, requestedRole);
    } on EngagementException catch (error) {
      if (error.failure == EngagementFailure.sessionExpired ||
          error.failure == EngagementFailure.unauthorized) {
        rethrow;
      }
    }
  }

  EngagementException _mapActorFailure(EngagementActorReadFailure failure) =>
      EngagementException(switch (failure) {
        EngagementActorReadFailure.unauthorized =>
          EngagementFailure.unauthorized,
        EngagementActorReadFailure.sessionExpired =>
          EngagementFailure.sessionExpired,
        EngagementActorReadFailure.unavailable => EngagementFailure.unavailable,
      });

  bool _matches(RideRole role, EngagementRole requested) => switch (requested) {
        EngagementRole.rider => role == RideRole.rider,
        EngagementRole.driver => role == RideRole.driver,
      };

  EngagementNotification _toEngagement(
    BackendNotification notification,
    EngagementRole role,
  ) =>
      EngagementNotification(
        id: notification.id,
        role: role,
        title: notification.title,
        body: notification.body,
        createdAt: notification.createdAt,
        isRead: notification.isRead,
      );

  void _validateOrdering(
    List<BackendNotification> items,
    NotificationCursor? cursor,
  ) {
    final seen = <String>{};
    DateTime? previousCreatedAt = cursor?.createdAt;
    String? previousId = cursor?.id;
    for (final item in items) {
      if (!seen.add(item.id)) _unavailable();
      if (previousCreatedAt != null && previousId != null) {
        final sameTime = item.createdAt.isAtSameMomentAs(previousCreatedAt);
        if (item.createdAt.isAfter(previousCreatedAt) ||
            (sameTime && item.id.compareTo(previousId) >= 0)) {
          _unavailable();
        }
      }
      previousCreatedAt = item.createdAt;
      previousId = item.id;
    }
  }

  NotificationCursor? _decodeCursor(String? cursor) {
    if (cursor == null) return null;
    try {
      if (cursor.isEmpty ||
          cursor.length > 512 ||
          !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(cursor)) {
        _unavailable();
      }
      final decoded = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(cursor))),
      );
      if (decoded is! Map<String, dynamic> ||
          decoded.length != 3 ||
          decoded['v'] != 1 ||
          decoded['createdAt'] is! String ||
          decoded['id'] is! String) {
        _unavailable();
      }
      final id = decoded['id'] as String;
      if (!_isUuid(id)) _unavailable();
      final createdAt = DateTime.parse(decoded['createdAt'] as String).toUtc();
      final normalized = _encodeCursor(
        NotificationCursor(createdAt: createdAt, id: id.toLowerCase()),
      );
      if (normalized != cursor) _unavailable();
      return NotificationCursor(createdAt: createdAt, id: id);
    } on EngagementException {
      rethrow;
    } on Object {
      _unavailable();
    }
  }

  String _encodeCursor(NotificationCursor cursor) => base64Url
      .encode(utf8.encode(jsonEncode({
        'v': 1,
        'createdAt': cursor.createdAt.toUtc().toIso8601String(),
        'id': cursor.id.toLowerCase(),
      })))
      .replaceAll('=', '');

  bool _isUuid(String value) => RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
      .hasMatch(value);

  Never _unavailable() =>
      throw const EngagementException(EngagementFailure.unavailable);
}
