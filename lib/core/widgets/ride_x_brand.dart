import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:ridex/app/theme/app_colors.dart';
import 'package:ridex/app/theme/app_text_styles.dart';

enum RideXBrandVariant { wordmark, routeMark, appIcon }

class RideXBrand extends StatelessWidget {
  const RideXBrand({
    super.key,
    this.variant = RideXBrandVariant.wordmark,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.semanticLabel = 'RideX',
  });

  final RideXBrandVariant variant;
  final double? width;
  final double? height;
  final BoxFit fit;
  final String semanticLabel;

  String get _asset => switch (variant) {
        RideXBrandVariant.wordmark => 'assets/branding/ridex-wordmark.svg',
        RideXBrandVariant.routeMark => 'assets/branding/ridex-route-mark.svg',
        RideXBrandVariant.appIcon => 'assets/branding/ridex-app-icon.svg',
      };

  @override
  Widget build(BuildContext context) {
    final useMonochromeWordmark = variant == RideXBrandVariant.wordmark &&
        Theme.of(context).brightness == Brightness.dark;
    return SvgPicture.asset(
      _asset,
      width: width,
      height: height,
      fit: fit,
      semanticsLabel: semanticLabel,
      colorFilter: useMonochromeWordmark
          ? ColorFilter.mode(
              Theme.of(context).colorScheme.onSurface,
              BlendMode.srcIn,
            )
          : null,
    );
  }
}

/// Crisp Heritage wordmark (`Ride` + Iris `X`) with optional all-white mode
/// for the Iris Welcome hero and LTR lock so branding stays intact in Arabic.
class RideXHeritageWordmark extends StatelessWidget {
  const RideXHeritageWordmark({
    super.key,
    this.fontSize = 26,
    this.inverted = false,
  });

  final double fontSize;
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final rideColor = inverted ? Colors.white : colors.onSurface;
    final xColor = inverted
        ? Colors.white
        : (isDark ? const Color(0xFF7C76FF) : AppColors.iris500);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Semantics(
        label: 'RideX',
        child: ExcludeSemantics(
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                fontFamily: AppTextStyles.fontFamily,
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                letterSpacing: -fontSize * 0.055,
                height: 1,
              ),
              children: [
                TextSpan(text: 'Ride', style: TextStyle(color: rideColor)),
                TextSpan(text: 'X', style: TextStyle(color: xColor)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
