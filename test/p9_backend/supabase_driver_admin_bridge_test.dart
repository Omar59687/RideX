import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/cash_payment.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/p9_backend/admin_contract.dart';
import 'package:ridex/features/p9_backend/supabase_driver_admin_bridge.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_contract.dart'
    as feature;
import 'package:supabase_flutter/supabase_flutter.dart';

const adminId = '3b000000-0000-4000-8000-000000000001';
const driverId = '3b000000-0000-4000-8000-000000000002';
const tripId = '3b000000-0000-4000-8000-000000000003';
final at = DateTime.utc(2026, 12, 4, 11);

void main() {
  late SupabaseClient client;
  late _Admin admin;
  late SessionState state;
  late _History history;
  late SupabaseDriverAdminBridge bridge;

  Future<void> prepare({required RideRole role, required String id}) async {
    client = SupabaseClient('https://ridex.invalid', 'test-anon-key');
    await client.auth.setInitialSession(jsonEncode({
      'access_token': _token('session-$id'),
      'token_type': 'bearer',
      'expires_at':
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
              1000,
      'user': {'id': id, 'aud': 'authenticated'},
    }));
    state = SessionState.fromUser(AppUser(
      id: id,
      name: role == RideRole.admin ? 'Admin' : 'Driver',
      email: '${role.name}@example.test',
      role: role,
      driverApprovalStatus:
          role == RideRole.driver ? DriverApprovalStatus.approved : null,
    ));
    admin = _Admin();
    history = _History();
    bridge = SupabaseDriverAdminBridge(
      client: client,
      admin: admin,
      readSession: () => state,
      driverHistory: () => history,
    );
  }

  tearDown(() async {
    await client.dispose();
  });

  test('Admin cursor page and versioned decision map to real contracts',
      () async {
    await prepare(role: RideRole.admin, id: adminId);
    admin.applications = [
      AdminDriverApplication(
        driverUserId: driverId,
        displayName: 'Candidate',
        email: 'candidate@example.test',
        status: 'pending',
        rejectionReason: null,
        createdAt: at,
        updatedAt: at,
        version: 2,
      ),
    ];
    final pageResult = await bridge.readApplications(
      adminId,
      status: DriverApprovalStatus.pending,
      limit: 10,
    );
    final page = (pageResult as feature.DriverAdminSuccess<
            feature.DriverAdminPage<feature.DriverApplicationView>>)
        .value;
    expect(page.items.single.driver.id, driverId);
    expect(page.items.single.version, 2);
    expect(admin.lastStatus, 'pending');

    admin.decision = AdminDriverApplication(
      driverUserId: driverId,
      displayName: 'Candidate',
      email: 'candidate@example.test',
      status: 'rejected',
      rejectionReason: 'Incomplete documents',
      createdAt: at,
      updatedAt: at.add(const Duration(minutes: 1)),
      version: 3,
    );
    final decision = await bridge.reviewApplication(
      adminId,
      driverId,
      2,
      DriverApprovalStatus.rejected,
      rejectionReason: 'Incomplete documents',
    );
    final review =
        (decision as feature.DriverAdminSuccess<feature.DriverApplicationView>)
            .value;
    expect(review.status, DriverApprovalStatus.rejected);
    expect(admin.expectedVersion, 2);
    expect(admin.decisionValue, 'reject');
    expect(admin.rejectionReason, 'Incomplete documents');
  });

  test('Admin Trip and Cash mappings retain canonical fields', () async {
    await prepare(role: RideRole.admin, id: adminId);
    admin.trips = [
      AdminTripRecord(
        tripId: tripId,
        riderId: '3b000000-0000-4000-8000-000000000004',
        driverId: driverId,
        status: 'completed',
        createdAt: at,
        updatedAt: at,
        completedAt: at,
        terminatedAt: null,
        version: 4,
      ),
    ];
    final result = await bridge.readTrips(adminId, limit: 10);
    final trip = (result as feature.DriverAdminSuccess<
            feature.DriverAdminPage<feature.DriverAdminTripView>>)
        .value
        .items
        .single;
    expect(trip.status, DriverTripLifecycleStatus.completed);
    expect(trip.riderId, isNotNull);
    expect(trip.version, 4);

    admin.cash = [
      const AdminCashPayment(
        paymentId: 'payment-private-id',
        tripId: tripId,
        bookingRequestId: 'booking-private-id',
        finalAmountFils: 3400,
        currency: 'JOD',
        status: 'cashSelected',
        version: 1,
      ),
    ];
    final cashResult = await bridge.readCashPayments(adminId);
    final cash = (cashResult
            as feature.DriverAdminSuccess<List<feature.DriverAdminCashView>>)
        .value
        .single;
    expect(cash.payment.status, CashPaymentStatus.cashSelected);
    expect(cash.payment.isPaid, isFalse);
    expect(admin.cashReadCount, 1);
  });

  test('Driver Trips use owner history and omit unavailable Rider data',
      () async {
    await prepare(role: RideRole.driver, id: driverId);
    history.page = DriverTripHistoryPage(
      trips: [
        DriverTripHistoryTrip(
          tripId: tripId,
          driverId: driverId,
          version: 5,
          status: DriverTripLifecycleStatus.completed,
          createdAt: at,
          updatedAt: at,
          pickup: const DriverHistoryLocation(latitude: 31.9, longitude: 35.9),
          destination: const DriverHistoryLocation(latitude: 32, longitude: 36),
        ),
      ],
      nextCursor: null,
    );
    final result = await bridge.readTrips(driverId, limit: 10);
    final trip = (result as feature.DriverAdminSuccess<
            feature.DriverAdminPage<feature.DriverAdminTripView>>)
        .value
        .items
        .single;
    expect(trip.driverId, driverId);
    expect(trip.riderId, isNull);
    expect(trip.completedAt, isNull);
    expect(admin.tripReadCount, 0);
    expect(history.readCount, 1);
  });

  test('role mismatch and blocked state fail closed', () async {
    await prepare(role: RideRole.driver, id: driverId);
    final wrongRole = await bridge.readCashPayments(driverId);
    expect(
      (wrongRole as feature.DriverAdminDenied).reason,
      feature.DriverAdminFailure.unauthorized,
    );
    state = SessionState.fromUser(AppUser(
      id: driverId,
      name: 'Driver',
      email: 'driver@example.test',
      role: RideRole.driver,
      isBlocked: true,
      driverApprovalStatus: DriverApprovalStatus.approved,
    ));
    final blocked = await bridge.readActor(driverId);
    expect(
      (blocked as feature.DriverAdminDenied).reason,
      feature.DriverAdminFailure.unauthorized,
    );
  });
}

