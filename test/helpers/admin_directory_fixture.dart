import 'dart:async';

import 'package:ridex/features/admin_directory/admin_directory_contract.dart';
import 'package:ridex/features/p9_backend/admin_contract.dart';

final adminDirectoryFixtureDate = DateTime.utc(2026, 12, 20);
AdminDirectoryPerson adminDirectoryPerson(AdminDirectoryRole role) =>
    AdminDirectoryPerson(
      id: 'd3000000-0000-4000-8000-000000000011',
      name: role == AdminDirectoryRole.rider ? 'Rider One' : 'Driver One',
      email: 'one@example.test',
      role: role,
      blocked: false,
      version: 3,
      createdAt: adminDirectoryFixtureDate,
      completedRides: 4,
      approval: role == AdminDirectoryRole.driver ? 'approved' : null,
      availability: role == AdminDirectoryRole.driver ? 'available' : null,
    );

class AdminDirectoryFixture implements AdminDirectoryGateway {
  @override
  bool isCurrent = true;
  final reads = <(AdminDirectoryRole, String, String)>[];
  final blocks = <(String, int, bool, String)>[];
  final reviews = <(String, int, String, String?)>[];
  Completer<AdminDirectoryPage>? pending;
  final application = AdminDriverApplication(
    driverUserId: 'd3000000-0000-4000-8000-000000000012',
    displayName: 'Applicant One',
    email: 'applicant@example.test',
    status: 'pending',
    rejectionReason: null,
    createdAt: adminDirectoryFixtureDate,
    updatedAt: adminDirectoryFixtureDate,
    version: 4,
  );

  @override
  Future<AdminDirectoryPage> readDirectory(
    AdminDirectoryRole role,
    String filter,
    String query, {
    AdminDirectoryCursor? cursor,
  }) async {
    reads.add((role, filter, query));
    if (pending case final p?) return p.future;
    return AdminDirectoryPage(
      [adminDirectoryPerson(role)],
      {'total': 1, 'available': 1},
      null,
    );
  }

  @override
  Future<void> setBlocked(
    AdminDirectoryPerson person,
    bool blocked,
    String reason,
  ) async {
    blocks.add((person.id, person.version, blocked, reason));
  }

  @override
  Future<AdminPage<AdminDriverApplication>> readApplications(
    String status, {
    AdminCursor? cursor,
  }) async =>
      AdminPage(items: status == 'pending' ? [application] : [], limit: 20);

  @override
  Future<AdminDriverApplication> review(
    AdminDriverApplication app,
    String decision,
    String? reason,
  ) async {
    reviews.add((app.driverUserId, app.version, decision, reason));
    return AdminDriverApplication(
      driverUserId: app.driverUserId,
      displayName: app.displayName,
      email: app.email,
      status: decision == 'approve' ? 'approved' : 'rejected',
      rejectionReason: reason,
      createdAt: app.createdAt,
      updatedAt: adminDirectoryFixtureDate,
      version: app.version + 1,
    );
  }
}
