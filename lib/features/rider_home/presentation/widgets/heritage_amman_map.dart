import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Native Flutter translation of the approved Heritage Everyday Amman map
/// (`renderMapSvg` in `heritage-review.js`), with no route lines.
class HeritageAmmanMap extends StatelessWidget {
  const HeritageAmmanMap({
    super.key,
    this.expanded = false,
  });

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return ColoredBox(
      color: palette.mapBg,
      child: CustomPaint(
        painter: _HeritageAmmanMapPainter(
          palette: palette,
          expanded: expanded,
          isArabic: isArabic,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _HeritageAmmanMapPainter extends CustomPainter {
  const _HeritageAmmanMapPainter({
    required this.palette,
    required this.expanded,
    required this.isArabic,
  });

  final HeritageHomePalette palette;
  final bool expanded;
  final bool isArabic;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final double vbWidth = expanded ? 600 : 360;
    final double vbHeight = expanded ? 840 : 190;

    // Match SVG `preserveAspectRatio="xMidYMid slice"`.
    final scale = math.max(size.width / vbWidth, size.height / vbHeight);
    final dx = (size.width - vbWidth * scale) / 2;
    final dy = (size.height - vbHeight * scale) / 2;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, vbWidth, vbHeight),
      Paint()..color = palette.mapBg,
    );

    if (expanded) {
      _paintExpanded(canvas);
    } else {
      _paintCompact(canvas);
    }

    canvas.restore();
  }

  void _paintCompact(Canvas canvas) {
    final blockPaint = Paint()..color = palette.block;
    final parkPaint = Paint()..color = palette.park;

    for (final rect in const [
      Rect.fromLTWH(18, 14, 66, 38),
      Rect.fromLTWH(26, 70, 52, 44),
      Rect.fromLTWH(282, 18, 54, 44),
      Rect.fromLTWH(132, 18, 58, 34),
      Rect.fromLTWH(216, 16, 44, 32),
      Rect.fromLTWH(148, 138, 52, 34),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        blockPaint,
      );
    }
    for (final rect in const [
      Rect.fromLTWH(292, 74, 48, 42),
      Rect.fromLTWH(242, 128, 46, 38),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        parkPaint,
      );
    }

    final road9 = _stroke(palette.road, 9);
    final road10 = _stroke(palette.road, 10);
    final road8 = _stroke(palette.road, 8);
    final minor5 = _stroke(palette.roadMinor, 5);

    canvas.drawPath(
      Path()
        ..moveTo(-10, 56)
        ..quadraticBezierTo(165, 48, 370, 30),
      road9,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-10, 132)
        ..quadraticBezierTo(125, 148, 212, 96)
        ..quadraticBezierTo(299, 44, 370, 72),
      road10,
    );
    canvas.drawPath(
      Path()
        ..moveTo(88, -10)
        ..quadraticBezierTo(114, 96, 132, 200),
      road8,
    );
    canvas.drawPath(
      Path()
        ..moveTo(268, -10)
        ..quadraticBezierTo(254, 90, 242, 200),
      road8,
    );
    canvas.drawLine(const Offset(196, -10), const Offset(210, 200), minor5);
    canvas.drawLine(const Offset(-10, 92), const Offset(120, 112), minor5);
    canvas.drawLine(const Offset(250, 118), const Offset(370, 124), minor5);

    _drawLabel(
      canvas,
      isArabic ? 'الشميساني' : 'Shmeisani',
      const Offset(18, 76),
      11,
      FontWeight.w600,
    );
    _drawLabel(
      canvas,
      isArabic ? 'العبدلي' : 'Abdali',
      const Offset(218, 140),
      11,
      FontWeight.w600,
    );

    // Current-location Iris pulse (offline fallback only; no simulated vehicles).
    const center = Offset(172, 106);
    canvas.drawCircle(
      center,
      26,
      Paint()..color = palette.iris.withValues(alpha: 0.16),
    );
    canvas.drawCircle(center, 9.5, Paint()..color = palette.iris);
    canvas.drawCircle(
      center,
      9.5,
      Paint()
        ..color = palette.surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );
  }

