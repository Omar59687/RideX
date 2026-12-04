import 'package:flutter/foundation.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_contract.dart';
import 'package:ridex/features/p9_backend/rider_profile_help_bridge.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum RiderProfileTransportFailure { expired, unauthorized, unavailable }

final class RiderProfileTransportException implements Exception {
  const RiderProfileTransportException(this.failure);
  final RiderProfileTransportFailure failure;
}

/// Narrow seam so the contract adapter can be tested without a live backend.
abstract interface class RiderProfileTransport {
  String? get currentUserId;
  bool get hasValidSession;
  Future<Map<String, dynamic>?> readOwnProfile(String riderId);
  Future<Map<String, dynamic>?> updateOwnDisplayName(
    String riderId,
    String displayName,
  );
}

/// The only Supabase queries used by P9-Y01. Each call checks the captured SDK
/// identity immediately before and after its asynchronous PostgREST operation.
final class SupabaseRiderProfileTransport implements RiderProfileTransport {
  SupabaseRiderProfileTransport(this._client);

  final SupabaseClient _client;

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  bool get hasValidSession {
    final session = _client.auth.currentSession;
    return session != null && !session.isExpired;
  }

  void _requireOwner(String riderId) {
    if (!hasValidSession || currentUserId != riderId) {
      throw const RiderProfileTransportException(
        RiderProfileTransportFailure.expired,
      );
    }
  }

  @override
  Future<Map<String, dynamic>?> readOwnProfile(String riderId) async {
    _requireOwner(riderId);
    try {
      final row = await _client
          .from('users')
          .select('id,role,display_name,email,photo_url,is_blocked')
          .eq('id', riderId)
          .maybeSingle();
      _requireOwner(riderId);
      return row;
    } on Object catch (error) {
      throw _mapFailure(error, riderId);
    }
  }

  @override
  Future<Map<String, dynamic>?> updateOwnDisplayName(
    String riderId,
    String displayName,
  ) async {
    _requireOwner(riderId);
    try {
      final row = await _client
          .from('users')
          .update({'display_name': displayName})
          .eq('id', riderId)
          .select('id,role,display_name,email,photo_url,is_blocked')
          .maybeSingle();
      _requireOwner(riderId);
      return row;
    } on Object catch (error) {
      throw _mapFailure(error, riderId);
    }
  }

  RiderProfileTransportException _mapFailure(Object error, String riderId) {
    if (!hasValidSession || currentUserId != riderId || _isAuthFailure(error)) {
      return const RiderProfileTransportException(
        RiderProfileTransportFailure.expired,
      );
    }
    if (_isAuthorizationFailure(error)) {
      return const RiderProfileTransportException(
        RiderProfileTransportFailure.unauthorized,
      );
    }
    return const RiderProfileTransportException(
      RiderProfileTransportFailure.unavailable,
    );
  }

  bool _isAuthFailure(Object error) =>
      error is AuthException ||
      error is AuthRetryableFetchException ||
      (error is PostgrestException &&
          const {'PGRST301', 'PGRST302', 'PGRST303', '28000', '28P01', '401'}
              .contains(error.code));

  bool _isAuthorizationFailure(Object error) =>
      error is PostgrestException &&
      const {'42501', '403'}.contains(error.code);
}

/// Supabase implementation of the profile operations in Omar's
/// [RiderProfileHelpRepository] contract. Help operations remain outside
/// P9-Y01 and are composed by the final integration owner.
final class SupabaseRiderProfileAdapter implements RiderProfileBackend {
  SupabaseRiderProfileAdapter(SupabaseClient client)
      : _transport = SupabaseRiderProfileTransport(client);

  @visibleForTesting
  SupabaseRiderProfileAdapter.withTransport(this._transport);

  final RiderProfileTransport _transport;

