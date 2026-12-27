import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:intl/intl.dart';
import '../models/crop_opex.dart';
import '../utils/crop_icons.dart';
import '../localization/app_phrases.dart';

/// Farmer theme colours shared by the Crops / OPEX widgets.
class FarmerThemeColors {
  static const Color primary = Color(0xFF4CAF50);
  static const Color dark = Color(0xFF2E7D32);
  static const Color lightBg = Color(0xFFE8F5E9);
  static const Color pageBg = Color(0xFFF9FBF9);
}

final NumberFormat opexPeso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);
final NumberFormat opexPesoShort = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 0);
final DateFormat opexDate = DateFormat('MMM d, yyyy');

/// Small coloured pill with the crop's season stage.
class CropStageChip extends StatelessWidget {
  const CropStageChip({super.key, required this.stage});

  final CropStage stage;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: stage.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(stage.icon, size: 12, color: stage.color),
          const SizedBox(width: 4),
          // Shortened in a narrow card (large text) instead of overflowing.
          Flexible(
            child: TrText(
              stage.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: stage.color),
            ),
          ),
        ],
      ),
    );
  }
}

/// A crop tile: name, stage, expense count and its own total OPEX. With
/// [details] it is a dropdown: they show under the tile while [open].
class OpexCropCard extends StatelessWidget {
  const OpexCropCard({
    super.key,
    required this.crop,
    required this.onTap,
    this.onAddExpense,
    this.onRetry,
    this.open = false,
    this.details,
  });

  final OpexCrop crop;
  final VoidCallback onTap;
  final VoidCallback? onAddExpense;
  final VoidCallback? onRetry;
  final bool open;
  final Widget? details;

  @override
  Widget build(BuildContext context) {
    final total = crop.totalOpex;
    final count = crop.expenseCount;
    // The crop's own tint (as on the other screens) when its name gives the
    // same emoji; otherwise the usual light green.
    final cropIcon = CropIcons.cropIconFor(crop.name);
    final iconBg = cropIcon.emoji == crop.emoji ? cropIcon.color.withValues(alpha: 0.12) : FarmerThemeColors.lightBg;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: open ? FarmerThemeColors.primary.withValues(alpha: 0.5) : Colors.grey.shade200),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(12)),
                  child: TrText(crop.emoji, style: const TextStyle(fontSize: 24)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.cropName(crop.name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (crop.stage != null) CropStageChip(stage: crop.stage!),
                          if (!crop.isVisibleToBuyers)
                            TrText('Hidden', style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600))),
                        ],
                      ),
                      const SizedBox(height: 6),
                      _subtitle(context, count),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Kept narrow (shrunk with large text) so the crop name and
                // stage keep their room.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topRight,
                    child: _totalColumn(total),
                  ),
                ),
                if (details != null)
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.expand_more, color: FarmerThemeColors.dark),
                  ),
              ],
            ),
          ),
        ),
            if (details != null)
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.topCenter,
                child: open
                    ? Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 4), child: details)
                    : const SizedBox(width: double.infinity),
              ),
          ],
        ),
      ),
    );
  }

  Widget _totalColumn(double? total) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        TrText('Total expenses', style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600))),
        const SizedBox(height: 2),
        total == null
            ? (crop.isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: FarmerThemeColors.primary),
                  )
                : const TrText('—', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)))
            : TrText(
                opexPesoShort.format(total),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: FarmerThemeColors.dark),
              ),
        if (onAddExpense != null) ...[
          // Full-height button (48 px tap area) so it is easy to hit.
          TextButton.icon(
            onPressed: onAddExpense,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              foregroundColor: FarmerThemeColors.dark,
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            icon: const Icon(Icons.add, size: 16),
            label: const TrText('Expense'),
          ),
        ],
      ],
    );
  }

  Widget _subtitle(BuildContext context, int count) {
    if (!crop.expensesLoaded && crop.error != null) {
      return GestureDetector(
        onTap: onRetry,
        child: Text(
          context.tr(onRetry != null ? 'Couldn\'t load expenses · Tap to retry' : 'Couldn\'t load expenses'),
          style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.red.shade700)),
        ),
      );
    }
    if (!crop.expensesLoaded) {
      return TrText('Loading expenses…', style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)));
    }
    return TrText(
      count == 0 ? 'No expenses yet' : (count == 1 ? '1 expense' : '{count} expenses'),
      values: {'count': count},
      style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700)),
    );
  }
}

/// One OPEX line: category, note, date and amount. Tap it (or the pencil)
/// to edit; the bin deletes it.
class OpexExpenseTile extends StatelessWidget {
  const OpexExpenseTile({super.key, required this.expense, this.onEdit, this.onDelete});

  final OpexExpense expense;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = expense.category;
    final details = [
      if (expense.date != null) opexDate.format(expense.date!),
      if (expense.note != null) expense.note!,
    ].join(' · ');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      onTap: onEdit,
      leading: CircleAvatar(
        backgroundColor: c.color.withValues(alpha: 0.12),
        child: Icon(c.icon, color: c.color, size: 20),
      ),
      title: TrText(expense.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
      subtitle: details.isEmpty
          ? null
          : TrText(details, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TrText(opexPeso.format(expense.amount), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          if (onEdit != null)
            IconButton(
              tooltip: context.tr('Edit expense'),
              icon: const Icon(Icons.edit_outlined, color: FarmerThemeColors.dark, size: 20),
              onPressed: onEdit,
            ),
          if (onDelete != null)
            IconButton(
              tooltip: context.tr('Delete expense'),
              icon: Icon(Icons.delete_outline, color: Colors.grey.shade500, size: 20),
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }
}

/// Horizontal bars of spend per category for one crop.
class OpexCategoryBreakdown extends StatelessWidget {
  const OpexCategoryBreakdown({super.key, required this.totals});

  /// Category totals, largest first (see [OpexCrop.totalsByCategory]).
  final List<MapEntry<OpexCategory, double>> totals;

  @override
  Widget build(BuildContext context) {
    final sum = totals.fold<double>(0, (s, e) => s + e.value);
    if (sum <= 0) return const SizedBox.shrink();
    return Column(
      children: [
        for (final entry in totals)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(entry.key.icon, size: 14, color: entry.key.color),
                    const SizedBox(width: 6),
                    Expanded(child: TrText(entry.key.label, style: const TextStyle(fontSize: 13))),
                    TrText(
                      '${opexPesoShort.format(entry.value)}  ·  ${(entry.value / sum * 100).round()}%',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: entry.value / sum,
                    minHeight: 6,
                    backgroundColor: Colors.grey.shade200,
                    valueColor: AlwaysStoppedAnimation(entry.key.color),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Green summary banner with a total and a caption.
class OpexTotalBanner extends StatelessWidget {
  const OpexTotalBanner({super.key, required this.title, required this.total, required this.caption, this.trailing});

  final String title;
  final double total;
  final String caption;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [FarmerThemeColors.primary, FarmerThemeColors.dark]),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrText(title, style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                TrText(
                  opexPeso.format(total),
                  style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                TrText(caption, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
          ),
          // Never wider than half the banner, so large text can't push it off.
          if (trailing != null) Flexible(child: trailing!),
        ],
      ),
    );
  }
}
