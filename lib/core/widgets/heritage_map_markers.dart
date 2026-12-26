import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Tasteful Heritage Midnight dark Google Maps JSON style harmonized with
/// `HeritageHomePalette.dark` (`#19162B` land/geometry, `#231F3D` local roads,
/// `#2E2852` arterial/highway fill with `#3A3364` strokes, `#121024` water,
/// `#1E1B33` parks/POI, soft `#B6B1CC` primary labels, `#7E7899` secondary
/// labels, and reduced transit/POI clutter).
const String kHeritageMidnightMapStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#19162B"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#B6B1CC"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#19162B"}]},
  {"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#B6B1CC"}]},
  {"featureType":"administrative.neighborhood","elementType":"labels.text.fill","stylers":[{"color":"#7E7899"}]},
  {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#1E1B33"}]},
  {"featureType":"poi","elementType":"labels.text.fill","stylers":[{"color":"#7E7899"}]},
  {"featureType":"poi","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.business","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#1E1B33"}]},
  {"featureType":"poi.park","elementType":"labels.text.fill","stylers":[{"color":"#7E7899"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#231F3D"}]},
  {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#1E1B33"}]},
  {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#7E7899"}]},
  {"featureType":"road.arterial","elementType":"geometry.fill","stylers":[{"color":"#2E2852"}]},
  {"featureType":"road.arterial","elementType":"geometry.stroke","stylers":[{"color":"#3A3364"}]},
  {"featureType":"road.arterial","elementType":"labels.text.fill","stylers":[{"color":"#B6B1CC"}]},
  {"featureType":"road.highway","elementType":"geometry.fill","stylers":[{"color":"#2E2852"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#3A3364"}]},
  {"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#B6B1CC"}]},
  {"featureType":"road.highway.controlled_access","elementType":"geometry.fill","stylers":[{"color":"#2E2852"}]},
  {"featureType":"road.highway.controlled_access","elementType":"geometry.stroke","stylers":[{"color":"#3A3364"}]},
  {"featureType":"transit","stylers":[{"visibility":"off"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#121024"}]},
  {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#7E7899"}]}
]
''';

/// Unified 2-color Heritage Google Maps marker icons:
/// - Pickup: Terracotta Coral teardrop with circular core
/// - Destination: Oasis Teal teardrop with rounded-square core
/// - Stops (1..5): White circle with Iris ring and bold stop number
/// - Driver car: Top-down white sedan with dark ink outline & Iris cabin
@immutable
class HeritageMapMarkerBundle {
  const HeritageMapMarkerBundle({
    required this.pickupPin,
    required this.destinationPin,
    required this.driverCar,
    required this.driverIdleCar,
    required this.stopPins,
  });

  /// Safe fallback bundle used before rasterization finishes or in headless
  /// test environments where image encoding is unavailable.
  static final HeritageMapMarkerBundle fallback = HeritageMapMarkerBundle(
    pickupPin: BitmapDescriptor.defaultMarker,
    destinationPin: BitmapDescriptor.defaultMarker,
    driverCar: BitmapDescriptor.defaultMarker,
    driverIdleCar: BitmapDescriptor.defaultMarker,
    stopPins: List<BitmapDescriptor>.filled(
      5,
      BitmapDescriptor.defaultMarker,
    ),
  );

  final BitmapDescriptor pickupPin;
  final BitmapDescriptor destinationPin;
  final BitmapDescriptor driverCar;
  final BitmapDescriptor driverIdleCar;
  final List<BitmapDescriptor> stopPins;

  /// Returns the numbered Iris stop marker for 1-based [number] (clamped 1..5).
  BitmapDescriptor stopPin(int number) {
    if (stopPins.isEmpty) return BitmapDescriptor.defaultMarker;
    final index = (number - 1).clamp(0, stopPins.length - 1);
    return stopPins[index];
  }
}

/// DPR-aware, cached rasterizer for Heritage Google Maps markers.
class HeritageMapMarkers {
  const HeritageMapMarkers._();

  static final Map<(int, bool), HeritageMapMarkerBundle> _cache = {};
  static final Map<int, BitmapDescriptor> _blueDotCache = {};

  /// Loads and caches a DPR-aware Google-Maps-style current-location blue dot
  /// (`#1A73E8` fill, crisp white ring, soft 20% halo, subtle upward directional
  /// heading beam/cone) anchored at `(0.5, 0.5)`.
  ///
  /// Falls back to an azure marker descriptor if bitmap encoding fails (for
  /// example, in headless widget tests).
  static Future<BitmapDescriptor> currentLocationBlueDot(
    double devicePixelRatio,
  ) async {
    final effectiveDpr = devicePixelRatio.clamp(2.0, 4.0);
    final cacheKey = effectiveDpr.round();
    final existing = _blueDotCache[cacheKey];
    if (existing != null) return existing;

    try {
      final descriptor = await _renderBlueDotWithHeading(dpr: effectiveDpr);
      _blueDotCache[cacheKey] = descriptor;
      return descriptor;
    } on Object {
      return BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure);
    }
  }

  /// Returns a previously cached marker bundle synchronously if available.
  static HeritageMapMarkerBundle? cached(
    double dpr, {
    required bool isDark,
  }) {
    final effectiveDpr = dpr.clamp(2.0, 4.0);
    return _cache[(effectiveDpr.round(), isDark)];
  }

  /// Loads and caches the Heritage marker bundle for [dpr] and [isDark].
  /// Falls back gracefully to [HeritageMapMarkerBundle.fallback] if bitmap
  /// encoding fails (for example, in widget tests).
  static Future<HeritageMapMarkerBundle> load(
    double dpr, {
    required bool isDark,
  }) async {
    final effectiveDpr = dpr.clamp(2.0, 4.0);
    final cacheKey = (effectiveDpr.round(), isDark);
    final existing = _cache[cacheKey];
    if (existing != null) return existing;

    final palette =
        isDark ? HeritageHomePalette.dark : HeritageHomePalette.light;

    try {
      final pickupFuture = _renderPin(
        dpr: effectiveDpr,
        color: palette.coral,
        isDestination: false,
      );
      final destinationFuture = _renderPin(
        dpr: effectiveDpr,
        color: palette.aqua,
        isDestination: true,
      );
      final driverCarFuture = _renderDriverCar(
        dpr: effectiveDpr,
        cabinColor: palette.iris,
        outlineColor: const Color(0xFF242233),
        headlightColor: const Color(0xFFFFF6D6),
        taillightColor: palette.coral,
        idle: false,
      );
      final driverIdleCarFuture = _renderDriverCar(
        dpr: effectiveDpr,
        cabinColor: const Color(0xFF686578),
        outlineColor: const Color(0xFF4A475A),
        headlightColor: const Color(0xFFEAE8EF),
        taillightColor: const Color(0xFF9E99AB),
        idle: true,
      );
      final stopFutures = [
        for (var i = 1; i <= 5; i++)
          _renderStopMarker(
            dpr: effectiveDpr,
            number: i,
            irisColor: palette.iris,
            isDark: isDark,
          ),
      ];

      final bundle = HeritageMapMarkerBundle(
        pickupPin: await pickupFuture,
        destinationPin: await destinationFuture,
        driverCar: await driverCarFuture,
        driverIdleCar: await driverIdleCarFuture,
        stopPins: await Future.wait(stopFutures),
      );
      _cache[cacheKey] = bundle;
      return bundle;
    } on Object {
      return HeritageMapMarkerBundle.fallback;
    }
  }

  /// Renders a 36x46 logical teardrop pin anchored at (0.5, 1.0).
  /// Pickup uses a circular white core; Destination uses a rounded-square/
  /// diamond white core for colorblind clarity.
  static Future<BitmapDescriptor> _renderPin({
    required double dpr,
    required Color color,
    required bool isDestination,
  }) async {
    const logicalW = 36.0;
    const logicalH = 46.0;
    final physW = (logicalW * dpr).round();
    final physH = (logicalH * dpr).round();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, physW.toDouble(), physH.toDouble()),
    );
    canvas.scale(dpr, dpr);

    const tip = Offset(logicalW / 2, logicalH - 3.0);
    const center = Offset(logicalW / 2, 16.5);
    const r = 13.0;

    // Ground halo & contact shadow right at the pin tip.
    canvas.drawOval(
      Rect.fromCenter(center: tip, width: 18, height: 6.5),
      Paint()
        ..isAntiAlias = true
        ..color = color.withValues(alpha: 0.24),
    );
    canvas.drawOval(
      Rect.fromCenter(center: tip, width: 9.5, height: 3.4),
      Paint()
        ..isAntiAlias = true
        ..color = color.withValues(alpha: 0.40),
    );

    // Build crisp teardrop silhouette.
    final path = Path();
    path.moveTo(tip.dx, tip.dy);
    path.cubicTo(
      tip.dx - 2.5,
      tip.dy - 8.5,
      center.dx - r,
      center.dy + 9.0,
      center.dx - r,
      center.dy,
    );
    path.arcToPoint(
      Offset(center.dx + r, center.dy),
      radius: const Radius.circular(r),
      clockwise: true,
    );
    path.cubicTo(
      center.dx + r,
      center.dy + 9.0,
      tip.dx + 2.5,
      tip.dy - 8.5,
      tip.dx,
      tip.dy,
    );
    path.close();

    // Subtle elevation shadow behind the pin body.
    canvas.save();
    canvas.translate(0, 1.4);
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..color = const Color(0xFF242233).withValues(alpha: 0.18),
    );
    canvas.restore();

    // Solid color body.
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..color = color
        ..style = PaintingStyle.fill,
    );

    // Crisp 2.4px white outer border.
    canvas.drawPath(
      path,
      Paint()
        ..isAntiAlias = true
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Distinct inner core: circle for Pickup, rounded-square diamond for Destination.
    final corePaint = Paint()
      ..isAntiAlias = true
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    if (isDestination) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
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
      canvas.drawCircle(center, 5.1, corePaint);
    }

    return _encodeToBitmapDescriptor(
      recorder: recorder,
      physW: physW,
      physH: physH,
      dpr: dpr,
      logicalW: logicalW,
      logicalH: logicalH,
    );
  }

  /// Renders a 28x28 logical numbered Iris stop marker anchored at (0.5, 0.5).
  static Future<BitmapDescriptor> _renderStopMarker({
    required double dpr,
    required int number,
    required Color irisColor,
    required bool isDark,
  }) async {
    const logicalSize = 28.0;
    final physSize = (logicalSize * dpr).round();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, physSize.toDouble(), physSize.toDouble()),
    );
    canvas.scale(dpr, dpr);

    const center = Offset(logicalSize / 2, logicalSize / 2);
    const radius = 10.6;

    // Soft contact shadow.
    canvas.drawCircle(
      Offset(center.dx, center.dy + 1.2),
      radius + 0.8,
      Paint()
        ..isAntiAlias = true
        ..color =
            const Color(0xFF242233).withValues(alpha: isDark ? 0.36 : 0.18),
    );

    // Surface fill in dark mode (harmonized with HeritageTripMap); crisp white in light mode.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..isAntiAlias = true
        ..color = isDark ? HeritageHomePalette.dark.surface : Colors.white,
    );

    // Iris 2.5px ring.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..isAntiAlias = true
        ..color = irisColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    // Bold centered stop number.
    final textPainter = TextPainter(
      text: TextSpan(
        text: '$number',
        style: TextStyle(
          fontFamily: AppTextStyles.fontFamily,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: isDark ? Colors.white : HeritageHomePalette.light.ink,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
    textPainter.paint(
      canvas,
      Offset(
        center.dx - textPainter.width / 2,
        center.dy - textPainter.height / 2,
      ),
    );

    return _encodeToBitmapDescriptor(
      recorder: recorder,
      physW: physSize,
      physH: physSize,
      dpr: dpr,
      logicalW: logicalSize,
      logicalH: logicalSize,
    );
  }

  /// Renders a 32x52 logical top-down sedan anchored at (0.5, 0.5).
  static Future<BitmapDescriptor> _renderDriverCar({
    required double dpr,
    required Color cabinColor,
    required Color outlineColor,
    required Color headlightColor,
    required Color taillightColor,
    required bool idle,
  }) async {
    const logicalW = 32.0;
    const logicalH = 52.0;
    final physW = (logicalW * dpr).round();
    final physH = (logicalH * dpr).round();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, physW.toDouble(), physH.toDouble()),
    );
    canvas.scale(dpr, dpr);
    canvas.translate(logicalW / 2, logicalH / 2);

    // Soft ground shadow.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-11.2, -19.2, 22.4, 41.2),
        const Radius.circular(8.5),
      ),
      Paint()
        ..isAntiAlias = true
        ..color = const Color(0xFF242233).withValues(alpha: idle ? 0.16 : 0.24),
    );

    // Subtle side mirrors.
    final mirrorPaint = Paint()
      ..isAntiAlias = true
      ..color = outlineColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-12.6, -7.8, 3.2, 4.4),
        const Radius.circular(1.3),
      ),
      mirrorPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(9.4, -7.8, 3.2, 4.4),
        const Radius.circular(1.3),
      ),
      mirrorPaint,
    );

    // Tapered sedan body silhouette (front points north / -Y).
    final chassis = RRect.fromRectAndCorners(
      const Rect.fromLTWH(-10.2, -20.5, 20.4, 41.0),
      topLeft: const Radius.circular(8.2),
      topRight: const Radius.circular(8.2),
      bottomLeft: const Radius.circular(6.4),
      bottomRight: const Radius.circular(6.4),
    );

    canvas.drawRRect(
      chassis,
      Paint()
        ..isAntiAlias = true
        ..color = idle ? const Color(0xFFF3F2F6) : Colors.white,
    );

    // Crisp dark ink outline.
    canvas.drawRRect(
      chassis,
      Paint()
        ..isAntiAlias = true
        ..color = outlineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Subtle hood crease lines for unmistakable front orientation.
    final hoodPaint = Paint()
      ..isAntiAlias = true
      ..color = outlineColor.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
        const Offset(-5.5, -18.0), const Offset(-6.2, -11.5), hoodPaint);
    canvas.drawLine(
        const Offset(5.5, -18.0), const Offset(6.2, -11.5), hoodPaint);

    // Front windshield (Iris accent).
    final windshield = Path()
      ..moveTo(-7.2, -10.8)
      ..quadraticBezierTo(0, -13.0, 7.2, -10.8)
      ..lineTo(6.1, -4.6)
      ..quadraticBezierTo(0, -5.8, -6.1, -4.6)
      ..close();
    canvas.drawPath(
      windshield,
      Paint()
        ..isAntiAlias = true
        ..color = cabinColor,
    );

    // Subtle glare stripe on windshield.
    canvas.drawLine(
      const Offset(-4.5, -9.8),
      const Offset(-1.5, -6.0),
      Paint()
        ..isAntiAlias = true
        ..color = Colors.white.withValues(alpha: 0.34)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round,
    );

    // Roof panel with subtle Iris tint.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-6.3, -4.2, 12.6, 13.0),
        const Radius.circular(3.0),
      ),
      Paint()
        ..isAntiAlias = true
        ..color = idle ? const Color(0xFFE7E5EE) : const Color(0xFFF6F5FF),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-6.3, -4.2, 12.6, 13.0),
        const Radius.circular(3.0),
      ),
      Paint()
        ..isAntiAlias = true
        ..color = cabinColor.withValues(alpha: idle ? 0.38 : 0.48)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );

    // Rear window (Iris accent).
    final rearWindow = Path()
      ..moveTo(-5.8, 9.6)
      ..quadraticBezierTo(0, 10.6, 5.8, 9.6)
      ..lineTo(6.7, 14.0)
      ..quadraticBezierTo(0, 15.2, -6.7, 14.0)
      ..close();
    canvas.drawPath(
      rearWindow,
      Paint()
        ..isAntiAlias = true
        ..color = cabinColor.withValues(alpha: 0.88),
    );

    // Crisp front headlights.
    final headlightPaint = Paint()
      ..isAntiAlias = true
      ..color = headlightColor;
    final headlightOutline = Paint()
      ..isAntiAlias = true
      ..color = cabinColor.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    for (final rect in const [
      Rect.fromLTWH(-8.1, -19.2, 4.4, 2.5),
      Rect.fromLTWH(3.7, -19.2, 4.4, 2.5),
    ]) {
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(1.2));
      canvas.drawRRect(rr, headlightPaint);
      canvas.drawRRect(rr, headlightOutline);
    }

    // Subtle taillights so front vs rear is unambiguous.
    final taillightPaint = Paint()
      ..isAntiAlias = true
      ..color = taillightColor.withValues(alpha: idle ? 0.55 : 0.92);
    for (final rect in const [
      Rect.fromLTWH(-7.8, 18.2, 3.8, 1.5),
      Rect.fromLTWH(4.0, 18.2, 3.8, 1.5),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(0.8)),
        taillightPaint,
      );
    }

    return _encodeToBitmapDescriptor(
      recorder: recorder,
      physW: physW,
      physH: physH,
      dpr: dpr,
      logicalW: logicalW,
      logicalH: logicalH,
    );
  }

  /// Renders a 48x48 logical Google-Maps-style blue location dot with a soft
  /// directional heading beam/cone pointing upward (north / -Y), anchored at
  /// `(0.5, 0.5)`.
  static Future<BitmapDescriptor> _renderBlueDotWithHeading({
    required double dpr,
  }) async {
    const logicalSize = 48.0;
    const blue = Color(0xFF1A73E8);
    final physSize = (logicalSize * dpr).round();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, physSize.toDouble(), physSize.toDouble()),
    );
    canvas.scale(dpr, dpr);

    const center = Offset(logicalSize / 2, logicalSize / 2);

    // Subtle soft directional heading beam/cone pointing upward (north / -Y).
    const coneRadius = 21.0;
    const coneStartAngle = -math.pi / 2 - (32 * math.pi / 180);
    const coneSweepAngle = 64 * math.pi / 180;
    final conePath = Path()
      ..moveTo(center.dx, center.dy)
      ..arcTo(
        Rect.fromCircle(center: center, radius: coneRadius),
        coneStartAngle,
        coneSweepAngle,
        false,
      )
      ..close();
    canvas.drawPath(
      conePath,
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.radial(
          center,
          coneRadius,
          [
            blue.withValues(alpha: 0.36),
            blue.withValues(alpha: 0.14),
            blue.withValues(alpha: 0.0),
          ],
          const [0.0, 0.58, 1.0],
        ),
    );

    // Soft translucent 20% blue accuracy halo around the dot.
    canvas.drawCircle(
      center,
      11.5,
      Paint()
        ..isAntiAlias = true
        ..color = blue.withValues(alpha: 0.20),
    );

    // Subtle contact shadow under the white ring.
    canvas.drawCircle(
      Offset(center.dx, center.dy + 0.7),
      8.6,
      Paint()
        ..isAntiAlias = true
        ..color = const Color(0xFF000000).withValues(alpha: 0.16),
    );

    // Crisp white outer ring.
    canvas.drawCircle(
      center,
      8.2,
      Paint()
        ..isAntiAlias = true
        ..color = Colors.white,
    );

    // Google Maps blue core dot.
    canvas.drawCircle(
      center,
      6.0,
      Paint()
        ..isAntiAlias = true
        ..color = blue,
    );

    return _encodeToBitmapDescriptor(
      recorder: recorder,
      physW: physSize,
      physH: physSize,
      dpr: dpr,
      logicalW: logicalSize,
      logicalH: logicalSize,
    );
  }

  static Future<BitmapDescriptor> _encodeToBitmapDescriptor({
    required ui.PictureRecorder recorder,
    required int physW,
    required int physH,
    required double dpr,
    required double logicalW,
    required double logicalH,
  }) async {
    final picture = recorder.endRecording();
    ui.Image? image;
    try {
      image = await picture.toImage(physW, physH);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Failed to encode map marker image to PNG bytes.');
      }
      return BitmapDescriptor.bytes(
        byteData.buffer.asUint8List(),
        imagePixelRatio: dpr,
        width: logicalW,
        height: logicalH,
      );
    } finally {
      image?.dispose();
      picture.dispose();
    }
  }
}

/// Builds a double-layer Iris route polyline (soft outer halo + crisp rounded
/// line) matching the Heritage map language.
Set<Polyline> buildHeritageRoutePolylines({
  required List<LocationPoint> geometry,
  required Color routeColor,
  String polylineIdPrefix = 'heritage-route',
  int zIndex = 1,
}) {
  if (geometry.length < 2) return const <Polyline>{};
  final points = [
    for (final pt in geometry) LatLng(pt.latitude, pt.longitude),
  ];
  return <Polyline>{
    Polyline(
      polylineId: PolylineId('$polylineIdPrefix-halo'),
      points: points,
      color: routeColor.withValues(alpha: 0.24),
      width: 11,
      jointType: JointType.round,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      zIndex: zIndex,
    ),
    Polyline(
      polylineId: PolylineId(polylineIdPrefix),
      points: points,
      color: routeColor,
      width: 6,
      jointType: JointType.round,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      zIndex: zIndex + 1,
    ),
  };
}

/// Consistent 2-color endpoint dot matching the Heritage map pins:
/// - Pickup: Terracotta Coral circle with soft Coral ring
/// - Destination: Oasis Teal rounded square with soft Teal ring
class HeritageRoutePointDot extends StatelessWidget {
  const HeritageRoutePointDot({
    super.key,
    required this.isDestination,
    this.size = 10,
  });

  final bool isDestination;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final color = isDestination ? palette.aqua : palette.coral;
    final outerSize = size + 8;

    return SizedBox(
      width: outerSize,
      height: outerSize,
      child: Center(
        child: Container(
          width: outerSize,
          height: outerSize,
          decoration: BoxDecoration(
            shape: isDestination ? BoxShape.rectangle : BoxShape.circle,
            borderRadius:
                isDestination ? BorderRadius.circular(size * 0.45) : null,
            color: color.withValues(alpha: 0.16),
          ),
          alignment: Alignment.center,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: isDestination ? BoxShape.rectangle : BoxShape.circle,
              borderRadius:
                  isDestination ? BorderRadius.circular(size * 0.30) : null,
              color: color,
              border: Border.all(
                color: palette.surface,
                width: 1.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact Pearl/Surface Heritage card showing:
/// Pickup (Coral dot) -> subtle connector -> Stops (Iris numbered pills) ->
/// Destination (Teal dot).
class HeritageRouteSummaryCard extends StatelessWidget {
  const HeritageRouteSummaryCard({
    super.key,
    required this.pickupLabel,
    required this.destinationLabel,
    this.stopLabels = const [],
    this.trailingBadge,
    this.highlightDestination = false,
  });

  final String pickupLabel;
  final String destinationLabel;
  final List<String> stopLabels;
  final String? trailingBadge;
  final bool highlightDestination;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Directionality.of(context) == TextDirection.rtl;
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;

    final items = <({
      Widget indicator,
      String label,
      bool isDestination,
      bool isStop,
    })>[
      (
        indicator: const HeritageRoutePointDot(isDestination: false, size: 10),
        label: pickupLabel,
        isDestination: false,
        isStop: false,
      ),
      for (var i = 0; i < stopLabels.length; i++)
        (
          indicator: _HeritageStopPill(number: i + 1),
          label: stopLabels[i],
          isDestination: false,
          isStop: true,
        ),
      (
        indicator: const HeritageRoutePointDot(isDestination: true, size: 10),
        label: destinationLabel,
        isDestination: true,
        isStop: false,
      ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.line),
        boxShadow: palette.controlShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8.5),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    width: 1.5,
                    height: 14,
                    decoration: BoxDecoration(
                      color: palette.line,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            _buildRow(
              context: context,
              palette: palette,
              fontFamily: fontFamily,
              indicator: items[i].indicator,
              label: items[i].label,
              isDestination: items[i].isDestination,
              isStop: items[i].isStop,
              badge: items[i].isDestination ? trailingBadge : null,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRow({
    required BuildContext context,
    required HeritageHomePalette palette,
    required String fontFamily,
    required Widget indicator,
    required String label,
    required bool isDestination,
    required bool isStop,
    String? badge,
  }) {
    final highlighted = isDestination && highlightDestination;
    final rowContent = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 18,
          height: 18,
          child: Center(child: indicator),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: fontFamily,
              fontFamilyFallback: AppTextStyles.fontFamilyFallback,
              fontSize: isStop ? 13 : 14,
              fontWeight: highlighted
                  ? FontWeight.w800
                  : (isStop ? FontWeight.w500 : FontWeight.w600),
              color: isStop ? palette.secondary : palette.ink,
              height: 1.3,
            ),
          ),
        ),
        if (badge != null && badge.trim().isNotEmpty) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: highlighted
                  ? palette.aqua.withValues(alpha: 0.16)
                  : palette.soft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: fontFamily,
                fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: highlighted ? palette.aqua : palette.iris,
                height: 1.1,
              ),
            ),
          ),
        ],
      ],
    );

    if (!highlighted) return rowContent;

    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 8, 8),
      decoration: BoxDecoration(
        color: palette.aqua.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.aqua.withValues(alpha: 0.25)),
      ),
      child: rowContent,
    );
  }
}

class _HeritageStopPill extends StatelessWidget {
  const _HeritageStopPill({required this.number});

  final int number;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Container(
      width: 17,
      height: 17,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: palette.surface,
        border: Border.all(color: palette.iris, width: 1.8),
      ),
      alignment: Alignment.center,
      child: Text(
        '$number',
        style: TextStyle(
          fontFamily: AppTextStyles.fontFamily,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: palette.iris,
          height: 1.0,
        ),
      ),
    );
  }
}
