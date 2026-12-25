import 'package:flutter/material.dart';
import 'package:ridex/app/theme/app_text_styles.dart';
import 'package:ridex/core/widgets/heritage_map_markers.dart';
import 'package:ridex/core/widgets/ride_x_brand.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

/// Opens the shared Heritage cancellation confirmation & optional reason
/// selector bottom sheet.
///
/// Returns the selected reason string (or `'confirmed'` when [reasons] is
/// empty) if the user confirms, or `null` when kept or dismissed.
Future<String?> showHeritageCancellationSheet({
  required BuildContext context,
  required String title,
  required String message,
  required String confirmLabel,
  required String keepLabel,
  List<String> reasons = const [],
  Map<String, String> localizedReasonLabels = const {},
  void Function(BuildContext)? onOpened,
  VoidCallback? onClosing,
}) {
  var openedNotified = false;
  var closingNotified = false;

  void notifyClosing() {
    if (closingNotified) return;
    closingNotified = true;
    onClosing?.call();
  }

  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (sheetContext) {
      if (!openedNotified) {
        openedNotified = true;
        onOpened?.call(sheetContext);
      }
      return _HeritageCancellationSheetContent(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        keepLabel: keepLabel,
        reasons: reasons,
        localizedReasonLabels: localizedReasonLabels,
        onKeep: () {
          notifyClosing();
          Navigator.of(sheetContext).pop();
        },
        onConfirm: (result) {
          notifyClosing();
          Navigator.of(sheetContext).pop(result);
        },
      );
    },
  ).whenComplete(notifyClosing);
}

