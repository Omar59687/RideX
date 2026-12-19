import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Immutable, verified trip receipt payload used to build a local PDF receipt.
///
/// Only fields verified from canonical repositories may be included.
/// Never pass fabricated receipt numbers, unverified fares, or invented
/// breakdown lines.
class TripReceiptData {
  const TripReceiptData({
    required this.tripId,
    required this.dateTimeLabel,
    required this.statusLabel,
    required this.pickupLabel,
    required this.destinationLabel,
    required this.paymentMethodLabel,
    required this.totalFareLabel,
    required this.receiptStatusLabel,
    this.isArabic = false,
    this.receiptNumber,
    this.receiptIssuedDateLabel,
    this.stops = const [],
    this.durationLabel,
    this.distanceLabel,
    this.rideTypeLabel,
    this.breakdownLines = const [],
  });

  final String tripId;
  final String dateTimeLabel;
  final String statusLabel;
  final String pickupLabel;
  final String destinationLabel;
  final String paymentMethodLabel;
  final String totalFareLabel;
  final String receiptStatusLabel;
  final bool isArabic;
  final String? receiptNumber;
  final String? receiptIssuedDateLabel;
  final List<String> stops;
  final String? durationLabel;
  final String? distanceLabel;
  final String? rideTypeLabel;
  final List<({String label, String amount})> breakdownLines;
}

typedef ReceiptFontLoader = Future<ByteData> Function(String assetPath);
typedef ReceiptPdfPlatformAction = Future<String> Function(
  String method,
  String path,
  String title,
);

/// Builds professional, Arabic & English Unicode-shaped PDF receipts using
/// `package:pdf` with RideX's embedded `PlusJakartaSans` and
/// `IBMPlexSansArabic` TTF fonts, and opens/shares them via Android
/// `FileProvider` (`ridex/receipt_pdf` MethodChannel).
class TripReceiptPdfService {
  TripReceiptPdfService({
    Future<Directory> Function()? directoryProvider,
    ReceiptFontLoader? fontLoader,
    ReceiptPdfPlatformAction? platformAction,
  })  : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory,
        _fontLoader = fontLoader ?? rootBundle.load,
        _platformAction = platformAction ?? _defaultPlatformAction;

  static const MethodChannel _channel = MethodChannel('ridex/receipt_pdf');

  final Future<Directory> Function() _directoryProvider;
  final ReceiptFontLoader _fontLoader;
  final ReceiptPdfPlatformAction _platformAction;

  static Future<String> _defaultPlatformAction(
    String method,
    String path,
    String title,
  ) async {
    final result = await _channel.invokeMethod<String>(method, {
      'path': path,
      'title': title,
    });
    return result ?? 'ok';
  }

