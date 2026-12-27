import 'package:ridex/features/admin_console/admin_console_contract.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// All calls are bound to the captured, trusted Admin session. The database
/// independently enforces RLS and checks the actor for each command.
final class SupabaseAdminConsole implements AdminConsoleGateway {
  SupabaseAdminConsole(this._client, this._current, this._adminId);
  final SupabaseClient _client;
  final bool Function() _current;
  final String _adminId;
  static const _timeout = Duration(seconds: 12);
  static const _fields =
      'id,requester_user_id,category_code,subject,message,priority,trip_id,payment_id,status,created_at,updated_at,resolved_at,version,assigned_admin_id,resolution_summary';
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  @override
  bool get isCurrent => _current();

  void _check() {
    if (!isCurrent) {
      throw const AdminConsoleException(AdminConsoleFailure.expired);
    }
  }

  Future<T> _guard<T>(Future<T> Function() operation) async {
    _check();
    try {
      final result = await operation();
      _check();
      return result;
    } on AdminConsoleException {
      rethrow;
    } on PostgrestException catch (e) {
      _check();
      final failure = switch (e.code) {
        '42501' || '401' || '403' => AdminConsoleFailure.denied,
        '28000' ||
        'PGRST301' ||
        'PGRST302' ||
        'PGRST303' => AdminConsoleFailure.expired,
        '40001' || '55000' => AdminConsoleFailure.conflict,
        '22023' || '22P02' => AdminConsoleFailure.invalid,
        _ => AdminConsoleFailure.unavailable,
      };
      throw AdminConsoleException(failure);
    } on Object {
      _check();
      throw const AdminConsoleException(AdminConsoleFailure.unavailable);
    }
  }

  static String _id(Object? v) {
    if (v is! String || !_uuid.hasMatch(v)) {
      throw const FormatException('Invalid identifier');
    }
    return v;
  }

  static String? _optionalId(Object? v) => v == null ? null : _id(v);
  static int _count(Object? v, {int min = 0}) {
    if (v is! int || v < min) {
      throw const FormatException('Invalid count');
    }
    return v;
  }

  static DateTime _date(Object? v) => DateTime.parse(v as String).toUtc();

  static AdminSupportItem _support(Map<String, dynamic> r) {
    final status = HelpRequestStatus.values.byName(r['status'] as String);
    final assigned = _optionalId(r['assigned_admin_id']);
    final resolution = r['resolution_summary'] as String?;
    if ((status == HelpRequestStatus.open) != (assigned == null) ||
        (status == HelpRequestStatus.resolved) != (r['resolved_at'] != null) ||
        (status == HelpRequestStatus.resolved) != (resolution != null)) {
      throw const FormatException('Invalid request state');
    }
    return AdminSupportItem(
      request: BackendHelpRequest(
        id: _id(r['id']),
        requesterUserId: _id(r['requester_user_id']),
        category: HelpRequestCategory.values.byName(
          r['category_code'] as String,
        ),
        subject: r['subject'] as String,
        message: r['message'] as String,
        priority: HelpRequestPriority.values.byName(r['priority'] as String),
        tripId: _optionalId(r['trip_id']),
        paymentId: _optionalId(r['payment_id']),
        status: status,
        createdAt: _date(r['created_at']),
        updatedAt: _date(r['updated_at']),
        resolvedAt: r['resolved_at'] == null ? null : _date(r['resolved_at']),
        version: _count(r['version'], min: 1),
      ),
      assignedAdminId: assigned,
      resolution: resolution,
    );
  }

