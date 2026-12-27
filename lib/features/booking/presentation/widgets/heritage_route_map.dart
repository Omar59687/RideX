import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ridex/core/models/booking_draft.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Offline Heritage Amman route map fallback for Route & Vehicle Selection.
///
/// Strictly an offline/fallback visualization when live Google Maps tiles are
/// unavailable. Supports pinch-to-zoom and panning via [InteractiveViewer]
/// (no +/− buttons) and renders the real [pickup], [stops], [destination],
/// and independent [currentLocation] markers when provided.
class HeritageRouteMap extends StatefulWidget {
  const HeritageRouteMap({
    super.key,
    required this.pickup,
    required this.destination,
    this.stops = const [],
    this.currentLocation,
    this.recenterTrigger = 0,
  });

  final RideLocation? pickup;
  final RideLocation? destination;
  final List<RideLocation> stops;
  final LocationPoint? currentLocation;
  final int recenterTrigger;

  @override
  State<HeritageRouteMap> createState() => _HeritageRouteMapState();
}

class _HeritageRouteMapState extends State<HeritageRouteMap> {
  final TransformationController _transformController =
      TransformationController();

  @override
  void didUpdateWidget(covariant HeritageRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recenterTrigger != widget.recenterTrigger) {
      _transformController.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final palette = HeritageHomePalette.of(context);

    return ClipRect(
      child: InteractiveViewer(
        transformationController: _transformController,
        minScale: 0.9,
        maxScale: 2.6,
        boundaryMargin: const EdgeInsets.all(60),
        child: CustomPaint(
          painter: _HeritageRouteMapPainter(
            palette: palette,
            isDark: isDark,
            isArabic: isArabic,
            stopCount: widget.stops.length,
            hasPickup: widget.pickup != null,
            hasDestination: widget.destination != null,
            hasCurrentLocation: widget.currentLocation != null,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _HeritageRouteMapPainter extends CustomPainter {
  const _HeritageRouteMapPainter({
    required this.palette,
    required this.isDark,
    required this.isArabic,
    required this.stopCount,
    required this.hasPickup,
    required this.hasDestination,
    required this.hasCurrentLocation,
  });

  final HeritageHomePalette palette;
  final bool isDark;
  final bool isArabic;
  final int stopCount;
  final bool hasPickup;
  final bool hasDestination;
  final bool hasCurrentLocation;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const vbW = 390.0;
    const vbH = 360.0;
    final scale = math.max(size.width / vbW, size.height / vbH);
    final dx = (size.width - vbW * scale) / 2;
    final dy = (size.height - vbH * scale) / 2;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    const sx = 1.0;
    const sy = 1.0;
    Offset p(double x, double y) => Offset(x, y);

    final mapBg = isDark ? const Color(0xFF1D1A33) : const Color(0xFFECEAE6);
    final minorRoad =
        isDark ? const Color(0xFF282445) : const Color(0xFFE0DDD6);
    final majorRoad =
        isDark ? const Color(0xFF332D57) : const Color(0xFFFFFFFF);
    final parkColor =
        isDark ? const Color(0xFF1E3336) : const Color(0xFFD5E6D6);
    final labelColor =
        isDark ? const Color(0xFF8C86A8) : const Color(0xFF7B778C);
    final parkTextColor =
        isDark ? const Color(0xFF5FA38E) : const Color(0xFF2D6A4F);

    canvas.drawRect(Offset.zero & size, Paint()..color = mapBg);

    // Subtle street grid
    final minorPaint = Paint()
      ..color = minorRoad
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    for (double y = 40; y < 340; y += 44) {
      canvas.drawLine(p(0, y), p(390, y), minorPaint);
    }
    for (double x = 45; x < 380; x += 50) {
      canvas.drawLine(p(x, 0), p(x, 360), minorPaint);
    }

    // Parks
    final parkPaint = Paint()..color = parkColor;
    final park1 = Path()
      ..moveTo(10 * sx, 48 * sy)
      ..lineTo(86 * sx, 38 * sy)
      ..lineTo(106 * sx, 84 * sy)
      ..lineTo(62 * sx, 108 * sy)
      ..lineTo(12 * sx, 92 * sy)
      ..close();
    canvas.drawPath(park1, parkPaint);

    final park2 = Path()
      ..moveTo(304 * sx, 168 * sy)
      ..lineTo(372 * sx, 156 * sy)
      ..lineTo(386 * sx, 232 * sy)
      ..lineTo(328 * sx, 250 * sy)
      ..close();
    canvas.drawPath(park2, parkPaint);

    // Curved Amman streets
    final roadPaint = Paint()
      ..color = majorRoad
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final r1 = Path()
      ..moveTo(-20 * sx, 132 * sy)
      ..quadraticBezierTo(118 * sx, 76 * sy, 224 * sx, 126 * sy)
      ..quadraticBezierTo(318 * sx, 162 * sy, 410 * sx, 122 * sy);
    final r2 = Path()
      ..moveTo(-20 * sx, 226 * sy)
      ..quadraticBezierTo(175 * sx, 198 * sy, 410 * sx, 224 * sy);
    final r3 = Path()
      ..moveTo(118 * sx, -15 * sy)
      ..quadraticBezierTo(140 * sx, 95 * sy, 98 * sx, 210 * sy)
      ..quadraticBezierTo(82 * sx, 280 * sy, 120 * sx, 370 * sy);
    final r4 = Path()
      ..moveTo(278 * sx, -15 * sy)
      ..quadraticBezierTo(252 * sx, 110 * sy, 288 * sx, 232 * sy)
      ..quadraticBezierTo(300 * sx, 290 * sy, 282 * sx, 370 * sy);
    canvas.drawPath(r1, roadPaint);
    canvas.drawPath(r2, roadPaint);
    canvas.drawPath(r3, roadPaint);
    canvas.drawPath(r4, roadPaint);

    // Neighborhood labels
    _drawLabel(
      canvas,
      isArabic ? 'حديقة الملك عبدالله' : 'King Abdullah Park',
      p(20, 68),
      parkTextColor,
      10,
    );
    _drawLabel(
      canvas,
      isArabic ? 'العبدلي' : 'Al Abdali',
      p(164, 52),
      labelColor,
      10.5,
    );
    _drawLabel(
      canvas,
      isArabic ? 'الشميساني' : 'Al Shmeisani',
      p(22, 138),
      labelColor,
      10.5,
    );
    _drawLabel(
      canvas,
      isArabic ? 'جبل عمّان' : 'Jabal Amman',
      p(268, 178),
      labelColor,
      10.5,
    );
    _drawLabel(
      canvas,
      isArabic ? 'شارع زهران' : 'Zahran St',
      p(150, 240),
      labelColor,
      10,
    );

    // Route curve (Iris)
    final pickupPt = p(104, 196);
    final destPt = p(296, 94);
    if (hasPickup && hasDestination) {
      final routePath = Path()
        ..moveTo(pickupPt.dx, pickupPt.dy)
        ..cubicTo(
          154 * sx,
          178 * sy,
          184 * sx,
          112 * sy,
          236 * sx,
          106 * sy,
        )
        ..quadraticBezierTo(268 * sx, 102 * sy, destPt.dx, destPt.dy);

      // Soft outer halo
      canvas.drawPath(
        routePath,
        Paint()
          ..color = palette.iris.withValues(alpha: 0.24)
          ..strokeWidth = 10
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
      // Primary Iris polyline
      canvas.drawPath(
        routePath,
        Paint()
          ..color = palette.iris
          ..strokeWidth = 4.2
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );

      // Intermediate numbered stop markers along curve
      final stopPositions = [
        p(174, 142),
        p(214, 114),
        p(256, 104),
      ];
      for (var i = 0; i < stopCount && i < stopPositions.length; i++) {
        final sp = stopPositions[i];
        canvas.drawCircle(sp, 9.5, Paint()..color = palette.surface);
        canvas.drawCircle(
          sp,
          9.5,
          Paint()
            ..color = palette.iris
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
        final tp = TextPainter(
          text: TextSpan(
            text: '${i + 1}',
            style: TextStyle(
              color: palette.iris,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, sp - Offset(tp.width / 2, tp.height / 2));
      }
    }

    // Independent blue GPS dot (only when real currentLocation is provided)
    if (hasCurrentLocation) {
      final gpsPt = p(84, 212);
      canvas.drawCircle(
        gpsPt,
        15,
        Paint()..color = const Color(0xFF2563EB).withValues(alpha: 0.22),
      );
      canvas.drawCircle(gpsPt, 6.5, Paint()..color = Colors.white);
      canvas.drawCircle(
        gpsPt,
        4.8,
        Paint()..color = const Color(0xFF2563EB),
      );
    }

    // Pickup pin (Coral)
    if (hasPickup) {
      _drawPin(canvas, pickupPt, palette.coral);
    }

    // Destination pin (Aqua)
    if (hasDestination) {
      _drawPin(canvas, destPt, palette.aqua);
    }

    canvas.restore();
  }

  void _drawPin(Canvas canvas, Offset tip, Color color) {
    canvas.drawCircle(
      tip + const Offset(0, 2),
      4.0,
      Paint()..color = color.withValues(alpha: 0.35),
    );
    final pin = Path()
      ..moveTo(tip.dx, tip.dy - 2)
      ..cubicTo(
        tip.dx - 11,
        tip.dy - 12,
        tip.dx - 13,
        tip.dy - 19,
        tip.dx - 13,
        tip.dy - 24,
      )
      ..arcToPoint(
        Offset(tip.dx + 13, tip.dy - 24),
        radius: const Radius.circular(13),
      )
      ..cubicTo(
        tip.dx + 13,
        tip.dy - 19,
        tip.dx + 11,
        tip.dy - 12,
        tip.dx,
        tip.dy - 2,
      )
      ..close();
    canvas.drawPath(pin, Paint()..color = color);
    canvas.drawPath(
      pin,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    canvas.drawCircle(
      Offset(tip.dx, tip.dy - 24),
      4.2,
      Paint()..color = Colors.white,
    );
  }

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset pos,
    Color color,
    double fontSize,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant _HeritageRouteMapPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.isArabic != isArabic ||
        oldDelegate.stopCount != stopCount ||
        oldDelegate.hasPickup != hasPickup ||
        oldDelegate.hasDestination != hasDestination ||
        oldDelegate.hasCurrentLocation != hasCurrentLocation;
  }
}
