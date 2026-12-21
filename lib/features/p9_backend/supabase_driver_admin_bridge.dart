import 'dart:convert';

import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/cash_payment.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_trip_completion.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/features/history/data/driver_trip_history_contract.dart';
import 'package:ridex/features/p9_backend/admin_contract.dart';
import 'package:ridex/features/p9_driver_admin/driver_admin_contract.dart'
    as feature;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Adapts the typed Y05 RPCs and authorized Driver history reader to Moath's
/// feature contract. Driver lists never call the Admin-only Trip RPCs.
final class SupabaseDriverAdminBridge implements feature.DriverAdminRepository {
  SupabaseDriverAdminBridge({
    required SupabaseClient client,
    required AdminBackend admin,
    required SessionState Function() readSession,
    required DriverTripHistoryReader? Function() driverHistory,
  })  : _client = client,
        _admin = admin,
        _readSession = readSession,
        _driverHistory = driverHistory;

  final SupabaseClient _client;
  final AdminBackend _admin;
  final SessionState Function() _readSession;
  final DriverTripHistoryReader? Function() _driverHistory;

  @override
  Future<feature.DriverAdminResult<AppUser>> readActor(String actorId) async {
    try {
      final actor = _capture(actorId);
      return feature.DriverAdminSuccess(actor.user);
    } on _ActorException catch (error) {
      return feature.DriverAdminDenied(error.failure);
    }
  }

  @override
  Future<feature.DriverAdminResult<feature.DriverProfileView>>
      readDriverProfile(String driverId) async {
    try {
      final actor = _capture(driverId, role: RideRole.driver);
      final row = await _client
          .from('vehicles')
          .select('driver_id,is_active,make,model,color,registration_plate')
          .eq('driver_id', driverId)
          .eq('is_active', true)
          .maybeSingle();
      _confirm(actor);
      feature.DriverVehicle? vehicle;
      if (row != null) {
        final make = row['make'];
        final model = row['model'];
        final color = row['color'];
        final plate = row['registration_plate'];
        if (row['driver_id'] != driverId ||
            row['is_active'] != true ||
            make is! String ||
            model is! String ||
            color is! String ||
            plate is! String ||
            [make, model, color, plate].any((value) => value.trim().isEmpty)) {
          return const feature.DriverAdminDenied(
            feature.DriverAdminFailure.unavailable,
          );
        }
        vehicle = feature.DriverVehicle(
          make: make,
          model: model,
          color: color,
          plate: plate,
        );
      }
      return feature.DriverAdminSuccess(
        feature.DriverProfileView(driver: actor.user, vehicle: vehicle),
      );
    } on _ActorException catch (error) {
      return feature.DriverAdminDenied(error.failure);
    } on Object {
      return feature.DriverAdminDenied(_failureAfterIo(driverId));
    }
  }

  @override
  Future<
          feature.DriverAdminResult<
              feature.DriverAdminPage<feature.DriverApplicationView>>>
      readApplications(
    String adminId, {
    required DriverApprovalStatus status,
    required int limit,
    feature.DriverAdminCursor? cursor,
  }) async {
    try {
      final actor = _capture(adminId, role: RideRole.admin);
      final page = await _admin.listApplications(
        adminId,
        status: status.name,
        limit: limit,
        cursor:
            cursor == null ? null : AdminCursor(cursor.createdAt, cursor.id),
      );
      _confirm(actor);
      if (page.items.length > limit ||
          (page.nextCursor != null &&
              !_advances(
                  cursor, page.nextCursor!.createdAt, page.nextCursor!.id))) {
        return const feature.DriverAdminDenied(
          feature.DriverAdminFailure.unavailable,
        );
      }
      return feature.DriverAdminSuccess(feature.DriverAdminPage(
        items: page.items.map(_application).toList(growable: false),
        nextCursor: page.nextCursor == null
            ? null
            : feature.DriverAdminCursor(
                createdAt: page.nextCursor!.createdAt.toUtc(),
                id: page.nextCursor!.id,
              ),
      ));
    } on _ActorException catch (error) {
      return feature.DriverAdminDenied(error.failure);
    } on AdminAdapterException catch (error) {
      return feature.DriverAdminDenied(_mapAdminFailure(error.failure));
    } on Object {
      return feature.DriverAdminDenied(_failureAfterIo(adminId));
    }
  }

