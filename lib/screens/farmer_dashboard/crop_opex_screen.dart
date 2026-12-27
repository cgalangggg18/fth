import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../models/crop_opex.dart';
import '../../providers/crop_opex_controller.dart';
import '../../widgets/crop_opex_widgets.dart';
import '../../widgets/drop_section.dart';
import 'crop_info.dart';
import 'crop_opex_sheets.dart';
import 'farmer_orders_tab.dart' show FarmerOrdersController;
import '../../localization/app_phrases.dart';
import '../../widgets/app_header.dart';

/// One crop: its expense total, then its details, orders, spend per category
/// and every expense line as sections that open and close.
class CropOpexScreen extends StatelessWidget {
  const CropOpexScreen({
    super.key,
    required this.controller,
    required this.cropId,
    required this.orders,
    required this.onOpenListing,
  });

  final CropOpexController controller;
  final String cropId;
  final FarmerOrdersController orders;
  final OpenCropSheet onOpenListing;

  static Future<void> open(
    BuildContext context,
    CropOpexController controller,
    String cropId, {
    required FarmerOrdersController orders,
    required OpenCropSheet onOpenListing,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CropOpexScreen(
          controller: controller,
          cropId: cropId,
          orders: orders,
          onOpenListing: onOpenListing,
        ),
      ),
    );
  }

  void _snack(BuildContext context, String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText(message),
        backgroundColor: error ? Colors.red.shade700 : FarmerThemeColors.dark,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _addExpense(BuildContext context) async {
    final saved = await showAddExpenseSheet(context, controller, cropId: cropId);
    if (saved && context.mounted) _snack(context, 'Expense added.');
  }

  Future<void> _edit(BuildContext context, OpexExpense expense) async {
    final saved = await showEditCropExpenseSheet(context, controller, cropId: cropId, expense: expense);
    if (saved && context.mounted) _snack(context, 'Expense updated.');
  }

  Future<void> _delete(BuildContext context, OpexExpense expense) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Delete this expense?'),
        content: Text('${expense.label} · ${opexPeso.format(expense.amount)}\n\n${context.tr('This can\'t be undone.')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Delete', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final result = await controller.deleteExpense(cropId, expense.id);
    if (context.mounted) _snack(context, result.message, error: !result.success);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([controller, orders]),
      builder: (context, _) {
        final crop = controller.cropById(cropId);
        return Scaffold(
          backgroundColor: AppColors.page,
          appBar: pageAppBar(
          title: crop == null ? 'Crop expenses (OPEX)' : context.cropName('${crop.emoji} ${crop.name}'),
        ),
          floatingActionButton: crop == null
              ? null
              : FloatingActionButton.extended(
                  onPressed: controller.isSaving(cropId) ? null : () => _addExpense(context),
                  backgroundColor: FarmerThemeColors.primary,
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.add),
                  label: const TrText('Add expense', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
          // One section open at a time.
          body: crop == null ? _gone() : DropGroup(child: _body(context, crop)),
        );
      },
    );
  }

  Widget _gone() => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: TrText('This crop is no longer in your list.', textAlign: TextAlign.center),
        ),
      );

  Widget _body(BuildContext context, OpexCrop crop) {
    final expenses = crop.expensesNewestFirst;
    final saving = controller.isSaving(cropId);
    final listing = crop.listing;

    return RefreshIndicator(
      color: FarmerThemeColors.primary,
      onRefresh: () => controller.retryCrop(cropId),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          OpexTotalBanner(
            title: 'TOTAL EXPENSES (OPEX) FOR THIS CROP',
            total: crop.totalOpex ?? 0,
            caption: !crop.expensesLoaded
                ? (crop.error ?? 'Loading expenses…')
                : (crop.expenseCount == 1 ? '1 expense logged' : '${crop.expenseCount} expenses logged'),
            trailing: crop.stage == null
                ? null
                : Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16)),
                    child: CropStageChip(stage: crop.stage!),
                  ),
          ),
          if (saving) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(color: FarmerThemeColors.primary)),
          if (!crop.expensesLoaded && crop.error != null) ...[
            const SizedBox(height: 16),
            _RetryCard(message: crop.error!, onRetry: () => controller.retryCrop(cropId)),
          ],
          const SizedBox(height: 16),
          if (listing != null)
            ...cropInfoSections(
              crop: crop,
              listing: listing,
              orders: orders,
              onOpen: (section) => onOpenListing(listing, section),
            ),
          if (crop.expensesLoaded && expenses.isNotEmpty)
            DropSection(
              key: const ValueKey('Where the money went'),
              icon: Icons.pie_chart_outline,
              title: 'Where the money went',
              summary: '{category} is the largest',
              summaryValues: {'category': context.tr(crop.totalsByCategory.first.key.label)},
              child: OpexCategoryBreakdown(totals: crop.totalsByCategory),
            ),
          DropSection(
            key: const ValueKey('Expenses'),
            icon: Icons.receipt_long_outlined,
            title: 'Expenses',
            summary: !crop.expensesLoaded
                ? (crop.error == null ? 'Loading expenses…' : 'Couldn\'t load expenses')
                : (expenses.isEmpty ? 'No expenses yet' : (expenses.length == 1 ? '1 expense' : '{count} expenses')),
            summaryValues: {'count': expenses.length},
            child: _expenses(context, crop, expenses, saving),
          ),
        ],
      ),
    );
  }

  Widget _expenses(BuildContext context, OpexCrop crop, List<OpexExpense> expenses, bool saving) {
    if (!crop.expensesLoaded) {
      return crop.error == null
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator(color: FarmerThemeColors.primary)),
            )
          : const TrText('Couldn\'t load expenses');
    }
    if (expenses.isEmpty) {
      return TrText(
        'Log seeds, fertilizer, inputs, fuel and labor to see what this crop costs you.',
        style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.grey.shade700)),
      );
    }
    return Column(
      children: [
        for (int i = 0; i < expenses.length; i++) ...[
          if (i > 0) Divider(height: 1, color: Colors.grey.shade200),
          OpexExpenseTile(
            expense: expenses[i],
            onEdit: saving ? null : () => _edit(context, expenses[i]),
            onDelete: saving ? null : () => _delete(context, expenses[i]),
          ),
        ],
      ],
    );
  }
}

class _RetryCard extends StatelessWidget {
  const _RetryCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.pale(Colors.red.shade50),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.red.shade100),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: AppColors.ink(Colors.red.shade700)),
            const SizedBox(width: 10),
            Expanded(child: TrText(message, style: TextStyle(color: AppColors.ink(Colors.red.shade800), fontSize: 13))),
            TextButton(onPressed: onRetry, child: const TrText('Retry')),
          ],
        ),
      );
}
