import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_contract.dart'
    as rider;

abstract interface class RiderProfileBackend {
  Future<rider.RiderResult<AppUser>> readProfile(String riderId);
  Future<rider.RiderResult<AppUser>> editProfile(
    String riderId,
    rider.RiderProfileEdit edit,
  );
}

/// Maps Omar's feature contract to the existing authenticated Y01/Y04
/// adapters. The concrete adapters enforce the Supabase identity and session.
final class SupabaseRiderProfileHelpBridge
    implements rider.RiderProfileHelpRepository {
  const SupabaseRiderProfileHelpBridge({
    required RiderProfileBackend profile,
    required HelpRequestRepository help,
  })  : _profile = profile,
        _help = help;

  final RiderProfileBackend _profile;
  final HelpRequestRepository _help;

  @override
  Future<rider.RiderResult<AppUser>> readProfile(String riderId) async {
    final result = await _profile.readProfile(riderId);
    if (result case rider.RiderSuccess<AppUser>(:final value)) {
      if (!rider.isEligibleRider(value, riderId)) {
        return const rider.RiderFailure(rider.RiderFeatureFailure.unauthorized);
      }
    }
    return result;
  }

  @override
  Future<rider.RiderResult<AppUser>> editProfile(
    String riderId,
    rider.RiderProfileEdit edit,
  ) async {
    if (edit.nameError != null) {
      return const rider.RiderFailure(rider.RiderFeatureFailure.validation);
    }
    final result = await _profile.editProfile(riderId, edit);
    if (result case rider.RiderSuccess<AppUser>(:final value)) {
      if (!rider.isEligibleRider(value, riderId)) {
        return const rider.RiderFailure(rider.RiderFeatureFailure.unauthorized);
      }
    }
    return result;
  }

  @override
  Future<rider.RiderResult<rider.RiderHelpPage>> readHelp(
    String riderId, {
    int limit = 20,
    rider.RiderHelpCursor? cursor,
  }) async {
    if (limit < 1 || limit > 100 || !_validCursor(cursor)) {
      return const rider.RiderFailure(rider.RiderFeatureFailure.validation);
    }
    try {
      final page = await _help.listRequests(
        riderId,
        limit: limit,
        cursor: cursor == null
            ? null
            : HelpRequestCursor(createdAt: cursor.createdAt, id: cursor.id),
      );
      if (page.limit != limit ||
          page.items.length > limit ||
          !_validOrdering(page.items, riderId, cursor)) {
        return const rider.RiderFailure(rider.RiderFeatureFailure.unavailable);
      }
      return rider.RiderSuccess(rider.RiderHelpPage(
        items: page.items.map(_toRider).toList(growable: false),
        limit: limit,
      ));
    } on HelpRequestAdapterException catch (error) {
      return rider.RiderFailure(_mapHelpFailure(error.failure));
    } on Object {
      return const rider.RiderFailure(rider.RiderFeatureFailure.unavailable);
    }
  }

  @override
  Future<rider.RiderResult<rider.RiderHelpRequest>> readHelpDetail(
    String riderId,
    String requestId,
  ) async {
    try {
      final request = await _help.getRequest(riderId, requestId);
      if (request.requesterUserId != riderId || request.id != requestId) {
        return const rider.RiderFailure(rider.RiderFeatureFailure.unauthorized);
      }
      return rider.RiderSuccess(_toRider(request));
    } on HelpRequestAdapterException catch (error) {
      return rider.RiderFailure(_mapHelpFailure(error.failure));
    } on Object {
      return const rider.RiderFailure(rider.RiderFeatureFailure.unavailable);
    }
  }

  @override
  Future<rider.RiderResult<rider.RiderHelpRequest>> createHelp(
    String riderId,
    rider.RiderHelpDraft draft,
  ) async {
    final key = draft.idempotencyKey;
    if (draft.validationError != null || key == null || key.trim().isEmpty) {
      return const rider.RiderFailure(rider.RiderFeatureFailure.validation);
    }
    try {
      final request = await _help.submitRequest(
        riderId,
        HelpRequestDraft(
          category: HelpRequestCategory.values.byName(draft.category.name),
          subject: draft.normalizedSubject,
          message: draft.normalizedMessage,
          priority: HelpRequestPriority.values.byName(draft.priority.name),
          idempotencyKey: key,
          tripId: draft.normalizedTripId,
          paymentId: draft.normalizedPaymentId,
        ),
      );
      if (!_matchesDraft(request, riderId, draft)) {
        return const rider.RiderFailure(rider.RiderFeatureFailure.unavailable);
      }
      return rider.RiderSuccess(_toRider(request));
    } on HelpRequestAdapterException catch (error) {
      return rider.RiderFailure(_mapHelpFailure(error.failure));
    } on Object {
      return const rider.RiderFailure(rider.RiderFeatureFailure.unavailable);
    }
  }

  bool _validCursor(rider.RiderHelpCursor? cursor) =>
      cursor == null || (cursor.createdAt.isUtc && _isUuid(cursor.id));

  bool _validOrdering(
    List<BackendHelpRequest> items,
    String riderId,
    rider.RiderHelpCursor? cursor,
  ) {
    BackendHelpRequest? previous;
    for (final item in items) {
      if (item.requesterUserId != riderId ||
          !item.createdAt.isUtc ||
          (previous != null && !_before(item, previous)) ||
          (cursor != null && !_beforeCursor(item, cursor))) {
        return false;
      }
      previous = item;
    }
    return true;
  }

  bool _before(BackendHelpRequest current, BackendHelpRequest previous) =>
      current.createdAt.isBefore(previous.createdAt) ||
      (current.createdAt.isAtSameMomentAs(previous.createdAt) &&
          current.id.compareTo(previous.id) < 0);

  bool _beforeCursor(
    BackendHelpRequest current,
    rider.RiderHelpCursor cursor,
  ) =>
      current.createdAt.isBefore(cursor.createdAt) ||
      (current.createdAt.isAtSameMomentAs(cursor.createdAt) &&
          current.id.compareTo(cursor.id) < 0);

  bool _matchesDraft(
    BackendHelpRequest request,
    String riderId,
    rider.RiderHelpDraft draft,
  ) =>
      request.requesterUserId == riderId &&
      request.category.name == draft.category.name &&
      request.subject == draft.normalizedSubject &&
      request.message == draft.normalizedMessage &&
      request.priority.name == draft.priority.name &&
      request.tripId == draft.normalizedTripId &&
      request.paymentId == draft.normalizedPaymentId;

  rider.RiderHelpRequest _toRider(BackendHelpRequest request) =>
      rider.RiderHelpRequest(
        id: request.id,
        riderId: request.requesterUserId,
        category: rider.RiderHelpCategory.values.byName(request.category.name),
        subject: request.subject,
        message: request.message,
        priority: rider.RiderHelpPriority.values.byName(request.priority.name),
        tripId: request.tripId,
        paymentId: request.paymentId,
        status: switch (request.status) {
          HelpRequestStatus.open => rider.RiderHelpStatus.open,
          HelpRequestStatus.assigned => rider.RiderHelpStatus.inProgress,
          HelpRequestStatus.resolved => rider.RiderHelpStatus.resolved,
        },
        createdAt: request.createdAt,
        delivery: rider.RiderHelpDelivery.persisted,
      );

  rider.RiderFeatureFailure _mapHelpFailure(HelpRequestFailure failure) =>
      switch (failure) {
        HelpRequestFailure.validation => rider.RiderFeatureFailure.validation,
        HelpRequestFailure.duplicate => rider.RiderFeatureFailure.duplicate,
        HelpRequestFailure.unauthorized =>
          rider.RiderFeatureFailure.unauthorized,
        HelpRequestFailure.expired => rider.RiderFeatureFailure.expired,
        HelpRequestFailure.unavailable => rider.RiderFeatureFailure.unavailable,
      };

  bool _isUuid(String value) => RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(value);
}