String _token(String sessionId) {
  String encode(Map<String, Object> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${encode({'alg': 'none', 'typ': 'JWT'})}.'
      '${encode({'session_id': sessionId, 'sub': adminId})}.signature';
}

final class _Admin implements AdminBackend {
  List<AdminDriverApplication> applications = [];
  AdminDriverApplication? decision;
  List<AdminTripRecord> trips = [];
  List<AdminCashPayment> cash = [];
  String? lastStatus;
  int? expectedVersion;
  String? decisionValue;
  String? rejectionReason;
  int cashReadCount = 0;
  int tripReadCount = 0;

  @override
  Future<AdminPage<AdminDriverApplication>> listApplications(String adminId,
      {String status = 'pending', int limit = 20, AdminCursor? cursor}) async {
    lastStatus = status;
    final rows = applications.take(limit).toList();
    return AdminPage(
      items: rows,
      limit: limit,
      nextCursor: rows.length == limit && rows.isNotEmpty
          ? AdminCursor(rows.last.createdAt, rows.last.driverUserId)
          : null,
    );
  }

  @override
  Future<AdminDriverApplication> getApplication(
          String adminId, String driverId) async =>
      applications.singleWhere((row) => row.driverUserId == driverId);

  @override
  Future<AdminDriverApplication> decideApplication(
    String adminId,
    String driverId,
    int expectedVersion,
    String decision, {
    String? rejectionReason,
  }) async {
    this.expectedVersion = expectedVersion;
    decisionValue = decision;
    this.rejectionReason = rejectionReason;
    return this.decision!;
  }

  @override
  Future<AdminPage<AdminTripRecord>> listTrips(String adminId,
      {int limit = 20, AdminCursor? cursor}) async {
    final rows = trips.take(limit).toList();
    return AdminPage(items: rows, limit: limit);
  }

  @override
  Future<AdminTripRecord> getTrip(String adminId, String tripId) async {
    tripReadCount++;
    return trips.singleWhere((trip) => trip.tripId == tripId);
  }

  @override
  Future<List<AdminCashPayment>> listCashPayments(String adminId) async {
    cashReadCount++;
    return cash;
  }
}

final class _History implements DriverTripHistoryReader {
  DriverTripHistoryPage page =
      DriverTripHistoryPage(trips: [], nextCursor: null);
  int readCount = 0;

  @override
  Future<DriverTripHistoryPage> readPage(
      {int limit = 20, DriverTripHistoryCursor? cursor}) async {
    readCount++;
    return page;
  }

  @override
  Future<DriverTripHistoryTrip?> readExactTrip(String tripId) async =>
      page.trips.where((trip) => trip.tripId == tripId).firstOrNull;
}
