import 'package:flutter_test/flutter_test.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';
import 'package:ridex/features/p9_backend/rider_profile_help_bridge.dart';
import 'package:ridex/features/p9_rider/rider_profile_help_contract.dart'
    as rider;

const riderId = '2a000000-0000-4000-8000-000000000001';
const helpId = '2a000000-0000-4000-8000-000000000002';
const tripId = '2a000000-0000-4000-8000-000000000003';
const paymentId = '2a000000-0000-4000-8000-000000000004';
final createdAt = DateTime.utc(2026, 12, 4, 10);

void main() {
  late _Profile profile;
  late _Help help;
  late SupabaseRiderProfileHelpBridge bridge;

  setUp(() {
    profile = _Profile();
    help = _Help();
    bridge = SupabaseRiderProfileHelpBridge(profile: profile, help: help);
  });

  test('profile read and edit preserve authorized Rider identity', () async {
    expect(
        await bridge.readProfile(riderId), isA<rider.RiderSuccess<AppUser>>());
    final result = await bridge.editProfile(
      riderId,
      const rider.RiderProfileEdit(name: 'New Name'),
    );
    expect(result, isA<rider.RiderSuccess<AppUser>>());
    expect(profile.editedName, 'New Name');
  });

  test('Help submission maps fields and preserves the exact retry key',
      () async {
    const draft = rider.RiderHelpDraft(
      category: rider.RiderHelpCategory.payment,
      subject: 'Cash receipt question',
      message: 'Please check the canonical status.',
      priority: rider.RiderHelpPriority.high,
      tripId: tripId,
      paymentId: paymentId,
      idempotencyKey: 'stable-key-for-the-same-attempt',
    );
    final first = await bridge.createHelp(riderId, draft);
    final retry = await bridge.createHelp(riderId, draft);
    expect(first, isA<rider.RiderSuccess<rider.RiderHelpRequest>>());
    expect(retry, isA<rider.RiderSuccess<rider.RiderHelpRequest>>());
    expect(help.submittedKeys, [
      'stable-key-for-the-same-attempt',
      'stable-key-for-the-same-attempt',
    ]);
    final request = (first as rider.RiderSuccess<rider.RiderHelpRequest>).value;
    expect(request.delivery, rider.RiderHelpDelivery.persisted);
    expect(request.status, rider.RiderHelpStatus.inProgress);
    expect(request.tripId, tripId);
    expect(request.paymentId, paymentId);
  });

  test('Help page maps keyset cursor and rejects another owner', () async {
    help.page = HelpRequestPage(
      items: [_request(helpId)],
      limit: 1,
    );
    final result = await bridge.readHelp(riderId, limit: 1);
    final page = (result as rider.RiderSuccess<rider.RiderHelpPage>).value;
    expect(page.nextCursor?.id, helpId);
    expect(page.nextCursor?.createdAt, createdAt);

    help.page =
        HelpRequestPage(items: [_request(helpId, owner: paymentId)], limit: 1);
    final denied = await bridge.readHelp(riderId, limit: 1);
    expect(denied, isA<rider.RiderFailure<rider.RiderHelpPage>>());
  });

  test('duplicate, validation, unauthorized and expired outcomes stay typed',
      () async {
    help.failure = HelpRequestFailure.duplicate;
    final duplicate = await bridge.createHelp(
      riderId,
      const rider.RiderHelpDraft(
        subject: 'Help',
        message: 'Please help.',
        idempotencyKey: 'stable',
      ),
    );
    expect(
      (duplicate as rider.RiderFailure).reason,
      rider.RiderFeatureFailure.duplicate,
    );
    help.failure = HelpRequestFailure.expired;
    final expired = await bridge.readHelpDetail(riderId, helpId);
    expect(
      (expired as rider.RiderFailure).reason,
      rider.RiderFeatureFailure.expired,
    );
    final invalid = await bridge.createHelp(
      riderId,
      const rider.RiderHelpDraft(subject: '', message: 'x'),
    );
    expect(
      (invalid as rider.RiderFailure).reason,
      rider.RiderFeatureFailure.validation,
    );
  });
}

final class _Profile implements RiderProfileBackend {
  String? editedName;
  AppUser get _user => AppUser(
        id: riderId,
        name: editedName ?? 'Rider',
        email: 'rider@example.test',
        role: RideRole.rider,
      );

  @override
  Future<rider.RiderResult<AppUser>> readProfile(String id) async =>
      id == riderId
          ? rider.RiderSuccess(_user)
          : const rider.RiderFailure(rider.RiderFeatureFailure.unauthorized);

  @override
  Future<rider.RiderResult<AppUser>> editProfile(
    String id,
    rider.RiderProfileEdit edit,
  ) async {
    editedName = edit.name.trim();
    return rider.RiderSuccess(_user);
  }
}

final class _Help implements HelpRequestRepository {
  final List<String> submittedKeys = [];
  HelpRequestFailure? failure;
  HelpRequestPage page = HelpRequestPage(items: const [], limit: 20);

  @override
  Future<BackendHelpRequest> submitRequest(
    String userId,
    HelpRequestDraft draft,
  ) async {
    submittedKeys.add(draft.idempotencyKey);
    if (failure case final value?) {
      throw HelpRequestAdapterException(value);
    }
    return _request(helpId,
        category: draft.category,
        subject: draft.subject,
        message: draft.message,
        priority: draft.priority,
        trip: draft.tripId,
        payment: draft.paymentId);
  }

  @override
  Future<HelpRequestPage> listRequests(String userId,
          {int limit = 20, HelpRequestCursor? cursor}) async =>
      page;

  @override
  Future<BackendHelpRequest> getRequest(String userId, String requestId) async {
    if (failure case final value?) throw HelpRequestAdapterException(value);
    return _request(requestId);
  }
}

BackendHelpRequest _request(
  String id, {
  String owner = riderId,
  HelpRequestCategory category = HelpRequestCategory.account,
  String subject = 'Help',
  String message = 'Please help.',
  HelpRequestPriority priority = HelpRequestPriority.normal,
  String? trip,
  String? payment,
}) =>
    BackendHelpRequest(
      id: id,
      requesterUserId: owner,
      category: category,
      subject: subject,
      message: message,
      priority: priority,
      tripId: trip,
      paymentId: payment,
      status: HelpRequestStatus.assigned,
      createdAt: createdAt,
      updatedAt: createdAt,
      resolvedAt: null,
      version: 1,
    );
