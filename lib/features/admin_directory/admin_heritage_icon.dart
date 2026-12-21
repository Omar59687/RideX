import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

// Strokes are taken from the approved Heritage icon paths.
const _paths = <String, String>{
  'arrow': r'''<path d="m14 6-6 6 6 6"/>''',
  'chevron': r'''<path d="m9 6 6 6-6 6"/>''',
  'search':
      r'''<circle cx="11" cy="11" r="7"/><path d="m16.5 16.5 4.5 4.5"/>''',
  'user':
      r'''<circle cx="12" cy="8" r="4"/><path d="M4.5 21a7.5 7.5 0 0 1 15 0"/>''',
  'users':
      r'''<circle cx="9" cy="8" r="3.2"/><path d="M3 19a6 6 0 0 1 12 0"/><circle cx="17" cy="9" r="2.5"/><path d="M16 19h5a4.5 4.5 0 0 0-4.2-4.5"/>''',
  'car':
      r'''<path d="M5 15h14l-1.2-4.6A2 2 0 0 0 15.8 9H8.2a2 2 0 0 0-2 1.4L5 15Zm0 0v3m14-3v3M4 15h16"/><circle cx="7.5" cy="15.5" r="1"/><circle cx="16.5" cy="15.5" r="1"/>''',
  'fileText':
      r'''<path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8l-5-5Z"/><path d="M14 3v5h5M9 13h6M9 17h4"/>''',
  'grid':
      r'''<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>''',
  'pulse': r'''<path d="M3 12h4l2.5-7 5 14 2.5-7h4"/>''',
  'wallet':
      r'''<rect x="3" y="6" width="18" height="13" rx="2.5"/><path d="M15 12.5h6"/><circle cx="17" cy="12.5" r="1" fill="currentColor" stroke="none"/>''',
  'chat':
      r'''<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>''',
  'routeLine':
      r'''<circle cx="6" cy="18" r="2.2"/><circle cx="18" cy="6" r="2.2"/><path d="M8 17c3-1 3-5 4-6s1-4 4-5"/>''',
  'shieldCheck':
      r'''<path d="M12 3 5 6v6c0 4.5 3 8.2 7 9.5 4-1.3 7-5 7-9.5V6l-7-3Z"/><path d="m9 12 2 2 4-4"/>''',
  'target':
      r'''<circle cx="12" cy="12" r="6"/><circle cx="12" cy="12" r="2" fill="currentColor" stroke="none"/><path d="M12 2v3m0 14v3M2 12h3m14 0h3"/>''',
  'info': r'''<circle cx="12" cy="12" r="9"/><path d="M12 16v-4m0-4h.01"/>''',
  'close': r'''<path d="M6 6 18 18M18 6 6 18"/>''',
  'check': r'''<path d="m4 12 5 5L20 6"/>''',
};

class AdminHeritageIcon extends StatelessWidget {
  const AdminHeritageIcon(
    this.name, {
    super.key,
    this.size = 21,
    this.color,
    this.mirror = false,
  });
  final String name;
  final double size;
  final Color? color;
  final bool mirror;
  @override
  Widget build(BuildContext context) {
    final svg =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000000" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">${_paths[name] ?? ''}</svg>';
    return Transform.flip(
      flipX: mirror && Directionality.of(context) == TextDirection.rtl,
      child: SvgPicture.string(
        svg,
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(
          color ?? Theme.of(context).colorScheme.onSurface,
          BlendMode.srcIn,
        ),
      ),
    );
  }
}