  void _paintExpanded(Canvas canvas) {
    final blockPaint = Paint()..color = palette.block;
    final parkPaint = Paint()..color = palette.park;

    for (final rect in const [
      Rect.fromLTWH(40, 90, 110, 75),
      Rect.fromLTWH(85, 290, 96, 80),
      Rect.fromLTWH(370, 560, 110, 74),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(10)),
        blockPaint,
      );
    }
    for (final rect in const [
      Rect.fromLTWH(420, 110, 120, 82),
      Rect.fromLTWH(415, 340, 100, 84),
      Rect.fromLTWH(115, 540, 118, 86),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(10)),
        parkPaint,
      );
    }

    canvas.drawPath(
      Path()
        ..moveTo(-20, 185)
        ..quadraticBezierTo(270, 165, 620, 120),
      _stroke(palette.road, 14),
    );
    canvas.drawPath(
      Path()
        ..moveTo(-20, 445)
        ..quadraticBezierTo(220, 475, 350, 390)
        ..quadraticBezierTo(480, 305, 620, 330),
      _stroke(palette.road, 15),
    );
    canvas.drawPath(
      Path()
        ..moveTo(-20, 670)
        ..quadraticBezierTo(280, 630, 620, 695),
      _stroke(palette.road, 13),
    );
    canvas.drawPath(
      Path()
        ..moveTo(165, -20)
        ..quadraticBezierTo(205, 320, 235, 860),
      _stroke(palette.road, 12),
    );
    canvas.drawPath(
      Path()
        ..moveTo(435, -20)
        ..quadraticBezierTo(405, 350, 385, 860),
      _stroke(palette.road, 12),
    );

    final minor7 = _stroke(palette.roadMinor, 7);
    canvas.drawLine(const Offset(315, -20), const Offset(335, 860), minor7);
    canvas.drawLine(const Offset(-20, 310), const Offset(620, 275), minor7);
    canvas.drawLine(const Offset(-20, 555), const Offset(620, 515), minor7);

    // Roundabout.
    canvas.drawCircle(
      const Offset(322, 404),
      24,
      Paint()..color = palette.mapBg,
    );
    canvas.drawCircle(
      const Offset(322, 404),
      24,
      _stroke(palette.road, 10),
    );
    canvas.drawCircle(
      const Offset(322, 404),
      12,
      Paint()..color = palette.park,
    );

    _drawLabel(
      canvas,
      isArabic ? 'تلاع العلي' : "Tla' Al-Ali",
      const Offset(112, 258),
      15,
      FontWeight.w700,
    );
    _drawLabel(
      canvas,
      isArabic ? 'الشميساني' : 'Shmeisani',
      const Offset(116, 408),
      16,
      FontWeight.w700,
    );
    _drawLabel(
      canvas,
      isArabic ? 'العبدلي' : 'Abdali',
      const Offset(412, 441),
      16,
      FontWeight.w700,
    );
    _drawLabel(
      canvas,
      isArabic ? 'جبل عمّان' : 'Jabal Amman',
      const Offset(275, 601),
      15,
      FontWeight.w700,
    );

    const center = Offset(300, 410);
    canvas.drawCircle(
      center,
      34,
      Paint()..color = palette.iris.withValues(alpha: 0.16),
    );
    canvas.drawCircle(center, 11, Paint()..color = palette.iris);
    canvas.drawCircle(
      center,
      11,
      Paint()
        ..color = palette.surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );
  }

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..strokeWidth = width
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset offset,
    double fontSize,
    FontWeight weight,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: isArabic
              ? AppTextStyles.arabicFontFamily
              : AppTextStyles.fontFamily,
          color: palette.mapText,
          fontSize: fontSize,
          fontWeight: weight,
        ),
      ),
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _HeritageAmmanMapPainter oldDelegate) {
    return oldDelegate.palette != palette ||
        oldDelegate.expanded != expanded ||
        oldDelegate.isArabic != isArabic;
  }
}
