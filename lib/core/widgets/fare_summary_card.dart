import 'package:flutter/material.dart';
import 'package:ridex/core/utils/money_utils.dart';
import 'package:ridex/features/rider_home/presentation/widgets/heritage_home_tokens.dart';

@immutable
class FareSummaryItem {
  const FareSummaryItem({required this.label, required this.amount});

  final String label;
  final double amount;
}

class FareSummaryCard extends StatelessWidget {
  const FareSummaryCard({
    super.key,
    required this.total,
    this.items = const [],
    this.title = 'Fare summary',
    this.isEstimate = false,
    this.note,
  });

  final double total;
  final List<FareSummaryItem> items;
  final String title;
  final bool isEstimate;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final palette = HeritageHomePalette.of(context);
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final totalLabel = isArabic ? 'الإجمالي' : 'Total';
    final totalText = isArabic
        ? '${total.toStringAsFixed(2)} د.أ'
        : formatMoney(total);

    return Semantics(
      container: true,
      label: '$title, total $totalText',
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: palette.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: palette.ink,
                    ),
                  ),
                ),
                if (isEstimate)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: palette.soft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      isArabic ? 'تقديري' : 'Estimate',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: palette.iris,
                      ),
                    ),
                  ),
              ],
            ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final item in items) ...[
                _FareRow(
                  label: item.label,
                  amount: item.amount,
                  palette: palette,
                  isArabic: isArabic,
                ),
                const SizedBox(height: 6),
              ],
              Divider(color: palette.line, height: 18),
            ] else
              const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    totalLabel,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                ),
                Text(
                  totalText,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: palette.iris,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            if (note != null) ...[
              const SizedBox(height: 10),
              Text(
                note!,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: palette.secondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FareRow extends StatelessWidget {
  const _FareRow({
    required this.label,
    required this.amount,
    required this.palette,
    required this.isArabic,
  });

  final String label;
  final double amount;
  final HeritageHomePalette palette;
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    final amountText = isArabic
        ? '${amount.toStringAsFixed(2)} د.أ'
        : formatMoney(amount);
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              color: palette.secondary,
            ),
          ),
        ),
        Text(
          amountText,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: palette.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
