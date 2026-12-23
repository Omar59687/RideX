import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ridex/app/theme/appearance_theme_mode_provider.dart';
import 'package:ridex/core/models/app_user.dart';
import 'package:ridex/core/models/driver_account.dart';
import 'package:ridex/core/models/driver_approval_status.dart';
import 'package:ridex/core/models/driver_availability.dart';
import 'package:ridex/core/models/ride_role.dart';
import 'package:ridex/core/providers/driver_account_providers.dart';
import 'package:ridex/core/providers/location_providers.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';

import 'driver_finance_fixture.dart';
import 'driver_journey_fixture.dart';
import 'fake_canonical_driver_port.dart' as ids;
import 'in_memory_appearance_preferences.dart';

class DriverAccountPreferences extends InMemoryAppearancePreferences {
  final _booleans = <String, bool>{};

  @override
  Future<bool?> getBool(String key) async => _booleans[key];

  @override
  Future<void> setBool(String key, bool value) async {
    _booleans[key] = value;
  }
}

class DriverAccountFixture implements DriverAccountRepository, HelpRequestRepository {
  DriverAccountFixture({this.vehicleOwner = ids.driverId});
  final String vehicleOwner;
  final preferences = DriverAccountPreferences();
  final finance = DriverFinanceFixture();
  final requests = <BackendHelpRequest>[];
  final drafts = <HelpRequestDraft>[];
  Future<DriverAccount>? pendingWrite;
  bool failSave = false;
  String name = 'Ahmad Khalil';

  DriverAccount account([String? name]) => DriverAccount(
    AppUser(id: ids.driverId, name: name ?? this.name, email: 'driver@example.test',
        role: RideRole.driver, driverApprovalStatus: DriverApprovalStatus.approved),
    [
      DriverAccountVehicle(
        id: ids.vehicleId, ownerId: vehicleOwner, make: 'Toyota', model: 'Prius',
        color: 'Silver', plate: '12-34567', category: 'economy', seats: 4,
        active: true, version: 2, year: 2022,
      ),
    ],
    availability: DriverAvailabilityState.offline,
  );

  @override
  Future<DriverAccount> read() async => account();

  @override
  Future<DriverAccount> saveName(String expected, String name) async {
    if (failSave || expected != this.name) throw StateError('Cannot save');
    final pending = pendingWrite;
    if (pending != null) return pending;
    this.name = name;
    return account();
  }

  @override
  Future<DriverAccount> activateVehicle(DriverAccountVehicle vehicle) async => account();

  @override
  Future<BackendHelpRequest> submitRequest(String userId, HelpRequestDraft draft) async {
    drafts.add(draft);
    final result = BackendHelpRequest(
      id: ids.offerId, requesterUserId: userId, category: draft.category,
      subject: draft.subject, message: draft.message.trim(), priority: draft.priority,
      tripId: draft.tripId, paymentId: draft.paymentId, status: HelpRequestStatus.open,
      createdAt: driverFinanceNow, updatedAt: driverFinanceNow, resolvedAt: null, version: 1,
    );
    requests.add(result);
    return result;
  }

  @override
  Future<HelpRequestPage> listRequests(String userId, {int limit = 20, HelpRequestCursor? cursor}) async =>
      HelpRequestPage(items: requests, limit: limit);

  @override
  Future<BackendHelpRequest> getRequest(String userId, String requestId) async =>
      requests.singleWhere((row) => row.id == requestId && row.requesterUserId == userId);

  List<Override> overrides({JourneySession? session, bool support = true}) => [
    ...finance.overrides(session: session),
    appearancePreferencesProvider.overrideWithValue(preferences),
    locationRepositoryProvider.overrideWithValue(journeyLocation()),
    driverAccountRepositoryProvider.overrideWithValue(this),
    driverSupportRepositoryProvider.overrideWithValue(support ? this : null),
  ];
}
