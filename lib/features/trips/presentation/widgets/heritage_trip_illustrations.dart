import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

String _hex(Color c) {
  final r = (c.r * 255).round().toRadixString(16).padLeft(2, '0');
  final g = (c.g * 255).round().toRadixString(16).padLeft(2, '0');
  final b = (c.b * 255).round().toRadixString(16).padLeft(2, '0');
  return '#$r$g$b';
}

/// Exact Heritage driver avatar illustration translated from `renderDriverAvatarSvg()`
/// in approved prototype checkpoint `4badc883599cb092c8fce4782f16a975bceccf98`.
/// Uses [photoUrl] when available and falls back to the approved SVG portrait.
class HeritageDriverAvatar extends StatelessWidget {
  const HeritageDriverAvatar({
    super.key,
    required this.size,
    this.photoUrl,
  });

  final double size;
  final String? photoUrl;

  static const _avatarSvg = '''
<svg width="64" height="64" viewBox="0 0 64 64" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="bgAv" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#e9e4db"/>
      <stop offset="100%" stop-color="#d5cec2"/>
    </linearGradient>
  </defs>
  <rect width="64" height="64" fill="url(#bgAv)"/>
  <path d="M12 64c2-13 11-19 20-19s18 6 20 19Z" fill="#2c3040"/>
  <path d="M24 45l8 7 8-7v5l-8 7-8-7Z" fill="#ffffff" opacity="0.9"/>
  <ellipse cx="32" cy="27" rx="11.5" ry="13.5" fill="#d9a583"/>
  <path d="M20.5 24c0-8 5-13 11.5-13s11.5 5 11.5 13c-1.5-4.5-5.5-7-11.5-7s-10 2.5-11.5 7Z" fill="#211d1c"/>
  <path d="M22.5 31c1.5 6 5 9.5 9.5 9.5s8-3.5 9.5-9.5c-2.2 2.2-5 3-9.5 3s-7.3-.8-9.5-3Z" fill="#2b2422" opacity="0.88"/>
  <circle cx="27.5" cy="26.5" r="1.4" fill="#1e1b1a"/>
  <circle cx="36.5" cy="26.5" r="1.4" fill="#1e1b1a"/>
  <path d="M28.5 33.2c2.2 1.8 4.8 1.8 7 0" stroke="#ffffff" stroke-width="1.6" stroke-linecap="round" fill="none"/>
</svg>
''';

  @override
  Widget build(BuildContext context) {
    final fallback = SvgPicture.string(
      _avatarSvg,
      width: size,
      height: size,
      fit: BoxFit.cover,
    );
    final url = photoUrl?.trim();
    if (url != null && url.isNotEmpty) {
      return ClipOval(
        clipBehavior: Clip.antiAlias,
        child: Image.network(
          url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          isAntiAlias: true,
          errorBuilder: (_, __, ___) => fallback,
        ),
      );
    }
    return ClipOval(clipBehavior: Clip.antiAlias, child: fallback);
  }
}

/// Exact Heritage side-profile Prius illustration translated from `renderPriusSvg()`
/// in approved prototype checkpoint `4badc883599cb092c8fce4782f16a975bceccf98`.
class HeritagePriusIllustration extends StatelessWidget {
  const HeritagePriusIllustration({
    super.key,
    this.width = 106,
    this.height = 46,
  });

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final inkHex = _hex(palette.ink);
    final svg = '''
<svg width="106" height="46" viewBox="0 0 120 52" fill="none" xmlns="http://www.w3.org/2000/svg">
  <ellipse cx="60" cy="44" rx="48" ry="4.5" fill="$inkHex" opacity="0.14"/>
  <path d="M13 36h94c2.8 0 4.6-1.8 4.3-4.3l-1-6c-.5-2.6-2.4-4.4-5.2-5L92 18.8 79.5 9.2C76 6.6 72 5.4 67.4 5.4H45.2c-4.5 0-8.6 1.6-11.6 4.8L22.5 22l-8.4 1.8C10.8 24.5 9 26.8 9 29.8v2.6c0 2.2 1.8 3.6 4 3.6Z" fill="#dcdfe6" stroke="#242233" stroke-width="1.8" stroke-linejoin="round"/>
  <path d="M34 22.4 42 11.4h25.4l10.6 11H34Z" fill="#464d5e" stroke="#242233" stroke-width="1.2"/>
  <path d="M55 11.4v11" stroke="#dcdfe6" stroke-width="2"/>
  <path d="M17 29.5h12" stroke="#625bf6" stroke-width="2.2" stroke-linecap="round" opacity="0.65"/>
  <circle cx="33" cy="37" r="7.8" fill="#242233"/>
  <circle cx="33" cy="37" r="3.4" fill="#cfd5e2"/>
  <circle cx="88" cy="37" r="7.8" fill="#242233"/>
  <circle cx="88" cy="37" r="3.4" fill="#cfd5e2"/>
</svg>
''';
    return SvgPicture.string(
      svg,
      width: width,
      height: height,
      fit: BoxFit.contain,
    );
  }
}