  /// Generates a valid, branded PDF document with embedded Latin + Arabic TTF
  /// fonts and proper RTL shaping when `data.isArabic` is true.
  Future<Uint8List> buildPdfBytes(TripReceiptData data) async {
    final latinRegular = pw.Font.ttf(
      await _fontLoader('assets/fonts/PlusJakartaSans-Regular.ttf'),
    );
    final latinBold = pw.Font.ttf(
      await _fontLoader('assets/fonts/PlusJakartaSans-Bold.ttf'),
    );
    final arabicRegular = pw.Font.ttf(
      await _fontLoader('assets/fonts/IBMPlexSansArabic-Regular.ttf'),
    );
    final arabicBold = pw.Font.ttf(
      await _fontLoader('assets/fonts/IBMPlexSansArabic-Bold.ttf'),
    );

    final primaryRegular = data.isArabic ? arabicRegular : latinRegular;
    final primaryBold = data.isArabic ? arabicBold : latinBold;
    final fallbackFonts = data.isArabic
        ? <pw.Font>[latinRegular, latinBold]
        : <pw.Font>[arabicRegular, arabicBold];

    final theme = pw.ThemeData.withFont(
      base: primaryRegular,
      bold: primaryBold,
      fontFallback: fallbackFonts,
    );

    final ar = data.isArabic;
    final textDirection = ar ? pw.TextDirection.rtl : pw.TextDirection.ltr;

    final pearl = PdfColor.fromHex('#F8F5F0');
    final iris = PdfColor.fromHex('#625BF6');
    final ink = PdfColor.fromHex('#242233');
    final secondary = PdfColor.fromHex('#686578');
    final line = PdfColor.fromHex('#E4E0EB');
    final aqua = PdfColor.fromHex('#21999F');

    final doc = pw.Document(
      title: ar ? 'إيصال رحلة رايد إكس' : 'RideX Trip Receipt',
      author: 'RideX Jordan',
      theme: theme,
    );

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => pw.Directionality(
          textDirection: textDirection,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // Brand header band (ClipRRect prevents top accent bar corner clipping)
              pw.ClipRRect(
                horizontalRadius: 12,
                verticalRadius: 12,
                child: pw.Container(
                  decoration: pw.BoxDecoration(
                    color: pearl,
                    border: pw.Border.all(color: line),
                    borderRadius: pw.BorderRadius.circular(12),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      pw.Container(height: 5, color: iris),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(18),
                        child: pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.Text(
                                  'RideX',
                                  textDirection: pw.TextDirection.ltr,
                                  style: pw.TextStyle(
                                    font: latinBold,
                                    fontSize: 22,
                                    color: ink,
                                  ),
                                ),
                                pw.SizedBox(height: 4),
                                pw.Text(
                                  ar
                                      ? 'إيصال رحلة رسمي'
                                      : 'Official Trip Receipt',
                                  style: pw.TextStyle(
                                    fontSize: 11,
                                    color: secondary,
                                  ),
                                ),
                              ],
                            ),
                            pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.end,
                              children: [
                                pw.Text(
                                  data.statusLabel,
                                  style: pw.TextStyle(
                                    fontSize: 12,
                                    fontWeight: pw.FontWeight.bold,
                                    color: aqua,
                                  ),
                                ),
                                pw.SizedBox(height: 4),
                                pw.Text(
                                  data.dateTimeLabel,
                                  style: pw.TextStyle(
                                    fontSize: 10.5,
                                    color: secondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(height: 20),

              // Trip & receipt metadata
              _sectionTitle(
                ar ? 'ملخص الرحلة والإيصال' : 'Trip & Receipt Summary',
                ink,
              ),
              pw.SizedBox(height: 10),
              _kvRow(
                ar ? 'رقم الرحلة' : 'Trip ID',
                data.tripId,
                secondary,
                ink,
              ),
              if (data.receiptNumber != null &&
                  data.receiptNumber!.trim().isNotEmpty)
                _kvRow(
                  ar ? 'رقم الإيصال' : 'Receipt No.',
                  data.receiptNumber!.trim(),
                  secondary,
                  ink,
                ),
              if (data.receiptIssuedDateLabel != null &&
                  data.receiptIssuedDateLabel!.trim().isNotEmpty)
                _kvRow(
                  ar ? 'تاريخ الإصدار' : 'Issued Date',
                  data.receiptIssuedDateLabel!.trim(),
                  secondary,
                  ink,
                ),
              _kvRow(
                ar ? 'حالة التحقق' : 'Verification',
                data.receiptStatusLabel,
                secondary,
                aqua,
              ),

              pw.SizedBox(height: 14),
              pw.Divider(color: line, thickness: 1),
              pw.SizedBox(height: 14),

              // Journey details
              _sectionTitle(ar ? 'مسار رحلتك' : 'Your Journey', ink),
              pw.SizedBox(height: 10),
              _kvRow(
                ar ? 'الانطلاق' : 'Pickup',
                data.pickupLabel,
                secondary,
                ink,
              ),
              for (var i = 0; i < data.stops.length; i++)
                _kvRow(
                  ar ? 'محطة ${i + 1}' : 'Stop ${i + 1}',
                  data.stops[i],
                  secondary,
                  ink,
                ),
              _kvRow(
                ar ? 'الوجهة' : 'Destination',
                data.destinationLabel,
                secondary,
                ink,
              ),

              if (data.durationLabel != null ||
                  data.distanceLabel != null ||
                  data.rideTypeLabel != null) ...[
                pw.SizedBox(height: 8),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    if (data.durationLabel != null)
                      _metricBox(
                        ar ? 'المدة' : 'Duration',
                        data.durationLabel!,
                        secondary,
                        ink,
                      ),
                    if (data.distanceLabel != null)
                      _metricBox(
                        ar ? 'المسافة' : 'Distance',
                        data.distanceLabel!,
                        secondary,
                        ink,
                      ),
                    if (data.rideTypeLabel != null)
                      _metricBox(
                        ar ? 'نوع الرحلة' : 'Ride type',
                        data.rideTypeLabel!,
                        secondary,
                        ink,
                      ),
                  ],
                ),
              ],

              pw.SizedBox(height: 14),
              pw.Divider(color: line, thickness: 1),
              pw.SizedBox(height: 14),

              // Payment & fare breakdown
              _sectionTitle(
                ar
                    ? 'الدفع وتفصيل الأجرة المقدّرة'
                    : 'Payment & Quoted Fare Breakdown',
                ink,
              ),
              pw.SizedBox(height: 10),
              _kvRow(
                ar ? 'طريقة الدفع' : 'Payment Method',
                data.paymentMethodLabel,
                secondary,
                ink,
              ),
              for (final item in data.breakdownLines)
                _kvRow(item.label, item.amount, secondary, ink),
              pw.SizedBox(height: 8),
              pw.Divider(color: line, thickness: 1),
              pw.SizedBox(height: 10),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    ar ? 'المبلغ النهائي الموثّق' : 'Verified Final Charge',
                    style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                      color: ink,
                    ),
                  ),
                  pw.Text(
                    data.totalFareLabel,
                    style: pw.TextStyle(
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                      color: iris,
                    ),
                  ),
                ],
              ),

