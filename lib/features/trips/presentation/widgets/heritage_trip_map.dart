import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Deterministic aspect-preserving geographic-to-viewport projector shared by
/// pickup, destination, intermediate stops, driver position, rider GPS, and
/// sourced route geometry so every marker uses the exact same transformation.
class HeritageGeoProjector {
  HeritageGeoProjector._({
    required this.hasCoordinates,
    required this.viewport,
    required double centerLat,
    required double centerLng,
    required double cosCenterLat,
    required double scale,
  })  : _centerLat = centerLat,
        _centerLng = centerLng,
        _cosCenterLat = cosCenterLat,
        _scale = scale;

  factory HeritageGeoProjector.fromPoints({
    required Iterable<LocationPoint> points,
    required Rect viewport,
    double minSpanDegrees = 0.008,
  }) {
    final list = points.toList(growable: false);
    if (list.isEmpty || viewport.isEmpty) {
      return HeritageGeoProjector._(
        hasCoordinates: false,
        viewport: viewport,
        centerLat: 0,
        centerLng: 0,
        cosCenterLat: 1,
        scale: 1,
      );
    }

    var minLat = list.first.latitude;
    var maxLat = list.first.latitude;
    var minLng = list.first.longitude;
    var maxLng = list.first.longitude;
    for (final pt in list.skip(1)) {
      if (pt.latitude < minLat) minLat = pt.latitude;
      if (pt.latitude > maxLat) maxLat = pt.latitude;
      if (pt.longitude < minLng) minLng = pt.longitude;
      if (pt.longitude > maxLng) maxLng = pt.longitude;
    }

    final centerLat = (minLat + maxLat) / 2.0;
    final centerLng = (minLng + maxLng) / 2.0;
    final cosCenterLat =
        math.cos(centerLat * math.pi / 180.0).abs().clamp(0.1, 1.0);

    final spanX = math.max((maxLng - minLng) * cosCenterLat, minSpanDegrees);
    final spanY = math.max(maxLat - minLat, minSpanDegrees);
    final scale = math.min(viewport.width / spanX, viewport.height / spanY);

    return HeritageGeoProjector._(
      hasCoordinates: true,
      viewport: viewport,
      centerLat: centerLat,
      centerLng: centerLng,
      cosCenterLat: cosCenterLat,
      scale: scale,
    );
  }

  final bool hasCoordinates;
  final Rect viewport;
  final double _centerLat;
  final double _centerLng;
  final double _cosCenterLat;
  final double _scale;

  /// Projects a geographic [point] into [viewport] coordinates (north is up).
  Offset project(LocationPoint point) {
    final dx = (point.longitude - _centerLng) * _cosCenterLat * _scale;
    final dy = -(point.latitude - _centerLat) * _scale;
    return Offset(
      viewport.center.dx + dx,
      viewport.center.dy + dy,
    );
  }
}

/// Offline Heritage Amman map fallback for Driver Arrival and Active Trip.
///
/// Faithfully translates `renderArrivalMapSvg()` from approved prototype
/// checkpoint `4badc883599cb092c8fce4782f16a975bceccf98` while projecting
/// verified geographic coordinates (pickup, destination, stops, driver, rider
/// GPS, and sourced route geometry) through a single shared
/// [HeritageGeoProjector] strictly above [bottomSheetFraction].
///
/// Strictly an offline fallback when Google Maps is unavailable. Supports
/// pinch-to-zoom and panning via [InteractiveViewer] (no +/− zoom buttons).
class HeritageTripMap extends StatefulWidget {
  const HeritageTripMap({
    super.key,
    required this.isEnRoute,
    this.stopCount = 0,
    this.stopPoints = const <LocationPoint>[],
    this.stopNumbers,
    this.routeGeometry,
    this.pickupPoint,
    this.destinationPoint,
    this.driverPoint,
    this.driverHeadingDegrees,
    this.currentLocation,
    this.bottomSheetFraction = 0.40,
    this.recenterTrigger = 0,
    this.showSchematicLabels = true,
    this.animateDriverPosition = true,
  });

  final bool isEnRoute;
  final int stopCount;
  final List<LocationPoint> stopPoints;
  final List<int>? stopNumbers;

