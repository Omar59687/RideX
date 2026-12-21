import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:ridex/features/admin_console/admin_console_contract.dart';

/// Exports only aggregate metrics. The Android chooser is opened after an
/// explicit user action and a final session check.
class AdminReportExport {
  const AdminReportExport();

  String csv(AdminReport report) {
    final lines = [
      'period,observed_at,new_riders,new_drivers,completed,cancelled,failed',
      '${report.period.name},${report.observedAt.toUtc().toIso8601String()},'
          '${report.newRiders},${report.newDrivers},${report.completed},${report.cancelled},${report.failed}',
      '',
      'bucket_start,created_trips',
      for (final bucket in report.buckets)
        '${bucket.start.toUtc().toIso8601String()},${bucket.created}',
    ];
    return lines.join('\n');
  }

  Future<void> shareSummary(
    AdminReport report, {
    required bool arabic,
    required bool Function() isCurrent,
  }) async {
    if (!Platform.isAndroid || !isCurrent()) {
      throw StateError('Sharing unavailable');
    }
    final font = pw.Font.ttf(
      await rootBundle.load(
        arabic
            ? 'assets/fonts/IBMPlexSansArabic-Regular.ttf'
            : 'assets/fonts/PlusJakartaSans-Regular.ttf',
      ),
    );
    final bold = pw.Font.ttf(
      await rootBundle.load(
        arabic
            ? 'assets/fonts/IBMPlexSansArabic-Bold.ttf'
            : 'assets/fonts/PlusJakartaSans-Bold.ttf',
      ),
    );
    final doc = pw.Document(
      title: arabic ? 'تقرير RideX' : 'RideX report',
      theme: pw.ThemeData.withFont(base: font, bold: bold),
    );
    final labels = arabic
        ? ['ركاب جدد', 'سائقون جدد', 'مكتملة', 'ملغاة', 'فاشلة']
        : ['New riders', 'New drivers', 'Completed', 'Cancelled', 'Failed'];
    final values = [
      report.newRiders,
      report.newDrivers,
      report.completed,
      report.cancelled,
      report.failed,
    ];
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (_) => pw.Directionality(
          textDirection: arabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                arabic ? 'تقرير RideX' : 'RideX report',
                style: pw.TextStyle(
                  fontSize: 24,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Text(
                '${report.period.name} · ${report.observedAt.toUtc().toIso8601String()}',
              ),
              pw.SizedBox(height: 16),
              for (var i = 0; i < labels.length; i++)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 8),
                  child: pw.Text('${labels[i]}: ${values[i]}'),
                ),
            ],
          ),
        ),
      ),
    );
    final bytes = await doc.save();
    if (!isCurrent()) throw StateError('Session changed');
    // The existing Android FileProvider permits files below receipts/.
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/receipts/admin-reports');
    await dir.create(recursive: true);
    final file = File(
      '${dir.path}/report-${DateTime.now().microsecondsSinceEpoch}.pdf',
    );
    await file.writeAsBytes(bytes, flush: true);
    if (!isCurrent()) throw StateError('Session changed');
    await const MethodChannel('ridex/receipt_pdf').invokeMethod<String>(
      'sharePdf',
      {'path': file.path, 'title': arabic ? 'تقرير RideX' : 'RideX report'},
    );
  }
}
