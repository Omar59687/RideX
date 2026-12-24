import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Resolution-independent SVG icon set translated verbatim from approved
/// Heritage prototype checkpoint `4badc883599cb092c8fce4782f16a975bceccf98`
/// for Saved Places (Option B) and Notifications (Option A).
class HeritageBatch6Icon extends StatelessWidget {
  const HeritageBatch6Icon._({
    required this.paths,
    required this.size,
    required this.color,
    required this.strokeWidth,
    this.filled = false,
    this.mirrorInRtl = false,
  });

  factory HeritageBatch6Icon.home({double size = 22, required Color color}) =>
      HeritageBatch6Icon._(
        paths:
            '<path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5.5v-6.5h-5V21H4a1 1 0 0 1-1-1v-9.5Z"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageBatch6Icon.briefcase({
    double size = 22,
    required Color color,
  }) =>
      HeritageBatch6Icon._(
        paths:
            '<rect x="3" y="7" width="18" height="13" rx="2.5"/>'
            '<path d="M8.5 7V5.5A1.5 1.5 0 0 1 10 4h4a1.5 1.5 0 0 1 1.5 1.5V7"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageBatch6Icon.shoppingBag({
    double size = 22,
    required Color color,
  }) =>
      HeritageBatch6Icon._(
        paths:
            '<path d="M6 8h12l1 12H5L6 8Z"/>'
            '<path d="M9 8V6a3 3 0 0 1 6 0v2"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageBatch6Icon.gradCap({
    double size = 22,
    required Color color,
  }) =>
      HeritageBatch6Icon._(
        paths:
            '<path d="m2 10 10-5 10 5-10 5-10-5Z"/>'
            '<path d="M6 12v5c0 1.7 2.7 3 6 3s6-1.3 6-3v-5"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageBatch6Icon.bookmark({
    double size = 22,
    required Color color,
  }) =>
      HeritageBatch6Icon._(
        paths: '<path d="M6 4h12a1 1 0 0 1 1 1v16l-7-4.5L5 21V5a1 1 0 0 1 1-1Z"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageBatch6Icon.dots({double size = 20, required Color color}) =>
      HeritageBatch6Icon._(
        paths:
            '<circle cx="6" cy="12" r="1.5"/>'
            '<circle cx="12" cy="12" r="1.5"/>'
            '<circle cx="18" cy="12" r="1.5"/>',
        size: size,
        color: color,
        strokeWidth: 0,
        filled: true,
      );

  factory HeritageBatch6Icon.arrowRight({
    double size = 18,
    required Color color,
  }) =>
      HeritageBatch6Icon._(
        paths: '<path d="M5 12h14m-5-5 5 5-5 5"/>',
        size: size,
        color: color,
        strokeWidth: 2.1,
        mirrorInRtl: true,
      );

  factory HeritageBatch6Icon.plus({double size = 18, required Color color}) =>
      HeritageBatch6Icon._(
        paths: '<path d="M12 5v14M5 12h14"/>',
        size: size,
        color: color,
        strokeWidth: 2.3,
      );

  factory HeritageBatch6Icon.pin({double size = 17, required Color color}) =>
      HeritageBatch6Icon._(
        paths:
            '<path d="M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 1 1 13 0c0 5.4-6.5 11-6.5 11Z"/>'
            '<circle cx="12" cy="10" r="2.3"/>',
        size: size,
        color: color,
        strokeWidth: 2.0,
      );

  factory HeritageBatch6Icon.car({double size = 20, required Color color}) =>
      HeritageBatch6Icon._(
        paths:
            '<path d="M5 15h14l-1.2-4.6A2 2 0 0 0 15.8 9H8.2a2 2 0 0 0-2 1.4L5 15Zm0 0v3m14-3v3M4 15h16"/>'
            '<circle cx="7.5" cy="15.5" r="1"/>'
            '<circle cx="16.5" cy="15.5" r="1"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageBatch6Icon.heart({double size = 20, required Color color}) =>
      HeritageBatch6Icon._(
        paths:
            '<path d="M12 20.5s-7.5-4.8-9.2-9.2C1.6 8 3.6 5 6.8 5c1.9 0 3.5 1 5.2 2.8C13.7 6 15.3 5 17.2 5c3.2 0 5.2 3 4 6.3-1.7 4.4-9.2 9.2-9.2 9.2Z"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageBatch6Icon.shield({double size = 20, required Color color}) =>
      HeritageBatch6Icon._(
        paths:
            '<path d="M12 3 5 6v5.5c0 4.6 3 8.4 7 9.5 4-1.1 7-4.9 7-9.5V6l-7-3Z"/>'
            '<path d="m9.5 12.2 1.8 1.8 3.5-3.7"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageBatch6Icon.xCircle({double size = 20, required Color color}) =>
      HeritageBatch6Icon._(
        paths:
            '<circle cx="12" cy="12" r="9"/>'
            '<path d="m9.5 9.5 5 5m0-5-5 5"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageBatch6Icon.bell({double size = 20, required Color color}) =>
      HeritageBatch6Icon._(
        paths:
            '<path d="M18 8a6 6 0 0 0-12 0c0 7-3 8.5-3 8.5h18s-3-1.5-3-8.5"/>'
            '<path d="M13.7 20a2 2 0 0 1-3.4 0"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  final String paths;
  final double size;
  final Color color;
  final double strokeWidth;
  final bool filled;
  final bool mirrorInRtl;

  @override
  Widget build(BuildContext context) {
    final hex =
        '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final svg = filled
        ? '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
            'fill="$hex" stroke="none">$paths</svg>'
        : '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
            'fill="none" stroke="$hex" stroke-width="$strokeWidth" '
            'stroke-linecap="round" stroke-linejoin="round">$paths</svg>';
    final picture = SvgPicture.string(
      svg,
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
    if (!mirrorInRtl) return picture;
    if (Directionality.of(context) != TextDirection.rtl) return picture;
    return Transform.flip(flipX: true, child: picture);
  }
}
