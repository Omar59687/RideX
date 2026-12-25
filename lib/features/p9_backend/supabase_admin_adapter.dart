import 'dart:convert';

import 'package:ridex/features/p9_backend/admin_contract.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class AdminTransport {
  String? get userId;
  String? get sessionId;
  bool get hasValidSession;
  Future<Object?> rpc(String name, [Map<String, dynamic>? params]);
}

final class SupabaseAdminTransport implements AdminTransport {
  SupabaseAdminTransport(this._client);
  final SupabaseClient _client;
  @override
  String? get userId => _client.auth.currentUser?.id;
  @override
  String? get sessionId {
    final token = _client.auth.currentSession?.accessToken;
    if (token == null) return null;
    try {
      final parts = token.split('.');
      final claims = jsonDecode(
              utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))))
          as Map<String, dynamic>;
      return claims['session_id'] as String?;
    } on Object {
      return null;
    }
  }

  @override
  bool get hasValidSession {
    final session = _client.auth.currentSession;
    return session != null && !session.isExpired && sessionId != null;
  }

  @override
  Future<Object?> rpc(String name, [Map<String, dynamic>? params]) =>
      _client.rpc(name, params: params);
}

final class SupabaseAdminAdapter implements AdminBackend {
  SupabaseAdminAdapter(this._transport);
  final AdminTransport _transport;

  @override
  Future<AdminPage<AdminDriverApplication>> listApplications(String adminId,
      {String status = 'pending', int limit = 20, AdminCursor? cursor}) async {
    if (!{'pending', 'approved', 'rejected'}.contains(status) ||
        limit < 1 ||
        limit > 50) {
      throw const AdminAdapterException(AdminFailure.validation);
    }
    return _run(adminId, () async {
      final rows = _rows(
          await _transport.rpc('admin_list_driver_applications_with_details', {
        'requested_status': status,
        'requested_limit': limit,
        'cursor_created_at': cursor?.createdAt.toUtc().toIso8601String(),
        'cursor_driver_id': cursor?.id,
      }));
      final items = rows.map(_application).toList(growable: false);
      return AdminPage(
          items: items,
          limit: limit,
          nextCursor: items.length == limit && items.isNotEmpty
              ? AdminCursor(items.last.createdAt, items.last.driverUserId)
              : null);
    });
  }

  @override
  Future<AdminDriverApplication> getApplication(
          String adminId, String driverId) =>
      _run(
          adminId,
          () async => _application(_row(await _transport.rpc(
              'admin_get_driver_application',
              {'target_driver_user_id': driverId}))));

  @override
  Future<AdminDriverApplication> decideApplication(
      String adminId, String driverId, int expectedVersion, String decision,
      {String? rejectionReason}) {
    if (expectedVersion < 1 ||
        !{'approve', 'reject'}.contains(decision) ||
        (decision == 'reject' && (rejectionReason?.trim().isEmpty ?? true))) {
      throw const AdminAdapterException(AdminFailure.validation);
    }
    return _run(adminId, () async {
      // The command returns a profile row. Re-read the authorized projection
      // in the same session before publishing the decision.
      final session = _requireSession(adminId);
      final written =
          _row(await _transport.rpc('admin_decide_driver_application', {
        'target_driver_user_id': driverId,
        'expected_profile_version': expectedVersion,
        'requested_decision': decision,
        'requested_rejection_reason': rejectionReason?.trim(),
      }));
      _requireSameSession(adminId, session);
      final version = written['version'];
      if (written['user_id'] != driverId ||
          version is! int ||
          version <= expectedVersion) {
        throw const AdminAdapterException(AdminFailure.unavailable);
      }
      final result = _application(_row(await _transport.rpc(
        'admin_get_driver_application',
        {'target_driver_user_id': driverId},
      )));
      if (result.driverUserId != driverId ||
          result.version != version ||
          result.status != (decision == 'approve' ? 'approved' : 'rejected')) {
        throw const AdminAdapterException(AdminFailure.stale);
      }
      return result;
    });
  }

  @override
  Future<AdminPage<AdminTripRecord>> listTrips(String adminId,
      {int limit = 20, AdminCursor? cursor}) async {
    if (limit < 1 || limit > 100) {
      throw const AdminAdapterException(AdminFailure.validation);
    }
    return _run(adminId, () async {
      final rows = _rows(await _transport.rpc('admin_list_trips', {
        'requested_limit': limit,
        'cursor_created_at': cursor?.createdAt.toUtc().toIso8601String(),
        'cursor_trip_id': cursor?.id,
      }));
      final items = rows.map(_trip).toList(growable: false);
      return AdminPage(
          items: items,
          limit: limit,
          nextCursor: items.length == limit && items.isNotEmpty
              ? AdminCursor(items.last.createdAt, items.last.tripId)
              : null);
    });
  }

