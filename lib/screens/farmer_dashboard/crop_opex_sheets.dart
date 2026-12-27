import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../models/crop_opex.dart';
import '../../providers/crop_opex_controller.dart';
import '../../widgets/crop_opex_widgets.dart';
import 'add_expenses_sheet.dart';
import '../../localization/app_phrases.dart';

const _sheetShape = RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24)));

/// What the farmer picked in the `+` sheet.
enum CropsQuickAction { addCrop, logExpense }

/// The sheet behind the centre `+` button: add a crop or log an expense.
Future<CropsQuickAction?> showCropsQuickActionsSheet(BuildContext context) {
  return showModalBottomSheet<CropsQuickAction>(
    context: context,
    shape: _sheetShape,
    // Grows (and scrolls) with large text instead of overflowing.
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetHandle(),
            const TrText('What do you want to do?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 14),
            _QuickActionTile(
              icon: Icons.eco_rounded,
              title: 'Add a new crop',
              subtitle: 'Publish a crop listing to the buyer marketplace.',
              onTap: () => Navigator.pop(ctx, CropsQuickAction.addCrop),
            ),
            const SizedBox(height: 10),
            _QuickActionTile(
              icon: Icons.receipt_long_rounded,
              title: 'Add a farm expense (OPEX)',
              subtitle: 'Seeds, fertilizer, inputs, fuel or labor for one crop.',
              onTap: () => Navigator.pop(ctx, CropsQuickAction.logExpense),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Opens the shared "Add expenses" form (every category at once) for the
/// Crops tab. With [cropId] the crop is fixed; otherwise the farmer picks one.
/// Completes with true when at least one expense was saved.
Future<bool> showAddExpenseSheet(BuildContext context, CropOpexController controller, {String? cropId}) async {
  controller.ensureLoaded();
  var saved = false;
  await showAddExpensesSheet(
    context,
    crops: () => [
      for (final c in controller.crops) ExpenseCropOption(id: c.id, name: c.name, emoji: c.emoji),
    ],
    cropsListenable: controller,
    cropsLoading: () => controller.isLoading || !controller.hasLoaded,
    cropId: cropId,
    save: controller.addExpense,
    onSaved: (_, _) => saved = true,
  );
  return saved;
}

/// Opens the shared "Edit expense" form for one of a crop's expenses.
/// Completes with true when the server saved the change; the crop's total and
/// the overall total update through [controller] right away.
Future<bool> showEditCropExpenseSheet(
  BuildContext context,
  CropOpexController controller, {
  required String cropId,
  required OpexExpense expense,
}) {
  final crop = controller.cropById(cropId);
  return showEditExpenseSheet(
    context,
    expense: expense,
    cropName: crop == null ? null : context.cropName('${crop.emoji} ${crop.name}'),
    save: (draft) => controller.updateExpense(cropId, expense, draft),
  );
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 40,
          height: 4,
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
        ),
      );
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: FarmerThemeColors.lightBg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(backgroundColor: FarmerThemeColors.primary, child: Icon(icon, color: Colors.white)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrText(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 2),
                    TrText(subtitle, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700))),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: FarmerThemeColors.dark),
            ],
          ),
        ),
      ),
    );
  }
}
