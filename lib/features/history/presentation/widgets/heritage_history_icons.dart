import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Resolution-independent SVG icon set translated verbatim from approved
/// Heritage prototype checkpoint `4badc883599cb092c8fce4782f16a975bceccf98`
/// for Activity (Option A) and Trip Details & Receipt (Option B).
class HeritageHistoryIcon extends StatelessWidget {
  const HeritageHistoryIcon._({
    required this.paths,
    required this.size,
    required this.color,
    required this.strokeWidth,
    this.mirrorInRtl = false,
  });

  factory HeritageHistoryIcon.car({
    double size = 22,
    required Color color,
  }) =>
      HeritageHistoryIcon._(
        paths:
            '<path d="M5 15h14l-1.2-4.6A2 2 0 0 0 15.8 9H8.2a2 2 0 0 0-2 1.4L5 15Zm0 0v3m14-3v3M4 15h16"/>'
            '<circle cx="7.5" cy="15.5" r="1"/>'
            '<circle cx="16.5" cy="15.5" r="1"/>',
        size: size,
        color: color,
        strokeWidth: 1.8,
      );

  factory HeritageHistoryIcon.refresh({
    double size = 18,
    required Color color,
  }) =>
      HeritageHistoryIcon._(
        paths: '<path d="M20 12a8 8 0 1 1-2.3-5.7L20 8.5M20 4v4.5h-4.5"/>',
        size: size,
        color: color,
        strokeWidth: 2.0,
      );

  factory HeritageHistoryIcon.chevronRight({
    double size = 16,
    required Color color,
  }) =>
      HeritageHistoryIcon._(
        paths: '<path d="M9 6l6 6-6 6"/>',
        size: size,
        color: color,
        strokeWidth: 2.0,
        mirrorInRtl: true,
      );

  factory HeritageHistoryIcon.backArrow({
    double size = 22,
    required Color color,
  }) =>
      HeritageHistoryIcon._(
        paths: '<path d="M15 6l-6 6 6 6"/>',
        size: size,
        color: color,
        strokeWidth: 2.2,
        mirrorInRtl: true,
      );

  factory HeritageHistoryIcon.clock({
    double size = 14,
    required Color color,
  }) =>
      HeritageHistoryIcon._(
        paths: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageHistoryIcon.routeLine({
    double size = 14,
    required Color color,
  }) =>
      HeritageHistoryIcon._(
        paths: '<circle cx="6" cy="18" r="2.2"/>'
            '<circle cx="18" cy="6" r="2.2"/>'
            '<path d="M8 17c3-1 3-5 4-6s1-4 4-5"/>',
        size: size,
        color: color,
        strokeWidth: 1.9,
      );

  factory HeritageHistoryIcon.cashOutline({
    double size = 24,
    required Color color,
  }) =>
      HeritageHistoryIcon._(
        paths: '<rect x="3" y="6" width="18" height="12" rx="2.5"/>'
            '<circle cx="12" cy="12" r="2.6"/>'
            '<path d="M7 12h.01M17 12h.01"/>',
        size: size,
        color: color,
        strokeWidth: 1.8,
      );

  factory HeritageHistoryIcon.download({
    double size = 19,
    required Color color,
  }) =>
      HeritageHistoryIcon._(
        paths: '<path d="M12 4v11m0 0-4-4m4 4 4-4M5 19h14"/>',
        size: size,
        color: color,
        strokeWidth: 2.2,
      );

  factory HeritageHistoryIcon.chevronDown({
    double size = 17,
    required Color color,
  }) =>
      HeritageHistoryIcon._(
        paths: '<path d="M6 9l6 6 6-6"/>',
        size: size,
        color: color,
        strokeWidth: 2.1,
      );

  final String paths;
  final double size;
  final Color color;
  final double strokeWidth;
  final bool mirrorInRtl;

  @override
  Widget build(BuildContext context) {
    final hex =
        '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
        'fill="none" stroke="$hex" stroke-width="$strokeWidth" '
        'stroke-linecap="round" stroke-linejoin="round">$paths</svg>';
    final picture = SvgPicture.string(
      svg,
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
    if (!mirrorInRtl) return picture;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    if (!isRtl) return picture;
    return Transform.flip(flipX: true, child: picture);
  }
}
