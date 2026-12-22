import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';

import '../../localization/app_phrases.dart';
import '../../models/crop_opex.dart';
import '../../utils/crop_today.dart';
import 'crop_sheet_common.dart';

/// "Growing · Day 25 of 68 · 43 days until harvest", with a progress bar,
/// what to do next, and one-tap buttons.
class CropTodayCard extends StatelessWidget {
  final CropToday today;

  /// Null hides the button.
  final VoidCallback? onPlanted;
  final VoidCallback? onHarvesting;

  const CropTodayCard({super.key, required this.today, this.onPlanted, this.onHarvesting});

  @override
  Widget build(BuildContext context) {
    final t = today;
    final color = t.stage.color;
    return SheetCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(t.stage.icon, color: color, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrText(t.stage.label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
                    if (t.headline != null)
                      TrText(
                        t.headline!.text,
                        values: t.headline!.values,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.text),
                      ),
                    if (t.detail != null)
                      TrText(
                        t.detail!.text,
                        values: t.detail!.values,
                        style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (t.progress != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: t.progress,
                minHeight: 8,
                color: color,
                backgroundColor: Colors.grey.shade200,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TrText('Planting', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                TrText('Harvest', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ],
            ),
          ],
          if (t.next != null) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.arrow_circle_right_outlined, size: 18, color: kSheetGreenDark),
                const SizedBox(width: 8),
                Expanded(
                  child: TrText(
                    t.next!.text,
                    values: t.next!.values,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kSheetGreenDark),
                  ),
                ),
              ],
            ),
          ],
          if (onPlanted != null) _button(Icons.spa_outlined, 'I planted today', onPlanted!),
          if (onHarvesting != null) _button(Icons.agriculture_outlined, 'I started harvesting today', onHarvesting!),
        ],
      ),
    );
  }

  Widget _button(IconData icon, String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 18),
          label: TrText(label, style: const TextStyle(fontWeight: FontWeight.bold)),
          style: OutlinedButton.styleFrom(
            foregroundColor: kSheetGreenDark,
            side: const BorderSide(color: kSheetGreen),
            minimumSize: const Size(0, 46),
          ),
        ),
      );
}
