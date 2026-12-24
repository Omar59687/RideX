import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Compact stylized Heritage route map card for Trip Details (Option B).
///
/// Faithfully translates `renderTripDetailsMapSvg(stopsCount)` from approved
/// prototype checkpoint `4badc883599cb092c8fce4782f16a975bceccf98` into a
/// resolution-independent, anti-aliased native Flutter `CustomPainter` with
/// uniform `xMidYMid slice` viewBox scaling (`350 × 162`).
class HeritageTripDetailsMap extends StatelessWidget {
  const HeritageTripDetailsMap({
    super.key,
    this.stopsCount = 0,
    this.height = 162,
    this.semanticLabel = 'Trip route overview map',
  });

  final int stopsCount;
  final double height;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);

    return Semantics(
      label: semanticLabel,
      image: true,
      child: Container(
        width: double.infinity,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.line),
          color: palette.mapBg,
        ),
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(
          painter: _HeritageTripDetailsMapPainter(
            palette: palette,
            stopsCount: stopsCount.clamp(0, 3),
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _HeritageTripDetailsMapPainter extends CustomPainter {
  const _HeritageTripDetailsMapPainter({
    required this.palette,
    required this.stopsCount,
  });

  final HeritageHomePalette palette;
  final int stopsCount;

  static const double _vbW = 350;
  static const double _vbH = 162;

  @override
  void paint(Canvas canvas, Size size) {
    final mapBg = palette.mapBg;
    final parkBg = palette.park;
    final roadColor = palette.road;
    final mapText = palette.mapText;

    // Fill background before slice transform.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = mapBg
        ..isAntiAlias = true,
    );

    // Uniform `xMidYMid slice` transform preserving aspect ratio.
    final scale = math.max(size.width / _vbW, size.height / _vbH);
    final dx = (size.width - _vbW * scale) / 2;
    final dy = (size.height - _vbH * scale) / 2;

    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    // Parks (exact prototype SVG rects)
    final parkPaint = Paint()
      ..color = parkBg
      ..isAntiAlias = true;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(14, 14, 52, 36),
        const Radius.circular(6),
      ),
      parkPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(140, 16, 44, 30),
        const Radius.circular(6),
      ),
      parkPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(245, 96, 84, 50),
        const Radius.circular(6),
      ),
      parkPaint,
    );

    // Roads (exact prototype SVG curves & strokes)
    final roadPaint = Paint()
      ..color = roadColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    canvas.drawPath(
      Path()
        ..moveTo(-10, 34)
        ..quadraticBezierTo(115, 62, 360, 36),
      roadPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-10, 120)
        ..quadraticBezierTo(110, 74, 360, 22),
      roadPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-10, 88)
        ..quadraticBezierTo(165, 82, 360, 98),
      roadPaint,
    );
    canvas.drawLine(const Offset(42, -10), const Offset(110, 170), roadPaint);
    canvas.drawLine(const Offset(160, -10), const Offset(205, 170), roadPaint);
    canvas.drawLine(const Offset(282, -10), const Offset(256, 170), roadPaint);

    // Neighborhood labels (LTR always, matching prototype SVG)
    _drawLabel(canvas, 'Shmeisani', const Offset(16, 56), mapText);
    _drawLabel(canvas, 'Al Abdali', const Offset(224, 62), mapText);
    _drawLabel(canvas, 'Zahran St.', const Offset(135, 130), mapText);

    // Iris route polyline
    final routePath = Path()
      ..moveTo(62, 114)
      ..lineTo(102, 98)
      ..lineTo(148, 86)
      ..lineTo(184, 48)
      ..lineTo(244, 46)
      ..lineTo(292, 34);
    final routePaint = Paint()
      ..color = const Color(0xFF625BF6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(routePath, routePaint);

    // Optional intermediate numbered stops (1..3)
    final stopCoords = <({double x, double y, int n})>[
      if (stopsCount >= 1) (x: 162, y: 84, n: 1),
      if (stopsCount >= 2) (x: 205, y: 56, n: 2),
      if (stopsCount >= 3) (x: 256, y: 51, n: 3),
    ];
    for (final stop in stopCoords) {
      final center = Offset(stop.x, stop.y);
      canvas.drawCircle(
        center,
        8,
        Paint()
          ..color = Colors.white
          ..isAntiAlias = true,
      );
      canvas.drawCircle(
        center,
        8,
        Paint()
          ..color = const Color(0xFF625BF6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..isAntiAlias = true,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${stop.n}',
          style: const TextStyle(
            color: Color(0xFF625BF6),
            fontSize: 9,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
    }

    // Coral pickup dot
    _drawEndpointDot(
      canvas,
      center: const Offset(62, 114),
      fill: const Color(0xFFD3574D),
    );

    // Aqua destination dot
    _drawEndpointDot(
      canvas,
      center: const Offset(292, 34),
      fill: const Color(0xFF21999F),
    );

    canvas.restore();
  }

  void _drawEndpointDot(
    Canvas canvas, {
    required Offset center,
    required Color fill,
  }) {
    canvas.drawCircle(
      center,
      7.5,
      Paint()
        ..color = fill
        ..isAntiAlias = true,
    );
    canvas.drawCircle(
      center,
      7.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..isAntiAlias = true,
    );
  }

  void _drawLabel(Canvas canvas, String text, Offset offset, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _HeritageTripDetailsMapPainter oldDelegate) =>
      oldDelegate.palette != palette || oldDelegate.stopsCount != stopsCount;
}