  @override
  Future<feature.DriverAdminResult<feature.DriverApplicationView>>
      reviewApplication(
    String adminId,
    String driverId,
    int expectedVersion,
    DriverApprovalStatus decision, {
    String? rejectionReason,
  }) async {
    try {
      final actor = _capture(adminId, role: RideRole.admin);
      if (decision == DriverApprovalStatus.pending ||
          (decision == DriverApprovalStatus.rejected &&
              feature.validateRejectionReason(rejectionReason) != null)) {
        return const feature.DriverAdminDenied(
          feature.DriverAdminFailure.validation,
        );
      }
      final app = await _admin.decideApplication(
        adminId,
        driverId,
        expectedVersion,
        decision == DriverApprovalStatus.approved ? 'approve' : 'reject',
        rejectionReason: decision == DriverApprovalStatus.rejected
            ? rejectionReason?.trim()
            : null,
      );
      _confirm(actor);
      if (app.driverUserId != driverId || app.version <= expectedVersion) {
        return const feature.DriverAdminDenied(
          feature.DriverAdminFailure.unavailable,
        );
      }
      return feature.DriverAdminSuccess(_application(app));
    } on _ActorException catch (error) {
      return feature.DriverAdminDenied(error.failure);
    } on AdminAdapterException catch (error) {
      return feature.DriverAdminDenied(_mapAdminFailure(error.failure));
    } on Object {
      return feature.DriverAdminDenied(_failureAfterIo(adminId));
    }
  }

  @override
  Future<
      feature.DriverAdminResult<
          feature.DriverAdminPage<feature.DriverAdminTripView>>> readTrips(
    String actorId, {
    required int limit,
    feature.DriverAdminCursor? cursor,
  }) async {
    try {
      final actor = _capture(actorId);
      if (actor.user.role == RideRole.admin) {
        final page = await _admin.listTrips(
          actorId,
          limit: limit,
          cursor:
              cursor == null ? null : AdminCursor(cursor.createdAt, cursor.id),
        );
        _confirm(actor);
        if (page.items.length > limit ||
            (page.nextCursor != null &&
                !_advances(
                    cursor, page.nextCursor!.createdAt, page.nextCursor!.id))) {
          return const feature.DriverAdminDenied(
            feature.DriverAdminFailure.unavailable,
          );
        }
        return feature.DriverAdminSuccess(feature.DriverAdminPage(
          items: page.items.map(_adminTrip).toList(growable: false),
          nextCursor: page.nextCursor == null
              ? null
              : feature.DriverAdminCursor(
                  createdAt: page.nextCursor!.createdAt.toUtc(),
                  id: page.nextCursor!.id,
                ),
        ));
      }

      final reader = _driverHistory();
      if (reader == null || limit < 1 || limit > 50) {
        return const feature.DriverAdminDenied(
          feature.DriverAdminFailure.unavailable,
        );
      }
      final page = await reader.readPage(
        limit: limit,
        cursor: cursor == null
            ? null
            : DriverTripHistoryCursor(
                createdAt: cursor.createdAt,
                tripId: cursor.id,
              ),
      );
      _confirm(actor);
      final items = page.trips.map(_driverTrip).toList(growable: false);
      final next = page.nextCursor;
      if (items.length > limit ||
          (cursor != null && items.any((item) => !_tripBefore(item, cursor))) ||
          (next != null && !_advances(cursor, next.createdAt, next.tripId))) {
        return const feature.DriverAdminDenied(
          feature.DriverAdminFailure.unavailable,
        );
      }
      return feature.DriverAdminSuccess(feature.DriverAdminPage(
        items: items,
        nextCursor: next == null
            ? null
            : feature.DriverAdminCursor(
                createdAt: next.createdAt,
                id: next.tripId,
              ),
      ));
    } on _ActorException catch (error) {
      return feature.DriverAdminDenied(error.failure);
    } on AdminAdapterException catch (error) {
      return feature.DriverAdminDenied(_mapAdminFailure(error.failure));
    } on DriverTripHistoryException catch (error) {
      return feature.DriverAdminDenied(switch (error.failure) {
        DriverTripHistoryFailure.unauthorized =>
          feature.DriverAdminFailure.unauthorized,
        DriverTripHistoryFailure.staleSession =>
          feature.DriverAdminFailure.expired,
        DriverTripHistoryFailure.invalidResponse =>
          feature.DriverAdminFailure.unavailable,
        DriverTripHistoryFailure.unavailable =>
          feature.DriverAdminFailure.unavailable,
      });
    } on Object {
      return feature.DriverAdminDenied(_failureAfterIo(actorId));
    }
  }