  /// Reads only the caller's profile. RLS provides a second owner boundary.
  /// Blocked accounts retain only the existing self-read required by auth
  /// restoration; this feature operation reports them as unauthorized.
  @override
  Future<RiderResult<AppUser>> readProfile(String riderId) async {
    if (!_isUuid(riderId)) {
      return const RiderFailure(RiderFeatureFailure.unauthorized);
    }
    if (!_ownsLiveSession(riderId)) {
      return const RiderFailure(RiderFeatureFailure.expired);
    }
    try {
      final row = await _transport.readOwnProfile(riderId);
      if (!_ownsLiveSession(riderId)) {
        return const RiderFailure(RiderFeatureFailure.expired);
      }
      if (row == null || row['id'] != riderId) {
        return const RiderFailure(RiderFeatureFailure.unauthorized);
      }
      final user = _parseOwner(row, riderId);
      if (user == null) {
        return const RiderFailure(RiderFeatureFailure.unavailable);
      }
      if (user.role != RideRole.rider || user.isBlocked) {
        return const RiderFailure(RiderFeatureFailure.unauthorized);
      }
      return RiderSuccess(user);
    } on RiderProfileTransportException catch (error) {
      return _failure(error.failure);
    } on Object {
      return _ownsLiveSession(riderId)
          ? const RiderFailure(RiderFeatureFailure.unavailable)
          : const RiderFailure(RiderFeatureFailure.expired);
    }
  }

  /// Updates only `display_name`, the mutable field exposed by the existing
  /// RiderProfileEdit contract. Database grants keep `photo_url` as a legacy
  /// permitted field for existing clients but this operation cannot write it.
  @override
  Future<RiderResult<AppUser>> editProfile(
    String riderId,
    RiderProfileEdit edit,
  ) async {
    if (!_isUuid(riderId)) {
      return const RiderFailure(RiderFeatureFailure.unauthorized);
    }
    if (!_ownsLiveSession(riderId)) {
      return const RiderFailure(RiderFeatureFailure.expired);
    }
    final validationError = edit.nameError;
    if (validationError != null) {
      return const RiderFailure(RiderFeatureFailure.unavailable);
    }
    try {
      final row = await _transport.updateOwnDisplayName(
        riderId,
        edit.name.trim(),
      );
      if (!_ownsLiveSession(riderId)) {
        return const RiderFailure(RiderFeatureFailure.expired);
      }
      if (row == null || row['id'] != riderId) {
        return const RiderFailure(RiderFeatureFailure.unauthorized);
      }
      final user = _parseOwner(row, riderId);
      if (user == null) {
        return const RiderFailure(RiderFeatureFailure.unavailable);
      }
      if (user.role != RideRole.rider || user.isBlocked) {
        return const RiderFailure(RiderFeatureFailure.unauthorized);
      }
      return RiderSuccess(user);
    } on RiderProfileTransportException catch (error) {
      return _failure(error.failure);
    } on Object {
      return _ownsLiveSession(riderId)
          ? const RiderFailure(RiderFeatureFailure.unavailable)
          : const RiderFailure(RiderFeatureFailure.expired);
    }
  }

  bool _ownsLiveSession(String riderId) =>
      _transport.hasValidSession && _transport.currentUserId == riderId;

  RiderFailure<AppUser> _failure(RiderProfileTransportFailure failure) =>
      RiderFailure(switch (failure) {
        RiderProfileTransportFailure.expired => RiderFeatureFailure.expired,
        RiderProfileTransportFailure.unauthorized =>
          RiderFeatureFailure.unauthorized,
        RiderProfileTransportFailure.unavailable =>
          RiderFeatureFailure.unavailable,
      });

  AppUser? _parseOwner(Map<String, dynamic> row, String riderId) {
    try {
      final id = row['id'];
      final roleName = row['role'];
      final name = row['display_name'];
      final email = row['email'];
      final blocked = row['is_blocked'];
      final photoUrl = row['photo_url'];
      if (id is! String ||
          roleName is! String ||
          name is! String ||
          email is! String ||
          blocked is! bool ||
          (photoUrl != null && photoUrl is! String) ||
          id != riderId ||
          name.trim().isEmpty ||
          name.length > 100 ||
          email != email.trim().toLowerCase() ||
          email.length < 3 ||
          email.length > 320 ||
          !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email) ||
          (photoUrl is String &&
              (photoUrl.length > 2048 || !photoUrl.startsWith('https://')))) {
        return null;
      }
      return AppUser(
        id: id,
        name: name,
        email: email,
        role: RideRoleX.fromDatabase(roleName),
        isBlocked: blocked,
        avatarUrl: photoUrl as String?,
      );
    } on Object {
      return null;
    }
  }

  bool _isUuid(String value) => RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(value);
}
