import 'dart:async';

import 'package:ridex/features/admin_trip_finance/admin_trip_finance_contract.dart';

const a3TripId = 'd3300000-0000-4000-8000-000000000001';
const a3SecondId = 'd3300000-0000-4000-8000-000000000002';
final a3Date = DateTime.utc(2026, 12, 20, 9);

AdminTripView a3Trip({String id = a3TripId, String status = 'completed'}) =>
    AdminTripView(
      id: id,
      status: status,
      createdAt: a3Date,
      completedAt: a3Date,
      version: 4,
      riderName: 'Rider One',
      driverName: 'Driver One',
      pickup: 'Rainbow Street',
      destination: 'Abdali Mall',
      fareFils: 4250,
      paymentMethod: 'cash',
      cashStatus: 'paid',
    );

class AdminTripFinanceFixture implements AdminTripFinanceGateway {
  @override
  bool isCurrent = true;
  bool denied = false, unavailable = false;
  Completer<AdminTripPage>? pendingTrips;
  Completer<AdminFinanceSnapshot>? pendingFinance;
  final tripReads = <(AdminTripFilter, String, String?)>[];
  final detailReads = <String>[];
  final financeReads = <AdminFinancePeriod>[];

  @override
  Future<AdminTripPage> readTrips(
    AdminTripFilter filter,
    String query, {
    AdminTripCursor? cursor,
  }) async {
    tripReads.add((filter, query, cursor?.id));
    if (denied) {
      throw const AdminTripFinanceException(AdminTripFinanceFailure.denied);
    }
    if (unavailable) {
      throw const AdminTripFinanceException(
        AdminTripFinanceFailure.unavailable,
      );
    }
    if (pendingTrips case final pending?) {
      return pending.future;
    }
    final items = cursor != null
        ? [a3Trip(id: a3SecondId, status: 'inProgress')]
        : [
            if (filter == AdminTripFilter.all ||
                filter == AdminTripFilter.completed)
              if (query.isEmpty ||
                  'rider one'.contains(query.toLowerCase()) ||
                  a3TripId.contains(query))
                a3Trip(),
            if (filter == AdminTripFilter.active && query.isEmpty)
              a3Trip(id: a3SecondId, status: 'inProgress'),
          ];
    return AdminTripPage(
      items,
      const {'total': 3, 'completed': 1, 'active': 1, 'cancelled': 1},
      cursor == null && filter == AdminTripFilter.all && query.isEmpty
          ? AdminTripCursor(a3Date, a3TripId)
          : null,
    );
  }

  @override
  Future<AdminTripView> readTrip(String id) async {
    detailReads.add(id);
    if (denied || !isCurrent) {
      throw const AdminTripFinanceException(AdminTripFinanceFailure.denied);
    }
    return a3Trip(id: id);
  }

  @override
  Future<AdminFinanceSnapshot> readFinance(AdminFinancePeriod period) async {
    financeReads.add(period);
    if (denied) {
      throw const AdminTripFinanceException(AdminTripFinanceFailure.denied);
    }
    if (unavailable) {
      throw const AdminTripFinanceException(
        AdminTripFinanceFailure.unavailable,
      );
    }
    if (pendingFinance case final pending?) {
      return pending.future;
    }
    return snapshot(period);
  }

  AdminFinanceSnapshot snapshot(AdminFinancePeriod period) =>
      AdminFinanceSnapshot(
        period: period,
        totalFils: 6500,
        confirmedFils: 4250,
        unconfirmedFils: 2250,
        unverifiedCount: 0,
        buckets: List.generate(
          period == AdminFinancePeriod.today
              ? 6
              : period == AdminFinancePeriod.week
                  ? 7
                  : 5,
          (i) {
            final start = switch (period) {
              AdminFinancePeriod.today => DateTime.utc(
                2026,
                12,
                19,
                21,
              ).add(Duration(hours: i * 4)),
              AdminFinancePeriod.week => DateTime.utc(
                2026,
                12,
                18,
                21,
              ).add(Duration(days: i)),
              AdminFinancePeriod.month => DateTime.utc(
                2026,
                11,
                30,
                21,
              ).add(Duration(days: i * 7)),
            };
            final amounts = switch (period) {
              AdminFinancePeriod.today => [0, 450, 1800, 4250, 0, 0],
              AdminFinancePeriod.week => [2250, 4250, 0, 0, 0, 0, 0],
              AdminFinancePeriod.month => [0, 0, 6500, 0, 0],
            };
            return AdminFinanceBucket(start, amounts[i]);
          },
        ),
        recent: [AdminCashEntry(a3TripId, a3Date, 4250, 'paid', 'Driver One')],
      );
}