              pw.Spacer(),
              pw.Divider(color: line, thickness: 0.7),
              pw.SizedBox(height: 8),
              pw.Text(
                ar
                    ? 'تم إنشاء هذا الإيصال من سجلات رايد إكس الأردن الموثّقة.'
                    : 'Generated by RideX Jordan from verified trip records.',
                style: pw.TextStyle(fontSize: 9.5, color: secondary),
              ),
            ],
          ),
        ),
      ),
    );

    return doc.save();
  }

  /// Writes the generated PDF receipt to local app storage (`receipts/`).
  Future<File> saveReceiptPdf(TripReceiptData data) async {
    final baseDir = await _directoryProvider();
    final receiptsDir =
        Directory('${baseDir.path}${Platform.pathSeparator}receipts');
    if (!await receiptsDir.exists()) {
      await receiptsDir.create(recursive: true);
    }
    final sanitizedId = data.tripId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final shortId =
        sanitizedId.length > 12 ? sanitizedId.substring(0, 12) : sanitizedId;
    final file = File(
      '${receiptsDir.path}${Platform.pathSeparator}ridex-receipt-$shortId.pdf',
    );
    final bytes = await buildPdfBytes(data);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Opens the generated PDF receipt using Android `FileProvider` +
  /// `ACTION_VIEW` (falling back to the native share sheet if no PDF viewer
  /// is installed).
  Future<String> openReceiptPdf(File file, {String title = 'RideX Receipt'}) =>
      _platformAction('openPdf', file.path, title);

  /// Shares the generated PDF receipt via Android's native `ACTION_SEND`
  /// chooser sheet.
  Future<String> shareReceiptPdf(
    File file, {
    String title = 'RideX Receipt',
  }) =>
      _platformAction('sharePdf', file.path, title);

  pw.Widget _sectionTitle(String title, PdfColor color) => pw.Text(
        title,
        style: pw.TextStyle(
          fontSize: 13,
          fontWeight: pw.FontWeight.bold,
          color: color,
        ),
      );

  pw.Widget _kvRow(
    String label,
    String value,
    PdfColor labelColor,
    PdfColor valueColor,
  ) =>
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 7),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(fontSize: 10.5, color: labelColor),
            ),
            pw.SizedBox(width: 14),
            pw.Expanded(
              child: pw.Text(
                value,
                textAlign: pw.TextAlign.end,
                style: pw.TextStyle(
                  fontSize: 10.5,
                  fontWeight: pw.FontWeight.bold,
                  color: valueColor,
                ),
              ),
            ),
          ],
        ),
      );

  pw.Widget _metricBox(
    String label,
    String value,
    PdfColor labelColor,
    PdfColor valueColor,
  ) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(fontSize: 9.5, color: labelColor),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 11.5,
              fontWeight: pw.FontWeight.bold,
              color: valueColor,
            ),
          ),
        ],
      );
}
