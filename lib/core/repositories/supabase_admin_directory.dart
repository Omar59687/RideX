import 'package:ridex/features/admin_directory/admin_directory_contract.dart';
import 'package:ridex/features/p9_backend/admin_contract.dart';
import 'package:ridex/features/p9_backend/supabase_admin_adapter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final class SupabaseAdminDirectory implements AdminDirectoryGateway {
  SupabaseAdminDirectory(this._client, this._current, this._adminId)
      : _admin = SupabaseAdminAdapter(SupabaseAdminTransport(_client));
  final SupabaseClient _client;
  final bool Function() _current;
  final String _adminId;
  final SupabaseAdminAdapter _admin;

  @override
  bool get isCurrent => _current();

  void _check() {
    if (!isCurrent) {
      throw const AdminDirectoryException(AdminDirectoryFailure.expired);
    }
  }

  Future<T> _guard<T>(Future<T> Function() operation) async {
    _check();
    try {
      final value = await operation();
      _check();
      return value;
    } on AdminDirectoryException {
      rethrow;
    } on AdminAdapterException catch (e) {
      _check();
      throw AdminDirectoryException(switch (e.failure) {
        AdminFailure.expired => AdminDirectoryFailure.expired,
        AdminFailure.unauthorized => AdminDirectoryFailure.denied,
        AdminFailure.stale => AdminDirectoryFailure.stale,
        AdminFailure.validation => AdminDirectoryFailure.invalid,
        AdminFailure.unavailable => AdminDirectoryFailure.unavailable,
      });
    } on PostgrestException catch (e) {
      _check();
      throw AdminDirectoryException(switch (e.code) {
        '42501' ||
        '28000' ||
        'PGRST301' ||
        'PGRST302' =>
          AdminDirectoryFailure.denied,
        '40001' => AdminDirectoryFailure.stale,
        '22023' => AdminDirectoryFailure.invalid,
        _ => AdminDirectoryFailure.unavailable,
      });
    } on Object {
      _check();
      throw const AdminDirectoryException(AdminDirectoryFailure.unavailable);
    }
  }

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
  static String _id(Object? value) {
    if (value is! String || !_uuid.hasMatch(value)) {
      throw const FormatException('Invalid ID');
    }
    return value;
  }

  static int _number(Object? value, {int min = 0}) {
    if (value is! int || value < min) {
      throw const FormatException('Invalid number');
    }
    return value;
  }

  static DateTime _date(Object? value) =>
      DateTime.parse(value as String).toUtc();

  @override
  Future<AdminDirectoryPage> readDirectory(
    AdminDirectoryRole role,
    String filter,
    String query, {
    AdminDirectoryCursor? cursor,
  }) =>
      _guard(() async {
        final raw = await _client.rpc(
          'admin_heritage_account_directory',
          params: {
            'requested_role': role.name,
            'requested_filter': filter,
            'requested_query': query.trim(),
            'requested_limit': 20,
            'cursor_created_at': cursor?.createdAt.toUtc().toIso8601String(),
            'cursor_user_id': cursor?.id,
          },
        ).timeout(const Duration(seconds: 12));
        final data = raw as Map<String, dynamic>;
        final rawItems = data['items'] as List;
        if (rawItems.length > 20) throw const FormatException('Oversized page');
        final people = <AdminDirectoryPerson>[];
        final seen = <String>{};
        for (final item in rawItems) {
          final r = item as Map<String, dynamic>;
          final id = _id(r['id']);
          if (!seen.add(id) ||
              r['role'] != role.name ||
              r['blocked'] is! bool) {
            throw const FormatException('Invalid account');
          }
          final approval = r['approval'] as String?;
          final availability = r['availability'] as String?;
          if ((approval != null &&
                  !{'pending', 'approved', 'rejected'}.contains(approval)) ||
              (availability != null &&
                  !{
                    'offline',
                    'available',
                    'reserved',
                    'onTrip',
                  }.contains(availability))) {
            throw const FormatException('Invalid state');
          }
          final v = r['vehicle'] as Map<String, dynamic>?;
          people.add(
            AdminDirectoryPerson(
              id: id,
              name: r['name'] as String,
              email: r['email'] as String,
              role: role,
              blocked: r['blocked'] as bool,
              version: _number(r['version'], min: 1),
              createdAt: _date(r['created_at']),
              completedRides: _number(r['completed_rides']),
              approval: approval,
              availability: availability,
              vehicle: v == null
                  ? null
                  : AdminDirectoryVehicle(
                      v['make'] as String,
                      v['model'] as String,
                      v['year'] as int?,
                      v['color'] as String,
                      v['plate'] as String,
                    ),
            ),
          );
        }
        final counts = (data['counts'] as Map<String, dynamic>).map(
          (key, value) => MapEntry(key, _number(value)),
        );
        final n = data['next_cursor'] as Map<String, dynamic>?;
        final next = n == null
            ? null
            : AdminDirectoryCursor(_date(n['created_at']), _id(n['id']));
        if (next != null &&
            (people.isEmpty ||
                next.id != people.last.id ||
                next.createdAt != people.last.createdAt ||
                (cursor != null &&
                    !(next.createdAt.isBefore(cursor.createdAt) ||
                        (next.createdAt == cursor.createdAt &&
                            next.id.compareTo(cursor.id) < 0))))) {
          throw const FormatException('Invalid cursor');
        }
        return AdminDirectoryPage(
          List.unmodifiable(people),
          Map.unmodifiable(counts),
          next,
        );
      });

  @override
  Future<void> setBlocked(
    AdminDirectoryPerson person,
    bool blocked,
    String reason,
  ) =>
      _guard(() async {
        if (reason.trim().isEmpty || reason.trim().length > 500) {
          throw const AdminDirectoryException(AdminDirectoryFailure.invalid);
        }
        final result = await _client.rpc(
          'admin_heritage_set_account_blocked',
          params: {
            'target_user_id': person.id,
            'expected_version': person.version,
            'requested_blocked': blocked,
            'reason': reason.trim(),
          },
        ).timeout(const Duration(seconds: 12));
        if (result is! Map ||
            result['id'] != person.id ||
            result['blocked'] != blocked ||
            _number(result['version'], min: 1) <= person.version) {
          throw const FormatException('Unconfirmed account update');
        }
      });

  @override
  Future<AdminPage<AdminDriverApplication>> readApplications(
    String status, {
    AdminCursor? cursor,
  }) =>
      _guard(
        () => _admin.listApplications(
          _adminId,
          status: status,
          limit: 20,
          cursor: cursor,
        ),
      );

  @override
  Future<AdminDriverApplication> review(
    AdminDriverApplication application,
    String decision,
    String? reason,
  ) =>
      _guard(
        () => _admin.decideApplication(
          _adminId,
          application.driverUserId,
          application.version,
          decision,
          rejectionReason: reason,
        ),
      );
}
