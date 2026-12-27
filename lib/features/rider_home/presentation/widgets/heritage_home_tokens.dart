import 'package:flutter/material.dart';
import 'package:ridex/core/models/booking_draft.dart';

/// Exact Everyday Option A visual tokens from the approved Heritage prototype
/// (`heritage-review.css` at commit 4badc883599cb092c8fce4782f16a975bceccf98).
@immutable
class HeritageHomePalette {
  const HeritageHomePalette({
    required this.bg,
    required this.surface,
    required this.ink,
    required this.secondary,
    required this.line,
    required this.soft,
    required this.chipBg,
    required this.chipInk,
    required this.iris,
    required this.aqua,
    required this.coral,
    required this.mapBg,
    required this.road,
    required this.roadMinor,
    required this.park,
    required this.block,
    required this.mapText,
    required this.shadowIris,
    required this.controlShadow,
  });

  final Color bg;
  final Color surface;
  final Color ink;
  final Color secondary;
  final Color line;
  final Color soft;
  final Color chipBg;
  final Color chipInk;
  final Color iris;
  final Color aqua;
  final Color coral;
  final Color mapBg;
  final Color road;
  final Color roadMinor;
  final Color park;
  final Color block;
  final Color mapText;
  final List<BoxShadow> shadowIris;
  final List<BoxShadow> controlShadow;

  static const light = HeritageHomePalette(
    bg: Color(0xFFF8F5F0),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF242233),
    secondary: Color(0xFF686578),
    line: Color(0xFFE4E0EB),
    soft: Color(0xFFEEECFF),
    chipBg: Color(0xFFEDEAE3),
    chipInk: Color(0xFF5D5A6B),
    iris: Color(0xFF625BF6),
    aqua: Color(0xFF21999F),
    coral: Color(0xFFD3574D),
    mapBg: Color(0xFFECEAE3),
    road: Color(0xFFFFFFFF),
    roadMinor: Color(0xFFF7F6F2),
    park: Color(0xFFDCE8DE),
    block: Color(0xFFE4E1D8),
    mapText: Color(0xFF6E6C78),
    shadowIris: [
      BoxShadow(
        color: Color(0x3D625BF6),
        offset: Offset(0, 8),
        blurRadius: 22,
      ),
    ],
    controlShadow: [
      BoxShadow(
        color: Color(0x14242233),
        offset: Offset(0, 10),
        blurRadius: 28,
      ),
    ],
  );

  static const dark = HeritageHomePalette(
    bg: Color(0xFF19162B),
    surface: Color(0xFF231F3D),
    ink: Color(0xFFF8F5F0),
    secondary: Color(0xFFBDB9CF),
    line: Color(0xFF3C365C),
    soft: Color(0xFF312B5C),
    chipBg: Color(0xFF2C2748),
    chipInk: Color(0xFFCFCBE0),
    iris: Color(0xFF7C76FF),
    aqua: Color(0xFF66D0D5),
    coral: Color(0xFFFF8F83),
    mapBg: Color(0xFF211E36),
    road: Color(0xFF383354),
    roadMinor: Color(0xFF2C2745),
    park: Color(0xFF203835),
    block: Color(0xFF282440),
    mapText: Color(0xFFA9A4BD),
    shadowIris: [
      BoxShadow(
        color: Color(0x4D625BF6),
        offset: Offset(0, 8),
        blurRadius: 22,
      ),
    ],
    controlShadow: [
      BoxShadow(
        color: Color(0x73080614),
        offset: Offset(0, 12),
        blurRadius: 32,
      ),
    ],
  );

  static HeritageHomePalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

/// Returns an Arabic display label for built-in demo locations when the active
/// locale is Arabic. Real geocoded/autocomplete/GPS addresses are preserved
/// verbatim.
String localizedLocationLabel(RideLocation location, Locale locale) {
  if (locale.languageCode != 'ar' ||
      location.source != LocationSelectionSource.demo) {
    return location.label;
  }
  return switch (location.providerPlaceReference) {
    'demo-hashemite-university' => 'الجامعة الهاشمية',
    'demo-abdali-mall' => 'العبدلي مول',
    'demo-queen-alia-airport' => 'مطار الملكة علياء',
    'demo-7th-circle' => 'الدوار السابع',
    _ => location.label,
  };
}

/// Returns an Arabic display address for built-in demo locations when the
/// active locale is Arabic. Real geocoded/autocomplete/GPS addresses are
/// preserved verbatim.
String localizedLocationAddress(RideLocation location, Locale locale) {
  if (locale.languageCode != 'ar' ||
      location.source != LocationSelectionSource.demo) {
    return location.address;
  }
  return switch (location.providerPlaceReference) {
    'demo-hashemite-university' => 'الجامعة الهاشمية، الزرقاء، الأردن',
    'demo-abdali-mall' => 'بوليفارد العبدلي، عمّان، الأردن',
    'demo-queen-alia-airport' => 'مطار الملكة علياء الدولي، الأردن',
    'demo-7th-circle' => 'الدوار السابع، عمّان، الأردن',
    _ => location.address,
  };
}
