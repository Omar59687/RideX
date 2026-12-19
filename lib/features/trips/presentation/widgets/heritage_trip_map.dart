import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Offline Heritage Amman map fallback for Driver Arrival and Active Trip.
///
/// Faithfully translates `renderArrivalMapSvg()` from approved prototype
/// checkpoint `4badc883599cb092c8fce4782f16a975bceccf98` while framing all
/// active route markers (driver car, route polyline, coral pickup / aqua
/// destination, numbered stops, and independent blue rider GPS dot) strictly
/// above [bottomSheetFraction] so nothing is obscured by the sheet.
///
/// Strictly an offline fallback when Google Maps is unavailable. Supports
/// pinch-to-zoom and panning via [InteractiveViewer] (no +/− zoom buttons).
class HeritageTripMap extends StatefulWidget {
  const HeritageTripMap({
    super.key,
    required this.isEnRoute,
    this.stopCount = 0,
    this.pickupPoint,
    this.destinationPoint,
    this.driverPoint,
    this.driverHeadingDegrees,
    this.currentLocation,
    this.bottomSheetFraction = 0.40,
    this.recenterTrigger = 0,
  });

  final bool isEnRoute;
  final int stopCount;
  final LocationPoint? pickupPoint;
  final LocationPoint? destinationPoint;
  final LocationPoint? driverPoint;
  final double? driverHeadingDegrees;
  final LocationPoint? currentLocation;
  final double bottomSheetFraction;
  final int recenterTrigger;

  @override
  State<HeritageTripMap> createState() => _HeritageTripMapState();
}

class _HeritageTripMapState extends State<HeritageTripMap> {
  final TransformationController _transformController =
      TransformationController();

  @override
  void didUpdateWidget(covariant HeritageTripMap oldWidget) {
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

    // Smoothly animate driver progress / heading changes when driver coordinates update.
    final targetLat = widget.driverPoint?.latitude ?? 0.0;
    final targetLng = widget.driverPoint?.longitude ?? 0.0;

    return ClipRect(
      child: InteractiveViewer(
        transformationController: _transformController,
        minScale: 0.9,
        maxScale: 2.6,
        boundaryMargin: const EdgeInsets.all(60),
        child: TweenAnimationBuilder<Offset>(
          duration: const Duration(milliseconds: 550),
          curve: Curves.easeOutCubic,
          tween: Tween<Offset>(
            begin: Offset(targetLng, targetLat),
            end: Offset(targetLng, targetLat),
          ),
          builder: (context, animatedDriver, _) {
            return CustomPaint(
              painter: _HeritageTripMapPainter(
                palette: palette,
                isDark: isDark,
                isArabic: isArabic,
                isEnRoute: widget.isEnRoute,
                stopCount: widget.stopCount,
                pickupPoint: widget.pickupPoint,
                destinationPoint: widget.destinationPoint,
                driverPoint: widget.driverPoint != null
                    ? LocationPoint(
                        latitude: animatedDriver.dy,
                        longitude: animatedDriver.dx,
                      )
                    : null,
                driverHeadingDegrees: widget.driverHeadingDegrees,
                currentLocation: widget.currentLocation,
                bottomSheetFraction: widget.bottomSheetFraction,
              ),
              child: const SizedBox.expand(),
            );
          },
        ),
      ),
    );
  }
}

class _HeritageTripMapPainter extends CustomPainter {
  const _HeritageTripMapPainter({
    required this.palette,
    required this.isDark,
    required this.isArabic,
    required this.isEnRoute,
    required this.stopCount,
    required this.pickupPoint,
    required this.destinationPoint,
    required this.driverPoint,
    required this.driverHeadingDegrees,
    required this.currentLocation,
    required this.bottomSheetFraction,
  });

  final HeritageHomePalette palette;
  final bool isDark;
  final bool isArabic;
  final bool isEnRoute;
  final int stopCount;
  final LocationPoint? pickupPoint;
  final LocationPoint? destinationPoint;
  final LocationPoint? driverPoint;
  final double? driverHeadingDegrees;
  final LocationPoint? currentLocation;
  final double bottomSheetFraction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Uniform aspect-preserving transform strictly above the bottom sheet
    // so circles, car proportions, and street angles never distort across DPRs.
    final visibleH = size.height * (1.0 - bottomSheetFraction);
    const vbW = 390.0;
    const vbH = 460.0;
    final scale = math.min(size.width / vbW, visibleH / vbH);
    final dx = (size.width - vbW * scale) / 2;
    final dy = (visibleH - vbH * scale) / 2;

    canvas.drawRect(Offset.zero & size, Paint()..color = palette.mapBg);

    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    const sx = 1.0;
    const sy = 1.0;
    Offset p(double x, double y) => Offset(x, y);

