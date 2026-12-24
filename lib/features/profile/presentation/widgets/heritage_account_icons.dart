import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Native `flutter_svg` icons matching the approved RideX Heritage Account
/// (Option B), Settings (Option A), and Help & Support (Option A) prototype
/// (`4badc883599cb092c8fce4782f16a975bceccf98`).
class HeritageAccountIcon extends StatelessWidget {
  const HeritageAccountIcon._({
    required this.svgData,
    required this.size,
    required this.color,
    this.mirrorInRtl = false,
  });

  final String svgData;
  final double size;
  final Color color;
  final bool mirrorInRtl;

  factory HeritageAccountIcon.pencil({double size = 18, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M17 3a2.85 2.85 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5Z"/></svg>',
      );

  factory HeritageAccountIcon.user({double size = 20, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/></svg>',
      );

  factory HeritageAccountIcon.card({double size = 20, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect width="20" height="14" x="2" y="5" rx="2"/><line x1="2" x2="22" y1="10" y2="10"/></svg>',
      );

  factory HeritageAccountIcon.settings({double size = 20, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.85 1 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1Z"/></svg>',
      );

  factory HeritageAccountIcon.headphones({double size = 20, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 18v-6a9 9 0 0 1 18 0v6"/><path d="M21 19a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3Z"/><path d="M3 19a2 2 0 0 0 2 2h1a2 2 0 0 0 2-2v-3a2 2 0 0 0-2-2H3Z"/></svg>',
      );

  factory HeritageAccountIcon.info({double size = 20, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><path d="M12 16v-4"/><path d="M12 8h.01"/></svg>',
      );

  factory HeritageAccountIcon.logout({double size = 20, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        mirrorInRtl: true,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><polyline points="16 17 21 12 16 7"/><line x1="21" x2="9" y1="12" y2="12"/></svg>',
      );

  factory HeritageAccountIcon.globe({double size = 20, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><path d="M2 12h20"/><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10Z"/></svg>',
      );

  factory HeritageAccountIcon.crosshair({double size = 20, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="7"/><line x1="12" x2="12" y1="2" y2="5"/><line x1="12" x2="12" y1="19" y2="22"/><line x1="2" x2="5" y1="12" y2="12"/><line x1="19" x2="22" y1="12" y2="12"/><circle cx="12" cy="12" r="2"/></svg>',
      );

  factory HeritageAccountIcon.lock({double size = 20, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect width="18" height="11" x="3" y="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>',
      );

  factory HeritageAccountIcon.policy({double size = 20, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8Z"/><polyline points="14 2 14 8 20 8"/><line x1="8" x2="16" y1="13" y2="13"/><line x1="8" x2="13" y1="17" y2="17"/></svg>',
      );

  factory HeritageAccountIcon.search({double size = 19, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/></svg>',
      );

  factory HeritageAccountIcon.chevron({double size = 16, required Color color}) =>
      HeritageAccountIcon._(
        size: size,
        color: color,
        mirrorInRtl: true,
        svgData:
            '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>',
      );

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final svg = SvgPicture.string(
      svgData,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
    if (mirrorInRtl && isRtl) {
      return Transform.flip(flipX: true, child: svg);
    }
    return svg;
  }
}