/// Exact Heritage Amman skyline linework translated from `renderAmmanHeritageLinework()`
/// in approved prototype checkpoint `4badc883599cb092c8fce4782f16a975bceccf98`.
class HeritageAmmanSkyline extends StatelessWidget {
  const HeritageAmmanSkyline({
    super.key,
    this.height = 164,
  });

  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final irisHex = _hex(palette.iris);
    final svg = '''
<svg viewBox="0 0 390 164" preserveAspectRatio="xMidYMin slice" xmlns="http://www.w3.org/2000/svg">
  <g fill="none" stroke="$irisHex" stroke-width="1.2" opacity="0.28" stroke-linecap="round" stroke-linejoin="round">
    <path d="M-4 134 H126"/>
    <path d="M6 134 V98 H34 V134"/>
    <path d="M34 134 V82 L43 52 L52 82 V134"/>
    <path d="M43 44 V52"/>
    <circle cx="43" cy="68" r="3"/>
    <path d="M52 134 V94 H82 V134"/>
    <path d="M58 94 C58 84 76 84 76 94"/>
    <path d="M82 134 V104 H108 V134"/>
    <path d="M12 106 H20 M24 106 H30 M12 116 H20 M24 116 H30 M58 106 H66 M70 106 H76 M88 114 H98"/>
    <path d="M108 116 L124 134"/>
  </g>
  <g fill="none" stroke="$irisHex" stroke-width="1.2" opacity="0.30" stroke-linecap="round" stroke-linejoin="round">
    <path d="M268 134 H396"/>
    <path d="M276 128 H392 M282 122 H388"/>
    <rect x="288" y="84" width="10" height="38"/>
    <path d="M285 84 H301"/>
    <rect x="305" y="102" width="8" height="20"/>
    <rect x="322" y="34" width="13" height="88"/>
    <rect x="346" y="32" width="13" height="90"/>
    <rect x="368" y="29" width="13" height="93"/>
    <path d="M318 28 L384 20 V30 L318 36 Z"/>
    <path d="M326 38 V120 M331 38 V120 M350 36 V120 M355 36 V120 M372 34 V120 M377 34 V120"/>
  </g>
</svg>
''';
    return SvgPicture.string(
      svg,
      width: double.infinity,
      height: height,
      fit: BoxFit.cover,
    );
  }
}

/// Exact isometric Cash Banknote SVG translated from `renderCashBanknoteSvg()`
/// in approved prototype checkpoint `4badc883599cb092c8fce4782f16a975bceccf98`.
class HeritageCashBanknoteIcon extends StatelessWidget {
  const HeritageCashBanknoteIcon({
    super.key,
    this.width = 34,
    this.height = 28,
  });

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final inkHex = _hex(palette.ink);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fillHex = isDark ? '#26444a' : '#e4f5f5';
    final svg = '''
<svg width="34" height="28" viewBox="0 0 36 28" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M4 15.5 19 6l13 7-15 9.5L4 15.5Z" fill="$fillHex" stroke="$inkHex" stroke-width="1.6" stroke-linejoin="round"/>
  <path d="M4 18.5 17 25.5 32 16" stroke="$inkHex" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>
  <ellipse cx="18" cy="14" rx="4.2" ry="2.6" fill="#21999f"/>
</svg>
''';
    return SvgPicture.string(
      svg,
      width: width,
      height: height,
      fit: BoxFit.contain,
    );
  }
}

/// Exact RideX wordmark + Iris smile arc translated from `.tc-wordmark`
/// in approved prototype checkpoint `4badc883599cb092c8fce4782f16a975bceccf98`.
class HeritageCompletionWordmark extends StatelessWidget {
  const HeritageCompletionWordmark({super.key});

  static const _arcSvg = '''
<svg width="34" height="9" viewBox="0 0 34 9" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M2 2.5 C10 8.5, 22 8.5, 31 2" stroke="#625BF6" stroke-width="2.6" stroke-linecap="round"/>
</svg>
''';

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RichText(
            text: TextSpan(
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.0,
                height: 1.0,
                color: palette.ink,
              ),
              children: [
                const TextSpan(text: 'Ride'),
                TextSpan(
                  text: 'X',
                  style: TextStyle(color: palette.iris),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: SvgPicture.string(_arcSvg, width: 34, height: 9),
          ),
        ],
      ),
    );
  }
}