  /// Actual sourced route polyline geometry. When null or fewer than 2 points,
  /// no fabricated route polyline is rendered.
  final List<LocationPoint>? routeGeometry;
  final LocationPoint? pickupPoint;
  final LocationPoint? destinationPoint;
  final LocationPoint? driverPoint;
  final double? driverHeadingDegrees;
  final LocationPoint? currentLocation;
  final double bottomSheetFraction;
  final int recenterTrigger;
  final bool showSchematicLabels;
  final bool animateDriverPosition;

  /// Exposes the exact geographic projection used by the fallback painter so
  /// layout calculations and tests share the same coordinate transform.
  static HeritageGeoProjector buildProjector({
    required Size canvasSize,
    required double bottomSheetFraction,
    LocationPoint? pickupPoint,
    LocationPoint? destinationPoint,
    List<LocationPoint> stopPoints = const <LocationPoint>[],
    LocationPoint? driverPoint,
    LocationPoint? currentLocation,
    List<LocationPoint>? routeGeometry,
  }) {
    const vbW = 390.0;
    const vbH = 460.0;
    final visibleH = canvasSize.height * (1.0 - bottomSheetFraction);
    final scale = math.min(canvasSize.width / vbW, visibleH / vbH);
    final dx = (canvasSize.width - vbW * scale) / 2;
    final dy = (visibleH - vbH * scale) / 2;

    const viewBoxContentRect = Rect.fromLTRB(44, 76, 346, 396);
    final screenViewport = Rect.fromLTRB(
      dx + viewBoxContentRect.left * scale,
      dy + viewBoxContentRect.top * scale,
      dx + viewBoxContentRect.right * scale,
      dy + viewBoxContentRect.bottom * scale,
    );

    final anchors = <LocationPoint>[
      if (pickupPoint != null) pickupPoint,
      if (destinationPoint != null) destinationPoint,
      ...stopPoints,
      if (driverPoint != null) driverPoint,
      if (currentLocation != null) currentLocation,
      if (routeGeometry != null) ...routeGeometry,
    ];
    return HeritageGeoProjector.fromPoints(
      points: anchors,
      viewport: screenViewport,
    );
  }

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
          duration: widget.animateDriverPosition
              ? const Duration(milliseconds: 550)
              : Duration.zero,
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
                showSchematicLabels: widget.showSchematicLabels,
                isEnRoute: widget.isEnRoute,
                stopCount: widget.stopCount,
                stopPoints: widget.stopPoints,
                stopNumbers: widget.stopNumbers,
                routeGeometry: widget.routeGeometry,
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
    required this.showSchematicLabels,
    required this.isEnRoute,
    required this.stopCount,
    required this.stopPoints,
    this.stopNumbers,
    required this.routeGeometry,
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
  final bool showSchematicLabels;
  final bool isEnRoute;
  final int stopCount;
  final List<LocationPoint> stopPoints;
  final List<int>? stopNumbers;
  final List<LocationPoint>? routeGeometry;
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

    if (showSchematicLabels) {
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
    }

    // Shared geographic projection for all markers and sourced route geometry
    // within the visible map viewport above the bottom sheet.
    const geoViewport = Rect.fromLTRB(44, 76, 346, 396);
    final geoAnchors = <LocationPoint>[
      if (pickupPoint != null) pickupPoint!,
      if (destinationPoint != null) destinationPoint!,
      ...stopPoints,
      if (driverPoint != null) driverPoint!,
      if (currentLocation != null) currentLocation!,
      if (routeGeometry != null) ...routeGeometry!,
    ];
    final projector = HeritageGeoProjector.fromPoints(
      points: geoAnchors,
      viewport: geoViewport,
    );

