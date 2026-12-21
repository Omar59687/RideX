import 'dart:async';

import 'package:ridex/features/admin_console/admin_console_contract.dart';
import 'package:ridex/features/p9_backend/help_request_contract.dart';

const a4RequestId = 'd4400000-0000-4000-8000-000000000001';
const a4SecondId = 'd4400000-0000-4000-8000-000000000002';
const a4AdminId = 'd3000000-0000-4000-8000-000000000020';
final a4Time = DateTime.utc(2026, 12, 20, 9);

AdminSupportItem a4Item({
  String id = a4RequestId,
  HelpRequestStatus status = HelpRequestStatus.open,
  int version = 1,
  String? resolution,
}) => AdminSupportItem(
  request: BackendHelpRequest(
    id: id,
    requesterUserId: 'd3000000-0000-4000-8000-000000000021',
    category: HelpRequestCategory.trip,
    subject: 'Trip pickup question',
    message: 'Please review the pickup location.',
    priority: HelpRequestPriority.high,
    tripId: null,
    paymentId: null,
    status: status,
    createdAt: a4Time,
    updatedAt: a4Time,
    resolvedAt: status == HelpRequestStatus.resolved ? a4Time : null,
    version: version,
  ),
  assignedAdminId: status == HelpRequestStatus.open ? null : a4AdminId,
  resolution: resolution,
);

class AdminConsoleFixture implements AdminConsoleGateway {
  @override
  bool isCurrent = true;
  bool missingReport = false;
  bool missingAudit = false;
  bool conflict = false;
  Completer<AdminSupportPage>? pendingPage;
  final reads = <(AdminSupportFilter, String, String?)>[];
  final writes = <(String, int, String?)>[];
  final periods = <AdminReportPeriod>[];
  AdminSupportItem item = a4Item();

  @override
  Future<AdminSupportPage> supportPage(
    AdminSupportFilter filter,
    String query, {
    HelpRequestCursor? cursor,
  }) async {
    reads.add((filter, query, cursor?.id));
    if (pendingPage != null) return pendingPage!.future;
    if (cursor != null) return AdminSupportPage([a4Item(id: a4SecondId)], null);
    final matches =
        (filter == AdminSupportFilter.all ||
            filter.name == item.request.status.name) &&
        (query.isEmpty ||
            item.request.subject.toLowerCase().contains(query.toLowerCase()) ||
            query == a4RequestId);
    return AdminSupportPage(
      matches ? [item] : [],
      matches && filter == AdminSupportFilter.all && query.isEmpty
          ? HelpRequestCursor(createdAt: a4Time, id: a4RequestId)
          : null,
    );
  }

  @override
  Future<AdminSupportCounts?> supportCounts() async =>
      const AdminSupportCounts(3, 2, 1, 1);

  @override
  Future<AdminSupportItem> supportDetail(String id) async {
    if (id != item.request.id) {
      throw const AdminConsoleException(AdminConsoleFailure.unavailable);
    }
    return item;
  }

  @override
  Future<AdminSupportItem> assign(String id, int version) async {
    writes.add((id, version, null));
    if (conflict || version != item.request.version) {
      throw const AdminConsoleException(AdminConsoleFailure.conflict);
    }
    return item = a4Item(
      id: id,
      status: HelpRequestStatus.assigned,
      version: version + 1,
    );
  }

  @override
  Future<AdminSupportItem> resolve(
    String id,
    int version,
    String summary,
  ) async {
    writes.add((id, version, summary));
    if (conflict || version != item.request.version) {
      throw const AdminConsoleException(AdminConsoleFailure.conflict);
    }
    return item = a4Item(
      id: id,
      status: HelpRequestStatus.resolved,
      version: version + 1,
      resolution: summary,
    );
  }

  @override
  Future<AdminReport?> report(AdminReportPeriod period) async {
    periods.add(period);
    if (missingReport) return null;
    // Jordan civil-time buckets, matching the requested report period.
    const offset = Duration(hours: 3);
    final observed = DateTime.utc(2026, 12, 25, 9);
    final starts = switch (period) {
      AdminReportPeriod.week => List.generate(
        7,
        (i) => DateTime.utc(2026, 12, 19 + i).subtract(offset),
      ),
      AdminReportPeriod.month => List.generate(
        31,
        (i) => DateTime.utc(2026, 12, i + 1).subtract(offset),
      ),
      AdminReportPeriod.year => List.generate(
        12,
        (i) => DateTime.utc(2026, i + 1, 1).subtract(offset),
      ),
    };
    const week = [3, 5, 4, 5, 4, 4, 0];
    final days = List.generate(
      31,
      (i) => i < 18 ? 2 + i % 3 : (i < 25 ? week[i - 18] : 0),
    );
    final counts = switch (period) {
      AdminReportPeriod.week => week,
      AdminReportPeriod.month => days,
      AdminReportPeriod.year => [for (var i = 0; i < 11; i++) 45 + i * 2, 79],
    };
    final metrics = switch (period) {
      AdminReportPeriod.week => (12, 3, 20, 4, 1),
      AdminReportPeriod.month => (40, 9, 63, 12, 4),
      AdminReportPeriod.year => (320, 78, 547, 109, 28),
    };
    return AdminReport(
      period: period,
      start: starts.first,
      observedAt: observed,
      newRiders: metrics.$1,
      newDrivers: metrics.$2,
      completed: metrics.$3,
      cancelled: metrics.$4,
      failed: metrics.$5,
      buckets: [
        for (var i = 0; i < starts.length; i++)
          AdminReportBucket(starts[i], counts[i]),
      ],
    );
  }

  @override
  Future<AdminAuditPage?> audit({DateTime? cursorAt, String? cursorId}) async {
    if (missingAudit) return null;
    return AdminAuditPage(
      [
        AdminAuditItem(
          a4RequestId,
          a4Time,
          'help_request.assigned',
          a4AdminId,
          null,
        ),
      ],
      null,
      null,
    );
  }

  @override
  Future<String> updateName(String previous, String next) async => next;
}
