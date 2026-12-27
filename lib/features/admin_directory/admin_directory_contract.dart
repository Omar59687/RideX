import 'package:ridex/features/p9_backend/admin_contract.dart';

enum AdminDirectoryRole { rider, driver }

final class AdminDirectoryCursor {
  const AdminDirectoryCursor(this.createdAt, this.id);
  final DateTime createdAt;
  final String id;
}

final class AdminDirectoryPerson {
  const AdminDirectoryPerson({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.blocked,
    required this.version,
    required this.createdAt,
    required this.completedRides,
    this.approval,
    this.availability,
    this.vehicle,
  });
  final String id, name, email;
  final AdminDirectoryRole role;
  final bool blocked;
  final int version, completedRides;
  final DateTime createdAt;
  final String? approval, availability;
  final AdminDirectoryVehicle? vehicle;
}

final class AdminDirectoryVehicle {
  const AdminDirectoryVehicle(
    this.make,
    this.model,
    this.year,
    this.color,
    this.plate,
  );
  final String make, model, color, plate;
  final int? year;
}

final class AdminDirectoryPage {
  AdminDirectoryPage(this.people, this.counts, this.next);
  final List<AdminDirectoryPerson> people;
  final Map<String, int> counts;
  final AdminDirectoryCursor? next;
}

enum AdminDirectoryFailure { denied, expired, stale, invalid, unavailable }

final class AdminDirectoryException implements Exception {
  const AdminDirectoryException(this.failure);
  final AdminDirectoryFailure failure;
}

abstract interface class AdminDirectoryGateway {
  bool get isCurrent;
  Future<AdminDirectoryPage> readDirectory(
    AdminDirectoryRole role,
    String filter,
    String query, {
    AdminDirectoryCursor? cursor,
  });
  Future<void> setBlocked(
    AdminDirectoryPerson person,
    bool blocked,
    String reason,
  );
  Future<AdminPage<AdminDriverApplication>> readApplications(
    String status, {
    AdminCursor? cursor,
  });
  Future<AdminDriverApplication> review(
    AdminDriverApplication application,
    String decision,
    String? reason,
  );
}