    if (projector.hasCoordinates) {
      // Draw route geometry ONLY when backed by actual sourced route points.
      // Never fabricate a decorative driver-to-pickup or active-trip polyline.
      if (routeGeometry != null && routeGeometry!.length >= 2) {
        final projectedRoute =
            routeGeometry!.map(projector.project).toList(growable: false);
        _drawIrisRoute(canvas, projectedRoute);
      }

      // Independent blue rider GPS dot projected in the exact same coordinate space.
      if (currentLocation != null) {
        _drawBlueGpsDot(canvas, projector.project(currentLocation!));
      }

      // Coral pickup pin (arrival or when pickup coordinate is supplied).
      if (pickupPoint != null) {
        _drawPin(
          canvas,
          projector.project(pickupPoint!),
          palette.coral,
          haloColor: palette.coral,
        );
      }

      // Aqua destination pin shown consistently across phases.
      if (destinationPoint != null) {
        _drawPin(
          canvas,
          projector.project(destinationPoint!),
          palette.aqua,
          haloColor: palette.aqua,
          isDestination: true,
        );
      }

      // Intermediate numbered stops using actual projected stop coordinates.
      for (var i = 0; i < stopPoints.length; i++) {
        final sp = projector.project(stopPoints[i]);
        final badgeNumber = (stopNumbers != null && i < stopNumbers!.length)
            ? stopNumbers![i]
            : (i + 1);
        canvas.drawCircle(sp, 11.5, Paint()..color = palette.surface);
        canvas.drawCircle(
          sp,
          11.5,
          Paint()
            ..color = palette.iris
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6,
        );
        final tp = TextPainter(
          text: TextSpan(
            text: '$badgeNumber',
            style: TextStyle(
              fontFamily: isArabic
                  ? AppTextStyles.arabicFontFamily
                  : AppTextStyles.fontFamily,
              fontFamilyFallback: AppTextStyles.fontFamilyFallback,
              color: palette.iris,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, sp - Offset(tp.width / 2, tp.height / 2));
      }

      // Verified top-down driver vehicle marker ONLY when a verified driverPoint
      // is supplied — projected from its actual geographic coordinates.
      if (driverPoint != null) {
        final carPos = projector.project(driverPoint!);
        final heading = driverHeadingDegrees ?? (isEnRoute ? -35.0 : -142.0);
        _drawTopDownCar(canvas, carPos, heading * math.pi / 180.0);
      }
    }

    canvas.restore();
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
        ..color = palette.iris.withValues(alpha: 0.22)
        ..strokeWidth = 12.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    // Exact prototype 6.5px Iris stroke with round caps and joins
    canvas.drawPath(
      path,
      Paint()
        ..color = palette.iris
        ..strokeWidth = 6.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  void _drawBlueGpsDot(Canvas canvas, Offset pt) {
    const googleBlue = Color(0xFF1A73E8);
    canvas.drawCircle(
      pt,
      16,
      Paint()..color = googleBlue.withValues(alpha: 0.22),
    );
    canvas.drawCircle(pt, 7.2, Paint()..color = Colors.white);
    canvas.drawCircle(pt, 5.2, Paint()..color = googleBlue);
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
    bool isDestination = false,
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
    final corePaint = Paint()..color = Colors.white;
    final coreCenter = Offset(tip.dx, tip.dy - 29);
    if (isDestination) {
      canvas.save();
      canvas.translate(coreCenter.dx, coreCenter.dy);
      canvas.rotate(math.pi / 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-4.6, -4.6, 9.2, 9.2),
          const Radius.circular(2.0),
        ),
        corePaint,
      );
      canvas.restore();
    } else {
      canvas.drawCircle(coreCenter, 5.0, corePaint);
    }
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
          fontFamily: isArabic
              ? AppTextStyles.arabicFontFamily
              : AppTextStyles.fontFamily,
          fontFamilyFallback: AppTextStyles.fontFamilyFallback,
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
        oldDelegate.showSchematicLabels != showSchematicLabels ||
        oldDelegate.isEnRoute != isEnRoute ||
        oldDelegate.stopCount != stopCount ||
        oldDelegate.stopPoints != stopPoints ||
        oldDelegate.stopNumbers != stopNumbers ||
        oldDelegate.routeGeometry != routeGeometry ||
        oldDelegate.pickupPoint != pickupPoint ||
        oldDelegate.destinationPoint != destinationPoint ||
        oldDelegate.driverPoint != driverPoint ||
        oldDelegate.driverHeadingDegrees != driverHeadingDegrees ||
        oldDelegate.currentLocation != currentLocation ||
        oldDelegate.bottomSheetFraction != bottomSheetFraction;
  }
}
