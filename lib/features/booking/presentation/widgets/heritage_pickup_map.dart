import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/models/location_point.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Offline stylized Amman street map fallback for Pickup Confirmation.
/// Strictly an offline fallback when Google Maps is unavailable — contains
/// high-contrast street grid, parks, bilingual labels, and an independent
/// blue GPS dot anchored to [currentLocation] relative to [pickupPoint].
/// Never fabricates GPS coordinates: if [currentLocation] is null, no blue
/// GPS dot is drawn.
class HeritagePickupMap extends StatelessWidget {
  const HeritagePickupMap({
    super.key,
    this.currentLocation,
    this.pickupPoint,
  });

  final LocationPoint? currentLocation;
  final LocationPoint? pickupPoint;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return ColoredBox(
      color: palette.mapBg,
      child: CustomPaint(
        painter: _HeritagePickupMapPainter(
          palette: palette,
          currentLocation: currentLocation,
          pickupPoint: pickupPoint,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _HeritagePickupMapPainter extends CustomPainter {
  const _HeritagePickupMapPainter({
    required this.palette,
    required this.currentLocation,
    required this.pickupPoint,
  });

  final HeritageHomePalette palette;
  final LocationPoint? currentLocation;
  final LocationPoint? pickupPoint;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    const double vbW = 420;
    const double vbH = 620;
    final scale = math.max(size.width / vbW, size.height / vbH);
    final dx = (size.width - vbW * scale) / 2;
    final dy = (size.height - vbH * scale) / 2;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    canvas.drawRect(
      const Rect.fromLTWH(0, 0, vbW, vbH),
      Paint()..color = palette.mapBg,
    );

    final blockPaint = Paint()..color = palette.block;
    final parkPaint = Paint()..color = palette.park;

    // Urban blocks & parks matching `heritage-review.js`.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(34, 18, 128, 72),
        const Radius.circular(12),
      ),
      blockPaint,
    );
    canvas.save();
    canvas.translate(205, 130);
    canvas.rotate(0.24);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-28, -36, 56, 72),
        const Radius.circular(6),
      ),
      parkPaint,
    );
    canvas.restore();

    canvas.save();
    canvas.translate(212, 340);
    canvas.rotate(0.32);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-18, -14, 36, 28),
        const Radius.circular(4),
      ),
      parkPaint,
    );
    canvas.restore();

    canvas.save();
    canvas.translate(290, 500);
    canvas.rotate(-0.42);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-24, -18, 48, 36),
        const Radius.circular(4),
      ),
      parkPaint,
    );
    canvas.restore();

    // Primary and secondary roads.
    final majorRoad = _stroke(palette.road, 13);
    final arterialRoad = _stroke(palette.road, 16);
    final minorRoad = _stroke(palette.roadMinor, 6.5);

    canvas.drawPath(
      Path()
        ..moveTo(78, -20)
        ..quadraticBezierTo(148, 135, 224, 210)
        ..quadraticBezierTo(255, 290, 125, 455)
        ..lineTo(-20, 560),
      arterialRoad,
    );
    canvas.drawPath(
      Path()
        ..moveTo(318, -20)
        ..quadraticBezierTo(265, 130, 224, 210)
        ..quadraticBezierTo(185, 340, 150, 445),
      majorRoad,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-20, 142)
        ..quadraticBezierTo(180, 175, 440, 232),
      majorRoad,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-20, 428)
        ..quadraticBezierTo(210, 456, 440, 474),
      majorRoad,
    );
    canvas.drawPath(
      Path()
        ..moveTo(118, -20)
        ..quadraticBezierTo(275, 68, 440, 158),
      majorRoad,
    );
    canvas.drawLine(const Offset(-20, 316), const Offset(440, 358), minorRoad);
    canvas.drawLine(const Offset(-20, 96), const Offset(440, 132), minorRoad);

    // Crisp bilingual street & landmark labels matching `heritage-review.js`.
    _drawCenteredLabel(
      canvas,
      'The Boulevard',
      const Offset(236, 26),
      15.5,
      FontWeight.w700,
      palette.ink,
    );
    _drawCenteredLabel(
      canvas,
      'بوليفارد العبدلي',
      const Offset(236, 48),
      14,
      FontWeight.w700,
      palette.secondary,
      isArabic: true,
    );

    canvas.save();
    canvas.translate(148, 272);
    canvas.rotate(-1.05);
    _drawCenteredLabel(
      canvas,
      'Zaid Ben Thabet St.',
      Offset.zero,
      14,
      FontWeight.w700,
      palette.mapText,
    );
    canvas.restore();

    _drawCenteredLabel(
      canvas,
      'Al-Madina Al-Munawara St.',
      const Offset(236, 426),
      14,
      FontWeight.w700,
      palette.mapText,
    );
    _drawCenteredLabel(
      canvas,
      'شارع المدينة المنورة',
      const Offset(236, 448),
      14,
      FontWeight.w700,
      palette.mapText,
      isArabic: true,
    );

    // Independent blue GPS current-location marker (only when real GPS exists).
    if (currentLocation != null) {
      final center = const Offset(vbW / 2, vbH / 2);
      final bluePos = _projectCurrentLocation(
        center: center,
        current: currentLocation!,
        anchor: pickupPoint,
      );
      canvas.drawCircle(
        bluePos,
        24,
        Paint()..color = const Color(0xFF2563EB).withValues(alpha: 0.18),
      );
      canvas.drawCircle(
        bluePos,
        9.5,
        Paint()..color = const Color(0xFF2563EB),
      );
      canvas.drawCircle(
        bluePos,
        9.5,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }

    canvas.restore();
  }

  /// Projects [current] relative to [anchor] (pickup point at map center).
  /// When [current] and [anchor] coincide (or [anchor] is null), places the
  /// blue GPS dot directly at map center so the coral pickup pin tip sits
  /// cleanly right above the blue dot without obscuring it.
  Offset _projectCurrentLocation({
    required Offset center,
    required LocationPoint current,
    required LocationPoint? anchor,
  }) {
    if (anchor == null) return center;
    final dLat = current.latitude - anchor.latitude;
    final dLng = current.longitude - anchor.longitude;
    if (dLat.abs() < 0.00005 && dLng.abs() < 0.00005) {
      return center;
    }
    // ~9500 px per degree (~100px per ~1.1km), clamped safely inside viewport.
    final offsetX = (dLng * 9500).clamp(-130.0, 130.0);
    final offsetY = (-dLat * 9500).clamp(-150.0, 150.0);
    return Offset(center.dx + offsetX, center.dy + offsetY);
  }

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..strokeWidth = width
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _drawCenteredLabel(
    Canvas canvas,
    String text,
    Offset center,
    double fontSize,
    FontWeight weight,
    Color color, {
    bool isArabic = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: isArabic
              ? AppTextStyles.arabicFontFamily
              : AppTextStyles.fontFamily,
          color: color,
          fontSize: fontSize,
          fontWeight: weight,
        ),
      ),
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _HeritagePickupMapPainter oldDelegate) {
    return oldDelegate.palette != palette ||
        oldDelegate.currentLocation != currentLocation ||
        oldDelegate.pickupPoint != pickupPoint;
  }
}