  @override
  Future<AdminTripRecord> getTrip(String adminId, String tripId) => _run(
      adminId,
      () async => _trip(_row(
          await _transport.rpc('admin_get_trip', {'target_trip_id': tripId}))));

  @override
  Future<List<AdminCashPayment>> listCashPayments(String adminId) => _run(
      adminId,
      () async => _rows(await _transport.rpc('admin_recent_cash_payments'))
          .map(_cash)
          .toList(growable: false));

  Future<T> _run<T>(String adminId, Future<T> Function() operation) async {
    final session = _requireSession(adminId);
    try {
      final result = await operation();
      _requireSameSession(adminId, session);
      return result;
    } on AdminAdapterException {
      rethrow;
    } on Object catch (error) {
      if (!_transport.hasValidSession ||
          _transport.userId != adminId ||
          _transport.sessionId != session ||
          error is AuthException ||
          (error is PostgrestException &&
              const {'PGRST301', 'PGRST302', 'PGRST303', '28000', '28P01'}
                  .contains(error.code))) {
        throw const AdminAdapterException(AdminFailure.expired);
      }
      if (error is PostgrestException) {
        if (error.code == '40001') {
          throw const AdminAdapterException(AdminFailure.stale);
        }
        if (const {'22023', '22P02', '23514'}.contains(error.code)) {
          throw const AdminAdapterException(AdminFailure.validation);
        }
        if (const {'42501', '401', '403'}.contains(error.code)) {
          throw const AdminAdapterException(AdminFailure.unauthorized);
        }
      }
      throw const AdminAdapterException(AdminFailure.unavailable);
    }
  }

  String _requireSession(String id) {
    if (!_transport.hasValidSession ||
        _transport.userId != id ||
        _transport.sessionId == null) {
      throw const AdminAdapterException(AdminFailure.expired);
    }
    return _transport.sessionId!;
  }

  void _requireSameSession(String id, String session) {
    if (!_transport.hasValidSession ||
        _transport.userId != id ||
        _transport.sessionId != session) {
      throw const AdminAdapterException(AdminFailure.expired);
    }
  }

  List<Map<String, dynamic>> _rows(Object? value) => (value as List<dynamic>)
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList(growable: false);
  Map<String, dynamic> _row(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.length == 1 && value.single is Map) {
      return Map<String, dynamic>.from(value.single as Map);
    }
    throw const FormatException('Unexpected Admin response.');
  }

  DateTime? _date(Object? value) =>
      value == null ? null : DateTime.parse(value as String).toUtc();
  AdminDriverApplication _application(Map<String, dynamic> r) {
    final status = r['approval_status'] as String;
    if (!{'pending', 'approved', 'rejected'}.contains(status)) {
      throw const FormatException('Unexpected Driver approval status.');
    }
    final details = r['application_details'];
    if (details != null && details is! Map) {
      throw const FormatException('Unexpected application detail response.');
    }
    return AdminDriverApplication(
        driverUserId: r['driver_user_id'] as String,
        displayName: r['display_name'] as String,
        email: r['email'] as String,
        status: status,
        rejectionReason: r['rejection_reason'] as String?,
        createdAt: _date(r['created_at'])!,
        updatedAt: _date(r['updated_at'])!,
        version: (r['version'] as num).toInt(),
        applicationDetails:
            details == null ? const {} : Map<String, dynamic>.from(details));
  }

  AdminTripRecord _trip(Map<String, dynamic> r) => AdminTripRecord(
      tripId: r['trip_id'] as String,
      riderId: r['rider_id'] as String,
      driverId: r['driver_id'] as String,
      status: r['status'] as String,
      createdAt: _date(r['created_at'])!,
      updatedAt: _date(r['updated_at'])!,
      completedAt: _date(r['completed_at']),
      terminatedAt: _date(r['terminated_at']),
      version: (r['version'] as num).toInt());
  AdminCashPayment _cash(Map<String, dynamic> r) {
    const fields = {
      'payment_id',
      'trip_id',
      'booking_request_id',
      'final_amount_fils',
      'currency',
      'cash_status',
      'version'
    };
    if (r.keys.toSet().difference(fields).isNotEmpty ||
        !fields.containsAll(r.keys)) {
      throw const FormatException('Unexpected Cash payment response fields.');
    }
    if (!{'cashSelected', 'paid', 'cancelled'}.contains(r['cash_status']) ||
        r['currency'] != 'JOD' ||
        (r['final_amount_fils'] as num) < 0 ||
        (r['version'] as num) < 1) {
      throw const FormatException('Invalid canonical Cash payment values.');
    }
    return AdminCashPayment(
        paymentId: r['payment_id'] as String,
        tripId: r['trip_id'] as String?,
        bookingRequestId: r['booking_request_id'] as String,
        finalAmountFils: (r['final_amount_fils'] as num).toInt(),
        currency: r['currency'] as String,
        status: r['cash_status'] as String,
        version: (r['version'] as num).toInt());
  }
}
