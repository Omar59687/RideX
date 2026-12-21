import 'package:ridex/features/p9_backend/help_request_contract.dart';

enum AdminSupportFilter { all, open, assigned, resolved }

enum AdminReportPeriod { week, month, year }

enum AdminConsoleFailure { denied, expired, conflict, invalid, unavailable }

final class AdminConsoleException implements Exception {
  const AdminConsoleException(this.failure);
  final AdminConsoleFailure failure;
}

final class AdminSupportItem {
  const AdminSupportItem({
    required this.request,
    required this.assignedAdminId,
    required this.resolution,
  });
  final BackendHelpRequest request;
  final String? assignedAdminId;
  final String? resolution;
}

final class AdminSupportPage {
  const AdminSupportPage(this.items, this.next);
  final List<AdminSupportItem> items;
  final HelpRequestCursor? next;
}

final class AdminSupportCounts {
  const AdminSupportCounts(
    this.open,
    this.assigned,
    this.resolvedToday,
    this.priority,
  );
  final int open, assigned, resolvedToday, priority;
}

final class AdminReportBucket {
  const AdminReportBucket(this.start, this.created);
  final DateTime start;
  final int created;
}

final class AdminReport {
  const AdminReport({
    required this.period,
    required this.start,
    required this.observedAt,
    required this.newRiders,
    required this.newDrivers,
    required this.completed,
    required this.cancelled,
    required this.failed,
    required this.buckets,
  });
  final AdminReportPeriod period;
  final DateTime start, observedAt;
  final int newRiders, newDrivers, completed, cancelled, failed;
  final List<AdminReportBucket> buckets;
  int get outcomes => completed + cancelled + failed;
  double? get completionRate => outcomes == 0 ? null : completed / outcomes;
}

final class AdminAuditItem {
  const AdminAuditItem(
    this.id,
    this.at,
    this.action,
    this.actorId,
    this.targetId,
  );
  final String id, action;
  final DateTime at;
  final String? actorId, targetId;
}

final class AdminAuditPage {
  const AdminAuditPage(this.items, this.nextAt, this.nextId);
  final List<AdminAuditItem> items;
  final DateTime? nextAt;
  final String? nextId;
}

abstract interface class AdminConsoleGateway {
  bool get isCurrent;
  Future<AdminSupportPage> supportPage(
    AdminSupportFilter filter,
    String query, {
    HelpRequestCursor? cursor,
  });
  Future<AdminSupportCounts?> supportCounts();
  Future<AdminSupportItem> supportDetail(String id);
  Future<AdminSupportItem> assign(String id, int version);
  Future<AdminSupportItem> resolve(String id, int version, String summary);
  Future<AdminReport?> report(AdminReportPeriod period);
  Future<AdminAuditPage?> audit({DateTime? cursorAt, String? cursorId});
  Future<String> updateName(String previous, String next);
}
