import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/core/models/driver_account.dart';
import 'package:ridex/core/models/session_status.dart';
import 'package:ridex/core/repositories/supabase_driver_account_repository.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';
import 'package:ridex/core/services/supabase/supabase_initialization_provenance.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';
import 'package:ridex/features/p9_backend/supabase_help_request_adapter.dart';

import 'repositories_providers.dart';
import 'session_providers.dart';

final _driverAccountAccessProvider = Provider.autoDispose((ref) {
  final appSession = ref.watch(sessionControllerProvider);
  final client = ref.watch(supabaseClientProvider);
  final provenance = ref.watch(supabaseInitializationProvenanceProvider);
  final auth = ref.watch(authServiceProvider);
  final snapshot = provenance.snapshot;
  final sdk = client?.auth.currentSession;
  final driver = appSession.user;
  if (appSession.status != SessionStatus.authenticated ||
      driver == null ||
      !driver.isDriverApproved ||
      driver.isBlocked ||
      client == null ||
      sdk == null ||
      sdk.isExpired ||
      sdk.user.id != driver.id ||
      auth == null ||
      !auth.driverLifecycle.isActive ||
      snapshot.state != SupabaseProvenanceState.trusted) {
    return null;
  }
  final epoch = auth.driverLifecycle.epoch;
  var alive = true;
  ref.onDispose(() => alive = false);
  final subscription = client.auth.onAuthStateChange.listen((_) {
    if (alive && !identical(client.auth.currentSession, sdk)) {
      ref.invalidateSelf();
    }
  }, onError: (Object _) {
    if (alive) ref.invalidateSelf();
  });
  ref.onDispose(subscription.cancel);
  bool current() =>
      alive &&
      identical(ref.read(sessionControllerProvider), appSession) &&
      identical(ref.read(supabaseClientProvider), client) &&
      identical(client.auth.currentSession, sdk) &&
      !sdk.isExpired &&
      auth.driverLifecycle.isActive &&
      auth.driverLifecycle.epoch == epoch &&
      provenance.snapshot.state == SupabaseProvenanceState.trusted &&
      provenance.snapshot.endpoint == snapshot.endpoint;
  return (client: client, id: driver.id, current: current);
});

final driverAccountRepositoryProvider =
    Provider.autoDispose<DriverAccountRepository?>((ref) {
  final access = ref.watch(_driverAccountAccessProvider);
  return access == null
      ? null
      : SupabaseDriverAccountRepository(
          access.client, access.id, access.current);
});

final driverSupportRepositoryProvider =
    Provider.autoDispose<HelpRequestRepository?>((ref) {
  final access = ref.watch(_driverAccountAccessProvider);
  return access == null
      ? null
      : _DriverSupportRepository(
          SupabaseHelpRequestAdapter(
              SupabaseHelpRequestTransport(access.client)),
          access.id,
          access.current,
        );
});

final driverAccountProvider =
    FutureProvider.autoDispose<DriverAccount?>((ref) async {
  final session = ref.watch(sessionControllerProvider);
  final repository = ref.watch(driverAccountRepositoryProvider);
  if (repository == null ||
      session.status != SessionStatus.authenticated ||
      session.user?.isDriverApproved != true ||
      session.user?.isBlocked != false) {
    return null;
  }
  final account = await repository.read();
  if (account.user.id != session.user?.id ||
      !account.user.isDriverApproved ||
      account.user.isBlocked ||
      account.vehicles.any((vehicle) => vehicle.ownerId != account.user.id)) {
    throw StateError('Driver account ownership could not be verified');
  }
  return account;
});

class _DriverSupportRepository implements HelpRequestRepository {
  _DriverSupportRepository(this._backend, this._owner, this._current);
  final HelpRequestRepository _backend;
  final String _owner;
  final bool Function() _current;

  void _check(String userId) {
    if (userId != _owner || !_current()) {
      throw const HelpRequestAdapterException(HelpRequestFailure.unauthorized);
    }
  }

  @override
  Future<BackendHelpRequest> submitRequest(
      String userId, HelpRequestDraft draft) async {
    _check(userId);
    if (draft.paymentId != null) {
      throw const HelpRequestAdapterException(HelpRequestFailure.unauthorized);
    }
    final request = await _backend
        .submitRequest(userId, draft)
        .timeout(const Duration(seconds: 15));
    _check(request.requesterUserId);
    if (request.tripId != draft.tripId ||
        request.paymentId != null ||
        request.category != draft.category ||
        request.subject != draft.normalizedSubject ||
        request.message != draft.normalizedMessage) {
      throw const HelpRequestAdapterException(HelpRequestFailure.unauthorized);
    }
    return request;
  }

  @override
  Future<HelpRequestPage> listRequests(String userId,
      {int limit = 20, HelpRequestCursor? cursor}) async {
    _check(userId);
    final page = await _backend
        .listRequests(userId, limit: limit, cursor: cursor)
        .timeout(const Duration(seconds: 15));
    _check(userId);
    for (final request in page.items) {
      _check(request.requesterUserId);
    }
    return page;
  }

  @override
  Future<BackendHelpRequest> getRequest(String userId, String requestId) async {
    _check(userId);
    final request = await _backend
        .getRequest(userId, requestId)
        .timeout(const Duration(seconds: 15));
    _check(request.requesterUserId);
    return request;
  }
}
