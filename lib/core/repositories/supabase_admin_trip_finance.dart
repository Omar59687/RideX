import 'package:ridex/features/admin_trip_finance/admin_trip_finance_contract.dart';
import 'package:ridex/features/p9_backend/admin_contract.dart';
import 'package:ridex/features/p9_backend/supabase_admin_adapter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final class SupabaseAdminTripFinance implements AdminTripFinanceGateway {
  SupabaseAdminTripFinance(this._client, this._current)
      : _legacy = SupabaseAdminAdapter(SupabaseAdminTransport(_client));
  final SupabaseClient _client;
  final bool Function() _current;
  final SupabaseAdminAdapter _legacy;
  @override
  bool get isCurrent => _current();

  void _check() {
    if (!isCurrent) {
      throw const AdminTripFinanceException(AdminTripFinanceFailure.expired);
    }
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    _check();
    try {
      final result = await action();
      _check();
      return result;
    } on AdminTripFinanceException {
      rethrow;
    } on AdminAdapterException catch (e) {
      _check();
      throw AdminTripFinanceException(switch (e.failure) {
        AdminFailure.expired => AdminTripFinanceFailure.expired,
        AdminFailure.unauthorized => AdminTripFinanceFailure.denied,
        _ => AdminTripFinanceFailure.unavailable,
      });
    } on PostgrestException catch (e) {
      _check();
      throw AdminTripFinanceException(
        {'42501', '28000', 'PGRST301', 'PGRST302'}.contains(e.code)
            ? AdminTripFinanceFailure.denied
            : AdminTripFinanceFailure.unavailable,
      );
    } on Object {
      _check();
      throw const AdminTripFinanceException(
        AdminTripFinanceFailure.unavailable,
      );
    }
  }

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
  static String _id(Object? v) {
    if (v is! String || !_uuid.hasMatch(v)) {
      throw const FormatException('Invalid ID');
    }
    return v;
  }

  static int _number(Object? v, {int min = 0}) {
    if (v is! int || v < min) {
      throw const FormatException('Invalid number');
    }
    return v;
  }

  static DateTime _date(Object? v) => DateTime.parse(v as String).toUtc();
  static String? _label(Object? v) {
    if (v == null) {
      return null;
    }
    final s = (v as String).trim();
    if (s.isEmpty) {
      return null;
    }
    if (s.length <= 200) {
      return s;
    }
    final truncated = String.fromCharCodes(s.runes.take(200)).trimRight();
    return truncated.isEmpty ? null : truncated;
  }

  static const _statuses = {
    'accepted',
    'driverArriving',
    'driverArrived',
    'inProgress',
    'completed',
    'cancelledByRider',
    'cancelledByDriver',
    'cancelledByAdmin',
    'failed',
  };
  static AdminTripView _trip(Map<String, dynamic> r) {
    final status = r['status'] as String;
    final method = r['payment_method'] as String?;
    final cash = r['cash_status'] as String?;
    if (!_statuses.contains(status) ||
        (method != null && !{'cash', 'card'}.contains(method)) ||
        (cash != null &&
            !{'cashSelected', 'paid', 'cancelled'}.contains(cash)) ||
        (cash != null && method != 'cash') ||
        (r['currency'] != null && r['currency'] != 'JOD')) {
      throw const FormatException('Invalid trip');
    }
    return AdminTripView(
      id: _id(r['id']),
      status: status,
      createdAt: _date(r['created_at']),
      version: _number(r['version'], min: 1),
      completedAt: r['completed_at'] == null ? null : _date(r['completed_at']),
      riderName: _label(r['rider_name']),
      driverName: _label(r['driver_name']),
      pickup: _label(r['pickup']),
      destination: _label(r['destination']),
      fareFils: r['fare_fils'] == null ? null : _number(r['fare_fils']),
      paymentMethod: method,
      cashStatus: cash,
    );
  }

  @override
  Future<AdminTripPage> readTrips(
    AdminTripFilter filter,
    String query, {
    AdminTripCursor? cursor,
  }) =>
      _guard(() async {
        final q = query.trim();
        if (q.length > 100) {
          throw const FormatException('Query too long');
        }
        try {
          final raw = await _client.rpc(
            'admin_heritage_trip_page',
            params: {
              'requested_filter': filter.name,
              'requested_query': q,
              'requested_limit': 20,
              'cursor_created_at': cursor?.createdAt.toUtc().toIso8601String(),
              'cursor_trip_id': cursor?.id,
            },
          ).timeout(const Duration(seconds: 12));
          _check();
          final data = raw as Map<String, dynamic>;
          final rows = data['items'] as List;
          if (rows.length > 20) {
            throw const FormatException('Oversized page');
          }
          final items =
              rows.map((r) => _trip(r as Map<String, dynamic>)).toList();
          if (items.map((r) => r.id).toSet().length != items.length) {
            throw const FormatException('Duplicate trip');
          }
          final counts = (data['today_counts'] as Map<String, dynamic>).map(
            (k, v) => MapEntry(k, _number(v)),
          );
          if (!{
            'total',
            'active',
            'completed',
            'cancelled',
          }.every(counts.containsKey)) {
            throw const FormatException('Invalid counts');
          }
          final n = data['next_cursor'] as Map<String, dynamic>?;
          final next = n == null
              ? null
              : AdminTripCursor(_date(n['created_at']), _id(n['id']));
          if (next != null &&
              (items.isEmpty ||
                  next.id != items.last.id ||
                  next.createdAt != items.last.createdAt ||
                  (cursor != null &&
                      !(next.createdAt.isBefore(cursor.createdAt) ||
                          (next.createdAt == cursor.createdAt &&
                              next.id.compareTo(cursor.id) < 0))))) {
            throw const FormatException('Invalid cursor');
          }
          return AdminTripPage(items, counts, next);
        } on PostgrestException catch (e) {
          if (e.code != 'PGRST202') rethrow;
          _check();
          // The existing API supplies only IDs and status. Counts and labels stay unavailable.
          final page = await _legacy
              .listTrips(
                _client.auth.currentUser!.id,
                cursor: cursor == null
                    ? null
                    : AdminCursor(cursor.createdAt, cursor.id),
              )
              .timeout(const Duration(seconds: 12));
          _check();
          final items = page.items
              .map(
                (r) => AdminTripView(
                  id: r.tripId,
                  status: r.status,
                  createdAt: r.createdAt,
                  completedAt: r.completedAt,
                  version: r.version,
                ),
              )
              .where(
                (r) =>
                    (q.isEmpty ||
                        r.id.toLowerCase().contains(q.toLowerCase())) &&
                    switch (filter) {
                      AdminTripFilter.all => true,
                      AdminTripFilter.active => {
                          'accepted',
                          'driverArriving',
                          'driverArrived',
                          'inProgress',
                        }.contains(r.status),
                      AdminTripFilter.completed => r.status == 'completed',
                      AdminTripFilter.cancelled =>
                        r.status.startsWith('cancelled'),
                    },
              )
              .toList();
          final n = page.nextCursor;
          return AdminTripPage(
            items,
            null,
            n == null ? null : AdminTripCursor(n.createdAt, n.id),
          );
        }
      });

  @override
  Future<AdminTripView> readTrip(String id) => _guard(() async {
        _id(id);
        try {
          final raw = await _client.rpc('admin_heritage_trip_detail', params: {
            'target_trip_id': id
          }).timeout(const Duration(seconds: 12));
          _check();
          final result = _trip(raw as Map<String, dynamic>);
          if (result.id != id) {
            throw const FormatException('Wrong trip');
          }
          return result;
        } on PostgrestException catch (e) {
          if (e.code != 'PGRST202') rethrow;
          _check();
          final r = await _legacy
              .getTrip(_client.auth.currentUser!.id, id)
              .timeout(const Duration(seconds: 12));
          _check();
          if (r.tripId != id) {
            throw const FormatException('Wrong trip');
          }
          return AdminTripView(
            id: r.tripId,
            status: r.status,
            createdAt: r.createdAt,
            completedAt: r.completedAt,
            version: r.version,
          );
        }
      });

  @override
  Future<AdminFinanceSnapshot> readFinance(AdminFinancePeriod period) =>
      _guard(() async {
        final raw = await _client.rpc(
          'admin_heritage_cash_summary',
          params: {'requested_period': period.name},
        ).timeout(const Duration(seconds: 12));
        _check();
        final data = raw as Map<String, dynamic>;
        if (data['period'] != period.name || data['currency'] != 'JOD') {
          throw const FormatException('Invalid summary');
        }
        final buckets = (data['buckets'] as List).map((v) {
          final r = v as Map<String, dynamic>;
          return AdminFinanceBucket(
            _date(r['start_at']),
            _number(r['amount_fils']),
          );
        }).toList();
        final recent = (data['recent'] as List).map((v) {
          final r = v as Map<String, dynamic>;
          final status = r['status'] as String;
          if (!{'paid', 'cashSelected', 'unverified'}.contains(status)) {
            throw const FormatException('Invalid Cash state');
          }
          return AdminCashEntry(
            _id(r['trip_id']),
            _date(r['completed_at']),
            _number(r['amount_fils']),
            status,
            _label(r['driver_name']),
          );
        }).toList();
        if (buckets.isEmpty || buckets.length > 31 || recent.length > 10) {
          throw const FormatException('Invalid summary size');
        }
        return AdminFinanceSnapshot(
          period: period,
          totalFils: _number(data['total_fils']),
          confirmedFils: _number(data['confirmed_fils']),
          unconfirmedFils: _number(data['unconfirmed_fils']),
          unverifiedCount: _number(data['unverified_count']),
          buckets: buckets,
          recent: recent,
        );
      });
}