  @override
  Future<feature.DriverAdminResult<feature.DriverAdminTripView>> readTrip(
    String actorId,
    String tripId,
  ) async {
    try {
      final actor = _capture(actorId);
      if (actor.user.role == RideRole.admin) {
        final trip = await _admin.getTrip(actorId, tripId);
        _confirm(actor);
        return feature.DriverAdminSuccess(_adminTrip(trip));
      }
      final reader = _driverHistory();
      if (reader == null) {
        return const feature.DriverAdminDenied(
          feature.DriverAdminFailure.unavailable,
        );
      }
      final trip = await reader.readExactTrip(tripId);
      _confirm(actor);
      if (trip == null || trip.driverId != actorId || trip.tripId != tripId) {
        return const feature.DriverAdminDenied(
          feature.DriverAdminFailure.notFound,
        );
      }
      return feature.DriverAdminSuccess(_driverTrip(trip));
    } on _ActorException catch (error) {
      return feature.DriverAdminDenied(error.failure);
    } on AdminAdapterException catch (error) {
      return feature.DriverAdminDenied(_mapAdminFailure(error.failure));
    } on DriverTripHistoryException catch (error) {
      return feature.DriverAdminDenied(switch (error.failure) {
        DriverTripHistoryFailure.unauthorized =>
          feature.DriverAdminFailure.unauthorized,
        DriverTripHistoryFailure.staleSession =>
          feature.DriverAdminFailure.expired,
        _ => feature.DriverAdminFailure.unavailable,
      });
    } on Object {
      return feature.DriverAdminDenied(_failureAfterIo(actorId));
    }
  }

  @override
  Future<feature.DriverAdminResult<List<feature.DriverAdminCashView>>>
      readCashPayments(String adminId) async {
    try {
      final actor = _capture(adminId, role: RideRole.admin);
      final rows = await _admin.listCashPayments(adminId);
      _confirm(actor);
      return feature.DriverAdminSuccess(rows.map((row) {
        return feature.DriverAdminCashView(
          paymentId: row.paymentId,
          bookingRequestId: row.bookingRequestId,
          tripId: row.tripId,
          finalAmountFils: row.finalAmountFils,
          currency: row.currency,
          status: CashPaymentStatus.fromBackendValue(row.status),
          version: row.version,
        );
      }).toList(growable: false));
    } on _ActorException catch (error) {
      return feature.DriverAdminDenied(error.failure);
    } on AdminAdapterException catch (error) {
      return feature.DriverAdminDenied(_mapAdminFailure(error.failure));
    } on Object {
      return feature.DriverAdminDenied(_failureAfterIo(adminId));
    }
  }

  feature.DriverApplicationView _application(AdminDriverApplication value) {
    final status = DriverApprovalStatusX.fromDatabase(value.status);
    final user = AppUser(
      id: value.driverUserId,
      name: value.displayName,
      email: value.email,
      role: RideRole.driver,
      driverApprovalStatus: status,
    );
    return feature.DriverApplicationView(
      driver: user,
      createdAt: value.createdAt.toUtc(),
      updatedAt: value.updatedAt.toUtc(),
      version: value.version,
      rejectionReason: value.rejectionReason,
      applicationDetails: value.applicationDetails,
    );
  }