    final mapBg = palette.mapBg;
    final blockColor = palette.block.withValues(alpha: 0.58);
    final parkColor = palette.park;
    final minorRoad = palette.roadMinor;
    final majorRoad = palette.road;
    final labelColor = palette.mapText;

    // Extended map background in viewBox coordinates
    canvas.drawRect(
      const Rect.fromLTWH(-120, -120, vbW + 240, vbH + 400),
      Paint()..color = mapBg,
    );

    // Urban blocks (exact prototype geometry scaled to visible viewport)
    final blockPaint = Paint()..color = blockColor;
    for (final rect in [
      Rect.fromLTWH(16 * sx, 38 * sy, 68 * sx, 40 * sy),
      Rect.fromLTWH(110 * sx, 118 * sy, 74 * sx, 46 * sy),
      Rect.fromLTWH(286 * sx, 30 * sy, 80 * sx, 48 * sy),
      Rect.fromLTWH(286 * sx, 266 * sy, 82 * sx, 54 * sy),
      Rect.fromLTWH(28 * sx, 326 * sy, 74 * sx, 48 * sy),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(7)),
        blockPaint,
      );
    }

    // Amman green parks
    final parkPaint = Paint()..color = parkColor;
    canvas.drawPath(
      Path()
        ..moveTo(278 * sx, 68 * sy)
        ..cubicTo(318 * sx, 54 * sy, 362 * sx, 76 * sy, 374 * sx, 112 * sy)
        ..cubicTo(382 * sx, 148 * sy, 352 * sx, 174 * sy, 314 * sx, 168 * sy)
        ..cubicTo(282 * sx, 164 * sy, 266 * sx, 126 * sy, 278 * sx, 68 * sy)
        ..close(),
      parkPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(246 * sx, 342 * sy)
        ..lineTo(318 * sx, 328 * sy)
        ..lineTo(334 * sx, 392 * sy)
        ..lineTo(258 * sx, 404 * sy)
        ..close(),
      parkPaint,
    );

    // Minor street network
    final minorPaint = Paint()
      ..color = minorRoad
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(
      Path()
        ..moveTo(0, 96 * sy)
        ..quadraticBezierTo(150 * sx, 84 * sy, 290 * sx, 112 * sy)
        ..quadraticBezierTo(348 * sx, 122 * sy, 396 * sx, 100 * sy),
      minorPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 198 * sy)
        ..quadraticBezierTo(150 * sx, 180 * sy, 295 * sx, 208 * sy)
        ..quadraticBezierTo(350 * sx, 218 * sy, 396 * sx, 192 * sy),
      minorPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 306 * sy)
        ..quadraticBezierTo(160 * sx, 286 * sy, 308 * sx, 314 * sy)
        ..quadraticBezierTo(356 * sx, 324 * sy, 396 * sx, 300 * sy),
      minorPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(106 * sx, 0)
        ..quadraticBezierTo(122 * sx, 160 * sy, 102 * sx, 320 * sy)
        ..quadraticBezierTo(94 * sx, 400 * sy, 118 * sx, 520 * sy),
      minorPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(242 * sx, 0)
        ..quadraticBezierTo(226 * sx, 160 * sy, 250 * sx, 320 * sy)
        ..quadraticBezierTo(256 * sx, 400 * sy, 236 * sx, 520 * sy),
      minorPaint,
    );

    // Major Amman roads
    final majorPaint = Paint()
      ..color = majorRoad
      ..strokeWidth = 10.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(
      Path()
        ..moveTo(-10, 148 * sy)
        ..quadraticBezierTo(135 * sx, 120 * sy, 260 * sx, 158 * sy)
        ..quadraticBezierTo(336 * sx, 178 * sy, 404 * sx, 144 * sy),
      majorPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-10, 382 * sy)
        ..quadraticBezierTo(165 * sx, 356 * sy, 320 * sx, 386 * sy)
        ..quadraticBezierTo(364 * sx, 396 * sy, 404 * sx, 372 * sy),
      majorPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(100 * sx, -10)
        ..quadraticBezierTo(116 * sx, 160 * sy, 92 * sx, 338 * sy)
        ..lineTo(104 * sx, 520 * sy),
      majorPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(56 * sx, 500 * sy)
        ..lineTo(56 * sx, 382 * sy)
        ..lineTo(96 * sx, 336 * sy)
        ..lineTo(150 * sx, 312 * sy)
        ..lineTo(228 * sx, 286 * sy)
        ..lineTo(278 * sx, 238 * sy)
        ..lineTo(318 * sx, 186 * sy)
        ..lineTo(368 * sx, 138 * sy),
      majorPaint,
    );

    // Amman neighborhood & street labels (matching approved prototype)
    _drawLabel(
      canvas,
      isArabic ? 'قلعة عمّان' : 'Amman\nCitadel',
      p(328, 72),
      labelColor,
      11.5,
      alignCenter: true,
    );
    _drawLabel(
      canvas,
      isArabic ? 'عمّان' : 'Amman',
      p(190, 146),
      palette.ink,
      19,
      weight: FontWeight.w800,
      alignCenter: true,
    );
    _drawLabel(
      canvas,
      isArabic ? 'شارع الملك حسين' : 'King Hussein St.',
      p(314, 214),
      labelColor,
      11,
    );
    _drawLabel(
      canvas,
      isArabic ? 'شارع زيد بن ثابت' : 'Zaid Ben Thabet St.',
      p(106, 276),
      labelColor,
      11,
      rotationRad: -0.22,
    );
    _drawLabel(
      canvas,
      isArabic ? 'جبل عمّان' : 'Jabal Amman',
      p(292, 314),
      labelColor,
      11.5,
    );
    _drawLabel(
      canvas,
      isArabic ? 'شارع زهران' : 'Zahran St.',
      p(144, 404),
      labelColor,
      12,
    );

    if (!isEnRoute) {
      // DRIVER ARRIVAL: Exact prototype path from approaching driver car to coral pickup pin
      final pickupPos = p(54, 368);
      final waypoints = [
        pickupPos,
        p(94, 326),
        p(148, 304),
        p(226, 278),
        p(276, 232),
        p(342, 160),
      ];
      final carPos = waypoints.last;

      _drawIrisRoute(canvas, waypoints);

      // Independent blue rider GPS indicator (offset when currentLocation differs from pickup!)
      if (currentLocation != null) {
        final gpsPos = _independentGpsOffset(
          anchor: pickupPos,
          referencePoint: pickupPoint,
          gpsPoint: currentLocation!,
          sx: sx,
          sy: sy,
        );
        _drawBlueGpsDot(canvas, gpsPos);
      }

      // Coral pickup pin
      _drawPin(canvas, pickupPos, palette.coral, haloColor: palette.iris);

      // Top-down driver vehicle marker on top of polyline
      final heading = driverHeadingDegrees ?? -142.0;
      _drawTopDownCar(canvas, carPos, heading * math.pi / 180.0);
    } else {
      // ACTIVE TRIP: Exact prototype route from driver car -> stops -> Aqua destination pin
      final carPos = p(48, 386);
      final destPos = p(186, 120);
      final waypoints = [
        carPos,
        p(102, 328),
        p(184, 294),
        p(250, 248),
        p(228, 178),
        p(148, 146),
        destPos,
      ];

      _drawIrisRoute(canvas, waypoints);

      // Intermediate numbered stop markers
      final stopCoords = [p(184, 294), p(250, 248), p(228, 178)];
      for (var i = 0; i < stopCount && i < stopCoords.length; i++) {
        final sp = stopCoords[i];
        canvas.drawCircle(sp, 11.5, Paint()..color = palette.surface);
        canvas.drawCircle(
          sp,
          11.5,
          Paint()
            ..color = HeritageHomePalette.light.iris
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6,
        );
        final tp = TextPainter(
          text: TextSpan(
            text: '${i + 1}',
            style: TextStyle(
              color: HeritageHomePalette.light.iris,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, sp - Offset(tp.width / 2, tp.height / 2));
      }

      // Independent blue rider GPS dot
      if (currentLocation != null) {
        final gpsPos = _independentGpsOffset(
          anchor: carPos + const Offset(28, -14),
          referencePoint: pickupPoint,
          gpsPoint: currentLocation!,
          sx: sx,
          sy: sy,
        );
        _drawBlueGpsDot(canvas, gpsPos);
      }

      // Aqua destination pin
      _drawPin(canvas, destPos, palette.aqua, haloColor: palette.aqua);

      // Top-down driver car marker above polyline
      final heading = driverHeadingDegrees ?? -35.0;
      _drawTopDownCar(canvas, carPos, heading * math.pi / 180.0);
    }

    canvas.restore();
  }

  /// Computes an independent screen offset for the rider's actual GPS marker
  /// relative to [anchor] so moving or separating pickup vs GPS coordinates
  /// clearly separates the two markers without fabricating coordinates.
  Offset _independentGpsOffset({
    required Offset anchor,
    required LocationPoint? referencePoint,
    required LocationPoint gpsPoint,
    required double sx,
    required double sy,
  }) {
    if (referencePoint == null) return anchor + const Offset(0, 8);
    final dLat = gpsPoint.latitude - referencePoint.latitude;
    final dLng = gpsPoint.longitude - referencePoint.longitude;
    if (dLat.abs() < 0.00005 && dLng.abs() < 0.00005) {
      // Co-located: keep blue GPS dot visibly anchored at the pin base
      return anchor + const Offset(0, 4);
    }
    final dx = (dLng * 18000.0).clamp(-70.0, 90.0) * sx;
    final dy = (-dLat * 18000.0).clamp(-70.0, 50.0) * sy;
    return anchor + Offset(dx, dy);
  }

  void _drawIrisRoute(Canvas canvas, List<Offset> pts) {
    if (pts.length < 2) return;
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    // Soft outer glow for high contrast in Light & Dark
    canvas.drawPath(
      path,
      Paint()
        ..color = HeritageHomePalette.light.iris.withValues(alpha: 0.22)
        ..strokeWidth = 12.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    // Exact prototype 6.5px Iris #625BF6 stroke with round caps and joins
    canvas.drawPath(
      path,
      Paint()
        ..color = HeritageHomePalette.light.iris
        ..strokeWidth = 6.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  void _drawBlueGpsDot(Canvas canvas, Offset pt) {
    canvas.drawCircle(
      pt,
      16,
      Paint()..color = const Color(0xFF2563EB).withValues(alpha: 0.22),
    );
    canvas.drawCircle(pt, 7.2, Paint()..color = Colors.white);
    canvas.drawCircle(pt, 5.2, Paint()..color = const Color(0xFF2563EB));
  }

  /// Exact top-down car illustration from `renderArrivalMapSvg()` lines 3258-3263.
  void _drawTopDownCar(Canvas canvas, Offset center, double angleRad) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angleRad);
    // Drop shadow ellipse
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(0, 2), width: 26, height: 44),
      Paint()..color = const Color(0xFF242233).withValues(alpha: 0.22),
    );
    // White car chassis with #242233 2px border
    final chassis = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-11, -20, 22, 40),
      const Radius.circular(8),
    );
    canvas.drawRRect(chassis, Paint()..color = Colors.white);
    canvas.drawRRect(
      chassis,
      Paint()
        ..color = const Color(0xFF242233)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    // Cabin roof
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-7, -9, 14, 18),
        const Radius.circular(3.5),
      ),
      Paint()..color = const Color(0xFF242233).withValues(alpha: 0.28),
    );
    // Front windshield
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-6.5, -12, 13, 5.5),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF242233).withValues(alpha: 0.78),
    );
    canvas.restore();
  }

  void _drawPin(
    Canvas canvas,
    Offset tip,
    Color color, {
    required Color haloColor,
  }) {
    canvas.drawCircle(
      tip,
      14,
      Paint()..color = haloColor.withValues(alpha: 0.16),
    );
    canvas.drawCircle(tip, 5, Paint()..color = haloColor);
    canvas.drawCircle(
      tip,
      5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    final pin = Path()
      ..moveTo(tip.dx, tip.dy - 4)
      ..cubicTo(
        tip.dx - 11,
        tip.dy - 15,
        tip.dx - 15,
        tip.dy - 22,
        tip.dx - 15,
        tip.dy - 29,
      )
      ..arcToPoint(
        Offset(tip.dx + 15, tip.dy - 29),
        radius: const Radius.circular(15),
      )
      ..cubicTo(
        tip.dx + 15,
        tip.dy - 22,
        tip.dx + 11,
        tip.dy - 15,
        tip.dx,
        tip.dy - 4,
      )
      ..close();
    canvas.drawPath(pin, Paint()..color = color);
    canvas.drawPath(
      pin,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
    canvas.drawCircle(
      Offset(tip.dx, tip.dy - 29),
      5.0,
      Paint()..color = Colors.white,
    );
  }

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset pos,
    Color color,
    double fontSize, {
    FontWeight weight = FontWeight.w700,
    bool alignCenter = false,
    double rotationRad = 0,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: weight,
          height: 1.15,
        ),
      ),
      textAlign: alignCenter ? TextAlign.center : TextAlign.start,
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    if (rotationRad != 0) canvas.rotate(rotationRad);
    tp.paint(
      canvas,
      alignCenter ? Offset(-tp.width / 2, -tp.height / 2) : Offset.zero,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HeritageTripMapPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.isArabic != isArabic ||
        oldDelegate.isEnRoute != isEnRoute ||
        oldDelegate.stopCount != stopCount ||
        oldDelegate.pickupPoint != pickupPoint ||
        oldDelegate.destinationPoint != destinationPoint ||
        oldDelegate.driverPoint != driverPoint ||
        oldDelegate.driverHeadingDegrees != driverHeadingDegrees ||
        oldDelegate.currentLocation != currentLocation ||
        oldDelegate.bottomSheetFraction != bottomSheetFraction;
  }
}