class _HeritageCancellationSheetContent extends StatefulWidget {
  const _HeritageCancellationSheetContent({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.keepLabel,
    required this.reasons,
    required this.localizedReasonLabels,
    required this.onKeep,
    required this.onConfirm,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String keepLabel;
  final List<String> reasons;
  final Map<String, String> localizedReasonLabels;
  final VoidCallback onKeep;
  final ValueChanged<String> onConfirm;

  @override
  State<_HeritageCancellationSheetContent> createState() =>
      _HeritageCancellationSheetContentState();
}

class _HeritageCancellationSheetContentState
    extends State<_HeritageCancellationSheetContent> {
  String? _selectedReason;

  @override
  void initState() {
    super.initState();
    if (widget.reasons.isNotEmpty) {
      _selectedReason = widget.reasons.first;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Directionality.of(context) == TextDirection.rtl;
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: palette.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(color: palette.line, width: 1),
          ),
          boxShadow: palette.controlShadow,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Grab handle + close icon row.
                Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: palette.line,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: IconButton(
                        onPressed: widget.onKeep,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: palette.secondary,
                        ),
                        style: IconButton.styleFrom(
                          backgroundColor: palette.surface,
                          minimumSize: const Size(36, 36),
                          padding: EdgeInsets.zero,
                          side: BorderSide(color: palette.line),
                        ),
                        tooltip: widget.keepLabel,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Soft Coral circular icon emblem.
                Center(
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: palette.coral.withValues(alpha: 0.14),
                    ),
                    child: Icon(
                      widget.reasons.isNotEmpty
                          ? Icons.cancel_outlined
                          : Icons.warning_amber_rounded,
                      size: 28,
                      color: palette.coral,
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Title.
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: palette.ink,
                    height: 1.25,
                    letterSpacing: isArabic ? 0 : -0.4,
                  ),
                ),
                const SizedBox(height: 6),

                // Message.
                Text(
                  widget.message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: palette.secondary,
                    height: 1.45,
                  ),
                ),

                // Optional reason selector cards.
                if (widget.reasons.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  for (var i = 0; i < widget.reasons.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _ReasonCard(
                      key: ValueKey('cancellation-reason-${widget.reasons[i]}'),
                      label: widget.localizedReasonLabels[widget.reasons[i]] ??
                          widget.reasons[i],
                      selected: _selectedReason == widget.reasons[i],
                      palette: palette,
                      fontFamily: fontFamily,
                      onTap: () {
                        setState(() => _selectedReason = widget.reasons[i]);
                      },
                    ),
                  ],
                ],

                const SizedBox(height: 22),

                // Side-by-side full-pill action buttons.
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: TextButton(
                          onPressed: widget.onKeep,
                          style: TextButton.styleFrom(
                            backgroundColor: palette.chipBg,
                            foregroundColor: palette.ink,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: Text(
                            widget.keepLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: fontFamily,
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: ElevatedButton(
                          onPressed: () {
                            final result = widget.reasons.isEmpty
                                ? 'confirmed'
                                : (_selectedReason ?? widget.reasons.first);
                            widget.onConfirm(result);
                          },
                          style: ElevatedButton.styleFrom(
                            elevation: 0,
                            backgroundColor: palette.coral,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: Text(
                            widget.confirmLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: fontFamily,
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReasonCard extends StatelessWidget {
  const _ReasonCard({
    super.key,
    required this.label,
    required this.selected,
    required this.palette,
    required this.fontFamily,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final HeritageHomePalette palette;
  final String fontFamily;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? palette.coral.withValues(alpha: 0.08) : palette.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? palette.coral : palette.line,
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: palette.ink,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? palette.coral : Colors.transparent,
                  border: Border.all(
                    color: selected ? palette.coral : palette.line,
                    width: selected ? 1.6 : 1.8,
                  ),
                ),
                child: selected
                    ? const Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: Colors.white,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-page polished Heritage view for cancelled or completed/terminal trips,
/// shared by both Rider and Driver experiences.
class HeritageTripEndedView extends StatelessWidget {
  const HeritageTripEndedView({
    super.key,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.onPrimary,
    this.isCancelled = true,
    this.icon,
    this.pickupLabel,
    this.destinationLabel,
    this.stopLabels = const [],
    this.routeBadge,
    this.verifiedKey,
    this.secondaryLabel,
    this.onSecondary,
    this.linkLabel,
    this.onLink,
  });

  final String title;
  final String message;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final bool isCancelled;
  final IconData? icon;
  final String? pickupLabel;
  final String? destinationLabel;
  final List<String> stopLabels;
  final String? routeBadge;
  final Key? verifiedKey;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final String? linkLabel;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Directionality.of(context) == TextDirection.rtl;
    final fontFamily =
        isArabic ? AppTextStyles.arabicFontFamily : AppTextStyles.fontFamily;
    final accentColor = isCancelled ? palette.coral : palette.aqua;
    final emblemIcon = icon ??
        (isCancelled
            ? Icons.cancel_outlined
            : Icons.check_circle_outline_rounded);
    final showRouteCard = pickupLabel != null &&
        pickupLabel!.trim().isNotEmpty &&
        destinationLabel != null &&
        destinationLabel!.trim().isNotEmpty;

    return ColoredBox(
      color: palette.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 24, 24, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                key: verifiedKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Centered RideX Heritage wordmark.
                    const Center(
                      child: RideXHeritageWordmark(fontSize: 28),
                    ),
                    const SizedBox(height: 36),

                    // Soft Coral (cancelled) or Aqua (completed) circular emblem.
                    Center(
                      child: Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accentColor.withValues(alpha: 0.14),
                          border: Border.all(
                            color: accentColor.withValues(alpha: 0.24),
                            width: 1.5,
                          ),
                        ),
                        child: Icon(
                          emblemIcon,
                          size: 34,
                          color: accentColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),

                    // Bold 24px w800 headline.
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: fontFamily,
                        fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: palette.ink,
                        height: 1.22,
                        letterSpacing: isArabic ? 0 : -0.5,
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Human-friendly subtitle.
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: fontFamily,
                        fontFamilyFallback: AppTextStyles.fontFamilyFallback,
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                        color: palette.secondary,
                        height: 1.5,
                      ),
                    ),

                    if (showRouteCard) ...[
                      const SizedBox(height: 26),
                      HeritageRouteSummaryCard(
                        pickupLabel: pickupLabel!,
                        destinationLabel: destinationLabel!,
                        stopLabels: stopLabels,
                        trailingBadge: routeBadge,
                        highlightDestination: !isCancelled,
                      ),
                    ],

                    const SizedBox(height: 32),

                    // Primary full-pill Iris CTA button.
                    Container(
                      height: 54,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: palette.shadowIris,
                      ),
                      child: ElevatedButton(
                        onPressed: onPrimary,
                        style: ElevatedButton.styleFrom(
                          elevation: 0,
                          backgroundColor: palette.iris,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                        ),
                        child: Text(
                          primaryLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: fontFamily,
                            fontFamilyFallback:
                                AppTextStyles.fontFamilyFallback,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),

                    if (secondaryLabel != null && onSecondary != null) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 50,
                        child: OutlinedButton(
                          onPressed: onSecondary,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.ink,
                            side: BorderSide(color: palette.line, width: 1.2),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                          ),
                          child: Text(
                            secondaryLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: fontFamily,
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],

                    if (linkLabel != null && onLink != null) ...[
                      const SizedBox(height: 10),
                      Center(
                        child: TextButton(
                          onPressed: onLink,
                          style: TextButton.styleFrom(
                            foregroundColor: palette.secondary,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                          ),
                          child: Text(
                            linkLabel!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: fontFamily,
                              fontFamilyFallback:
                                  AppTextStyles.fontFamilyFallback,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