  @override
  Future<AdminSupportPage> supportPage(
    AdminSupportFilter filter,
    String query, {
    HelpRequestCursor? cursor,
  }) => _guard(() async {
    final q = query.trim();
    if (q.length > 100) {
      throw const AdminConsoleException(AdminConsoleFailure.invalid);
    }
    var request = _client.from('help_requests').select(_fields);
    if (filter != AdminSupportFilter.all) {
      request = request.eq('status', filter.name);
    }
    if (q.isNotEmpty) {
      if (_uuid.hasMatch(q)) {
        request = request.eq('id', q);
      } else {
        final escaped = q
            .replaceAll(r'\', r'\\')
            .replaceAll('%', r'\%')
            .replaceAll('_', r'\_');
        request = request.ilike('subject', '%$escaped%');
      }
    }
    if (cursor != null) {
      final id = _id(cursor.id);
      final at = cursor.createdAt.toUtc().toIso8601String();
      request = request.or(
        'created_at.lt.$at,and(created_at.eq.$at,id.lt.$id)',
      );
    }
    final rows = await request
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(21)
        .timeout(_timeout);
    _check();
    final items = rows.take(20).map(_support).toList(growable: false);
    if (rows.length > 21 ||
        items.map((e) => e.request.id).toSet().length != items.length ||
        items.any(
          (e) =>
              filter != AdminSupportFilter.all &&
              e.request.status.name != filter.name,
        )) {
      throw const FormatException('Invalid request page');
    }
    if (cursor != null && items.isNotEmpty) {
      final first = items.first.request;
      if (first.createdAt.isAfter(cursor.createdAt) ||
          (first.createdAt == cursor.createdAt &&
              first.id.compareTo(cursor.id) >= 0)) {
        throw const FormatException('Invalid request cursor');
      }
    }
    final last = items.isEmpty ? null : items.last.request;
    return AdminSupportPage(
      items,
      rows.length > 20 && last != null
          ? HelpRequestCursor(createdAt: last.createdAt, id: last.id)
          : null,
    );
  });

  @override
  Future<AdminSupportItem> supportDetail(String id) => _guard(() async {
    _id(id);
    final rows = await _client
        .from('help_requests')
        .select(_fields)
        .eq('id', id)
        .limit(1)
        .timeout(_timeout);
    _check();
    if (rows.length != 1 || rows.single['id'] != id) {
      throw const AdminConsoleException(AdminConsoleFailure.unavailable);
    }
    return _support(rows.single);
  });

  @override
  Future<AdminSupportItem> assign(String id, int version) => _guard(() async {
    _id(id);
    _count(version, min: 1);
    await _client
        .rpc(
          'admin_assign_help_request',
          params: {
            'target_help_request_id': id,
            'expected_version': version,
            'target_admin_id': _adminId,
          },
        )
        .timeout(_timeout);
    _check();
    final result = await supportDetail(id);
    if (result.request.status != HelpRequestStatus.assigned ||
        result.assignedAdminId != _adminId ||
        result.request.version <= version) {
      throw const AdminConsoleException(AdminConsoleFailure.conflict);
    }
    return result;
  });

  @override
  Future<AdminSupportItem> resolve(String id, int version, String summary) =>
      _guard(() async {
        _id(id);
        _count(version, min: 1);
        final value = summary.trim();
        if (value.isEmpty ||
            value.length > 1000 ||
            RegExp(
              r'[0-9]{13,19}',
            ).hasMatch(value.replaceAll(RegExp(r'[^0-9]'), '')) ||
            RegExp(
              r'(cvv|cvc|security\s*code)\D{0,20}[0-9]{3,4}',
              caseSensitive: false,
            ).hasMatch(value)) {
          throw const AdminConsoleException(AdminConsoleFailure.invalid);
        }
        await _client
            .rpc(
              'admin_resolve_help_request',
              params: {
                'target_help_request_id': id,
                'expected_version': version,
                'requested_resolution_summary': value,
              },
            )
            .timeout(_timeout);
        _check();
        final result = await supportDetail(id);
        if (result.request.status != HelpRequestStatus.resolved ||
            result.request.version <= version) {
          throw const AdminConsoleException(AdminConsoleFailure.conflict);
        }
        return result;
      });

  Future<Object?> _optionalRpc(String name, Map<String, dynamic> params) async {
    try {
      final raw = await _client.rpc(name, params: params).timeout(_timeout);
      _check();
      return raw;
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202') return null;
      rethrow;
    }
  }

  @override
  Future<AdminSupportCounts?> supportCounts() => _guard(() async {
    final raw = await _optionalRpc('admin_heritage_support_counts', {});
    if (raw == null) return null;
    final r = raw as Map<String, dynamic>;
    return AdminSupportCounts(
      _count(r['open']),
      _count(r['assigned']),
      _count(r['resolved_today']),
      _count(r['priority']),
    );
  });

  @override
  Future<AdminReport?> report(AdminReportPeriod period) => _guard(() async {
    final raw = await _optionalRpc('admin_heritage_report', {
      'requested_period': period.name,
    });
    if (raw == null) return null;
    final r = raw as Map<String, dynamic>;
    if (r['period'] != period.name) throw const FormatException('Wrong period');
    final buckets = (r['buckets'] as List)
        .map((b) {
          final row = b as Map<String, dynamic>;
          return AdminReportBucket(
            _date(row['start_at']),
            _count(row['created']),
          );
        })
        .toList(growable: false);
    if (buckets.isEmpty || buckets.length > 31) {
      throw const FormatException('Invalid report buckets');
    }
    return AdminReport(
      period: period,
      start: _date(r['start_at']),
      observedAt: _date(r['observed_at']),
      newRiders: _count(r['new_riders']),
      newDrivers: _count(r['new_drivers']),
      completed: _count(r['completed']),
      cancelled: _count(r['cancelled']),
      failed: _count(r['failed']),
      buckets: buckets,
    );
  });

  @override
  Future<AdminAuditPage?> audit({DateTime? cursorAt, String? cursorId}) =>
      _guard(() async {
        if ((cursorAt == null) != (cursorId == null)) {
          throw const FormatException('Invalid cursor');
        }
        if (cursorId != null) _id(cursorId);
        final raw = await _optionalRpc('admin_heritage_audit_page', {
          'cursor_at': cursorAt?.toUtc().toIso8601String(),
          'cursor_id': cursorId,
        });
        if (raw == null) return null;
        final r = raw as Map<String, dynamic>;
        final items = (r['items'] as List)
            .map((v) {
              final row = v as Map<String, dynamic>;
              final action = row['action'] as String;
              if (action.isEmpty || action.length > 128) {
                throw const FormatException('Invalid action');
              }
              return AdminAuditItem(
                _id(row['id']),
                _date(row['occurred_at']),
                action,
                _optionalId(row['actor_id']),
                _optionalId(row['target_id']),
              );
            })
            .toList(growable: false);
        if (items.length > 20) {
          throw const FormatException('Invalid audit page');
        }
        final next = r['next'] as Map<String, dynamic>?;
        final at = next == null ? null : _date(next['occurred_at']);
        final id = next == null ? null : _id(next['id']);
        if (next != null &&
            (items.isEmpty || items.last.id != id || items.last.at != at)) {
          throw const FormatException('Invalid audit cursor');
        }
        return AdminAuditPage(items, at, id);
      });

  @override
  Future<String> updateName(String previous, String next) => _guard(() async {
    final value = next.trim();
    if (value.length < 2 || value.length > 80) {
      throw const AdminConsoleException(AdminConsoleFailure.invalid);
    }
    final row = await _client
        .from('users')
        .update({'display_name': value})
        .eq('id', _adminId)
        .eq('display_name', previous)
        .select('id,role,display_name,is_blocked')
        .maybeSingle()
        .timeout(_timeout);
    _check();
    if (row == null ||
        row['id'] != _adminId ||
        row['role'] != 'admin' ||
        row['is_blocked'] != false ||
        row['display_name'] != value) {
      throw const AdminConsoleException(AdminConsoleFailure.conflict);
    }
    return value;
  });
}