  feature.DriverAdminTripView _adminTrip(AdminTripRecord value) =>
      feature.DriverAdminTripView(
        id: value.tripId,
        riderId: value.riderId,
        driverId: value.driverId,
        status: DriverTripLifecycleStatus.fromBackendValue(value.status),
        createdAt: value.createdAt.toUtc(),
        updatedAt: value.updatedAt.toUtc(),
        completedAt: value.completedAt?.toUtc(),
        terminatedAt: value.terminatedAt?.toUtc(),
        version: value.version,
      );

  feature.DriverAdminTripView _driverTrip(DriverTripHistoryTrip value) =>
      feature.DriverAdminTripView(
        id: value.tripId,
        riderId: null,
        driverId: value.driverId,
        status: value.status,
        createdAt: value.createdAt,
        updatedAt: value.updatedAt,
        completedAt: null,
        terminatedAt: null,
        version: value.version,
      );

  bool _tripBefore(
    feature.DriverAdminTripView trip,
    feature.DriverAdminCursor cursor,
  ) =>
      trip.createdAt.isBefore(cursor.createdAt) ||
      (trip.createdAt.isAtSameMomentAs(cursor.createdAt) &&
          trip.id.compareTo(cursor.id) < 0);

  bool _advances(
    feature.DriverAdminCursor? old,
    DateTime nextAt,
    String nextId,
  ) =>
      old == null ||
      nextAt.isBefore(old.createdAt) ||
      (nextAt.isAtSameMomentAs(old.createdAt) && nextId.compareTo(old.id) < 0);

  _ActorSnapshot _capture(String actorId, {RideRole? role}) {
    final state = _readSession();
    final session = _client.auth.currentSession;
    final user = state.user;
    final jwtSessionId = _sessionId(session?.accessToken);
    if (state.status == SessionStatus.blocked || user?.isBlocked == true) {
      throw const _ActorException(feature.DriverAdminFailure.unauthorized);
    }
    if (state.status != SessionStatus.authenticated ||
        user == null ||
        user.id != actorId ||
        session == null ||
        session.isExpired ||
        session.user.id != actorId ||
        _client.auth.currentUser?.id != actorId ||
        jwtSessionId == null) {
      throw const _ActorException(feature.DriverAdminFailure.expired);
    }
    if (user.isBlocked ||
        (role != null && user.role != role) ||
        (user.role != RideRole.admin && user.role != RideRole.driver)) {
      throw const _ActorException(feature.DriverAdminFailure.unauthorized);
    }
    if (user.role == RideRole.driver &&
        user.driverApprovalStatus != DriverApprovalStatus.approved) {
      throw const _ActorException(feature.DriverAdminFailure.unauthorized);
    }
    return _ActorSnapshot(state, jwtSessionId);
  }

  void _confirm(_ActorSnapshot captured) {
    final current = _capture(captured.user.id, role: captured.user.role);
    if (!identical(current.state, captured.state) ||
        current.sessionId != captured.sessionId) {
      throw const _ActorException(feature.DriverAdminFailure.expired);
    }
  }

  feature.DriverAdminFailure _failureAfterIo(String actorId) {
    try {
      _capture(actorId);
    } on _ActorException catch (error) {
      return error.failure;
    }
    return feature.DriverAdminFailure.unavailable;
  }

  feature.DriverAdminFailure _mapAdminFailure(AdminFailure failure) =>
      switch (failure) {
        AdminFailure.validation => feature.DriverAdminFailure.validation,
        AdminFailure.unauthorized => feature.DriverAdminFailure.unauthorized,
        AdminFailure.expired => feature.DriverAdminFailure.expired,
        AdminFailure.stale => feature.DriverAdminFailure.stale,
        AdminFailure.unavailable => feature.DriverAdminFailure.unavailable,
      };

  String? _sessionId(String? token) {
    if (token == null) return null;
    try {
      final parts = token.split('.');
      final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      ) as Map<String, dynamic>;
      return claims['session_id'] as String?;
    } on Object {
      return null;
    }
  }
}

final class _ActorException implements Exception {
  const _ActorException(this.failure);
  final feature.DriverAdminFailure failure;
}

final class _ActorSnapshot {
  const _ActorSnapshot(this.state, this.sessionId);

  final SessionState state;
  final String sessionId;

  AppUser get user => state.user!;
}
