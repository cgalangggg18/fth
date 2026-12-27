import 'package:flutter/material.dart';
import '../../widgets/crop_type_picker.dart' show ReferencePriceNote;
import '../../widgets/drop_section.dart';
import 'package:farmm/theme/app_theme.dart';

import '../../models/opex_item.dart';
import '../../services/listing_management_service.dart';
import 'add_expenses_sheet.dart';
import 'crop_sheet_common.dart';
import 'form_back_guard.dart';
import '../../localization/app_phrases.dart';
import '../../utils/capitalize_input.dart';

/// "Pricing" section of the crop detail sheet, step by step: the expenses,
/// the expected harvest (cost per kg), the profit per kg, and last the
/// suggested price they add up to, with a profit estimate.
class ListingPricingSection extends StatefulWidget {
  final String listingId;
  final double currentPricePerKg;
  final double availableStockKg;

  /// Bump this to make the tab re-read pricing (e.g. after the calendar's
  /// expected harvest changed).
  final int revision;

  /// Sets the listing's price; the sheet owns the listing PATCH.
  final Future<SheetOpResult> Function(double newPricePerKg) onApplyPrice;

  /// Called after an expense or markup change was saved.
  final VoidCallback onChanged;

  const ListingPricingSection({
    super.key,
    required this.listingId,
    required this.currentPricePerKg,
    required this.availableStockKg,
    required this.revision,
    required this.onApplyPrice,
    required this.onChanged,
  });

  @override
  State<ListingPricingSection> createState() => _ListingPricingSectionState();
}

/// Same categories as the "Add expenses" form.
final List<String> _quickTags = kExpenseQuickTags;

IconData _iconForTag(String tag) {
  final t = tag.toLowerCase();
  if (t.contains('seed')) return Icons.grass;
  if (t.contains('fertili')) return Icons.science_outlined;
  if (t.contains('labor') || t.contains('labour') || t.contains('wage')) return Icons.groups_outlined;
  if (t.contains('irrigat') || t.contains('water')) return Icons.water_drop_outlined;
  if (t.contains('transport') || t.contains('fuel') || t.contains('delivery')) return Icons.local_shipping_outlined;
  if (t.contains('pack')) return Icons.inventory_2_outlined;
  return Icons.receipt_long_outlined;
}

class _ListingPricingSectionState extends State<ListingPricingSection> {
  final _service = ListingManagementService.instance;

  ListingPricing? _pricing;
  bool _loadingPricing = true;
  String? _pricingError;

  List<ListingExpense>? _expenses;
  bool _loadingExpenses = true;
  String? _expensesError;

  bool _applyingPrice = false;
  int? _deletingExpenseId;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void didUpdateWidget(covariant ListingPricingSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) _loadPricing();
  }

  Future<void> _loadAll() => Future.wait([_loadPricing(), _loadExpenses()]);

  Future<void> _loadPricing() async {
    // Called from initState with _loadingPricing already true.
    if (!_loadingPricing) {
      setState(() {
        _loadingPricing = true;
        _pricingError = null;
      });
    }
    final result = await _service.fetchPricing(widget.listingId);
    if (!mounted) return;
    setState(() {
      _loadingPricing = false;
      if (result.success && result.data != null) {
        _pricing = result.data;
        _pricingError = null;
      } else {
        _pricingError = result.message;
      }
    });
  }

  Future<void> _loadExpenses() async {
    if (!_loadingExpenses) {
      setState(() {
        _loadingExpenses = true;
        _expensesError = null;
      });
    }
    final result = await _service.fetchExpenses(widget.listingId);
    if (!mounted) return;
    setState(() {
      _loadingExpenses = false;
      if (result.success && result.data != null) {
        _expenses = result.data;
        _expensesError = null;
      } else {
        _expensesError = result.message;
      }
    });
  }

  // --- actions ---------------------------------------------------------

  Future<void> _editMarkup() async {
    final pricing = _pricing;
    if (pricing == null) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _MarkupDialog(listingId: widget.listingId, currentMarkup: pricing.markupPerKg),
    );
    if (saved != true || !mounted) return;
    showSheetSnack(context, 'Profit per kg saved.');
    widget.onChanged();
    await _loadPricing();
  }

  Future<void> _useSuggestedPrice(double suggested) async {
    if (_applyingPrice) return;
    final newPrice = roundedToCents(suggested);
    if (newPrice <= 0) return;
    final oldPrice = widget.currentPricePerKg;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Use the suggested price?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _comparisonRow('Current price', '${formatPeso(oldPrice)} / kg', Colors.grey.shade700),
            const SizedBox(height: 8),
            _comparisonRow('New price', '${formatPeso(newPrice)} / kg', kSheetGreenDark),
            const SizedBox(height: 12),
            TrText(
              'This changes the price buyers see on this listing.',
              style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kSheetGreen, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Update price'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _applyingPrice = true);
    final result = await widget.onApplyPrice(newPrice);
    if (!mounted) return;
    setState(() => _applyingPrice = false);
    if (result.success) {
      showSheetSnack(context, 'Price updated to ${formatPeso(newPrice)} / kg.');
    } else {
      showSheetSnack(context, result.message, error: true);
    }
  }

  Widget _comparisonRow(String label, String value, Color color) {
    return Row(
      children: [
        Expanded(child: TrText(label, style: const TextStyle(fontSize: 13))),
        TrText(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
      ],
    );
  }

  Future<void> _openExpenseForm({ListingExpense? existing}) async {
    // Adding uses the shared form with every category at once; editing one
    // saved line keeps the single-expense form below.
    if (existing == null) {
      await showAddExpensesSheet(
        context,
        crops: () => [ExpenseCropOption(id: widget.listingId, name: '')],
        cropId: widget.listingId,
        onSaved: (count, total) {
          if (!mounted) return;
          showSheetSnack(context, count == 1 ? 'Expense added.' : '$count expenses added.');
          widget.onChanged();
          _loadAll();
        },
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // Back or a tap outside closes it, asking first about unsaved edits.
      enableDrag: false,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _ExpenseFormSheet(
        listingId: widget.listingId,
        existing: existing,
        knownExpenseIds: _expenses?.map((e) => e.id).toSet(),
        onSaved: (saved) => _onExpenseSaved(saved, existing),
      ),
    );
  }

  /// Runs even if the form was swiped away while its request was in flight.
  Future<void> _onExpenseSaved(ListingExpense? saved, ListingExpense? existing) async {
    if (!mounted) return;
    final current = _expenses;
    final patchLocally = saved != null && current != null;
    if (patchLocally) {
      setState(() {
        final list = List<ListingExpense>.from(current);
        final index = existing == null ? -1 : list.indexWhere((e) => e.id == existing.id);
        if (index >= 0) {
          list[index] = saved;
        } else {
          list.insert(0, saved);
        }
        _expenses = list;
      });
    }
    showSheetSnack(context, existing == null ? 'Expense added.' : 'Expense updated.');
    widget.onChanged();
    // The list was never loaded (or the server sent nothing back): re-read it
    // rather than show a partial list as if it were complete.
    await Future.wait([_loadPricing(), if (!patchLocally) _loadExpenses()]);
  }

  Future<void> _deleteExpense(ListingExpense expense) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Delete this expense?'),
        content: TrText(
          '${expense.tag.isEmpty ? 'Expense' : expense.tag} · ${formatPeso(expense.amount)}\n\n'
          'It will be removed from this crop\'s costs and the suggested price will be recalculated.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.ink(Colors.red.shade700)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deletingExpenseId = expense.id);
    final result = await _service.deleteExpense(widget.listingId, expense.id);
    if (!mounted) return;
    setState(() {
      _deletingExpenseId = null;
      if (result.success) {
        _expenses = (_expenses ?? const <ListingExpense>[]).where((e) => e.id != expense.id).toList();
      }
    });
    if (!result.success) {
      showSheetSnack(context, result.message, error: true);
      return;
    }
    showSheetSnack(context, 'Expense deleted.');
    widget.onChanged();
    await _loadPricing();
  }

  // --- UI --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: kSheetGreen,
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          SheetStepHeader(1, 'Your expenses', done: _expenses?.isNotEmpty ?? false),
          SheetStepBody(children: [_buildExpenses()]),
          ..._pricingSteps(),
        ],
      ),
    );
  }

  /// Steps 2 to 4, or their loading / error state.
  List<Widget> _pricingSteps() {
    final pricing = _pricing;
    if (pricing == null) {
      return [
        if (_loadingPricing)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator(color: kSheetGreen)),
          )
        else
          SheetErrorState(message: _pricingError ?? 'Couldn\'t load pricing.', onRetry: _loadPricing, compact: true),
      ];
    }
    final costs = pricing.totalExpenses ?? 0;
    final kg = pricing.expectedQuantityKg ?? 0;
    final costPerKg = costs > 0 && kg > 0 ? costs / kg : null;
    final markup = pricing.markupPerKg;

    return [
      SheetStepHeader(2, 'Expected harvest', done: kg > 0),
      SheetStepBody(
        children: [
          SheetCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _infoRow(
                  'Expected harvest',
                  kg > 0 ? formatKg(kg) : 'Not set',
                  hint: kg > 0 ? null : 'Set it in the Calendar tab',
                ),
                if (costPerKg != null)
                  _infoRow('Cost per kg', formatPeso(costPerKg), hint: '${formatPeso(costs)} ÷ ${formatKg(kg)}'),
              ],
            ),
          ),
        ],
      ),
      SheetStepHeader(3, 'Your profit per kg', done: markup > 0),
      SheetStepBody(
        children: [
          SheetCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${formatPeso(markup)} / kg',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _loadingPricing ? null : _editMarkup,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: TrText(markup > 0 ? 'Edit' : 'Add profit', style: const TextStyle(fontWeight: FontWeight.bold)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kSheetGreenDark,
                        side: const BorderSide(color: kSheetGreen),
                      ),
                    ),
                  ],
                ),
                if (markup <= 0) ...[
                  const SizedBox(height: 6),
                  _warning('No profit added yet. The suggested price only covers your costs.'),
                ],
              ],
            ),
          ),
        ],
      ),
      SheetStepHeader(4, 'Suggested price', done: pricing.suggestedPricePerKg != null),
      SheetStepBody(
        last: true,
        children: [
          _buildSuggestedCard(pricing, costPerKg),
          // Staff's market price for this crop type, beside the suggestion.
          if (pricing.referencePrice != null) ...[
            const SizedBox(height: 10),
            ReferencePriceNote(price: pricing.referencePrice),
          ],
          const SizedBox(height: 12),
          _buildProfit(pricing),
        ],
      ),
    ];
  }

  Widget _warning(String text, {Map<String, Object?>? values}) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, size: 16, color: Color(0xFFE65100)),
          const SizedBox(width: 6),
          Expanded(
            child: TrText(
              text,
              values: values,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFFE65100)),
            ),
          ),
        ],
      );

  /// Cost + profit = the suggested price, next to the current one.
  Widget _buildSuggestedCard(ListingPricing pricing, double? costPerKg) {
    final suggested = pricing.suggestedPricePerKg;
    final current = widget.currentPricePerKg;
    final matches = suggested != null && (suggested - current).abs() < 0.005;
    // Show the sum only when it really gives the server's figure.
    final addsUp =
        suggested != null && costPerKg != null && (costPerKg + pricing.markupPerKg - suggested).abs() < 0.02;

    return SheetCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loadingPricing) ...[
            const LinearProgressIndicator(color: kSheetGreen, minHeight: 2),
            const SizedBox(height: 10),
          ],
          if (_pricingError != null) ...[
            TrText(
              'Showing the last loaded figures. $_pricingError',
              style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.red.shade700)),
            ),
            const SizedBox(height: 8),
          ],
          if (suggested != null) ...[
            if (addsUp) ...[
              _infoRow('Cost per kg', formatPeso(costPerKg)),
              _infoRow('Your profit per kg', '+ ${formatPeso(pricing.markupPerKg)}'),
              const Divider(height: 16),
            ],
            Text(
              '${formatPeso(suggested)} / kg',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: kSheetGreenDark),
            ),
            const SizedBox(height: 4),
            _infoRow('Your current price', '${formatPeso(current)} / kg'),
            if (!matches && suggested < current) ...[
              const SizedBox(height: 4),
              _warning('This is lower than your current price.'),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                // Never offer a price that would be saved as ₱0.00.
                onPressed: (_applyingPrice || matches || roundedToCents(suggested) <= 0)
                    ? null
                    : () => _useSuggestedPrice(suggested),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kSheetGreen,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: _applyingPrice ? const ButtonSpinner() : const Icon(Icons.price_check),
                label: TrText(
                  matches ? 'Your price matches the suggestion' : 'Use suggested price',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ] else ...[
            _infoRow('Your current price', '${formatPeso(current)} / kg'),
            const SizedBox(height: 6),
            _warning(pricing.unavailableExplanation ?? 'A suggested price is not available yet.'),
          ],
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value, {String? hint}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrText(label, style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700))),
                if (hint != null) TrText(hint, style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
              ],
            ),
          ),
          TrText(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  /// What the farmer would earn at the current price, as a dropdown.
  Widget _buildProfit(ListingPricing pricing) {
    final price = widget.currentPricePerKg;
    final expectedKg = pricing.expectedQuantityKg;
    final stockKg = widget.availableStockKg;
    final costs = pricing.totalExpenses ?? 0;

    final bool useExpected = expectedKg != null && expectedKg > 0;
    final double? basisKg = useExpected ? expectedKg : (stockKg > 0 ? stockKg : null);

    if (basisKg == null || price <= 0) {
      return SheetCard(
        child: TrText(
          price <= 0
              ? 'Set a price above ₱0 to estimate profit.'
              : 'Set the expected harvest in the Calendar tab (or add stock) to estimate profit.',
          style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700)),
        ),
      );
    }

    final revenue = basisKg * price;
    final profit = revenue - costs;
    final positive = profit >= 0;

    return DropSection(
      icon: Icons.savings_outlined,
      title: 'Estimated profit at your current price',
      summary: formatPeso(profit),
      color: kSheetGreenDark,
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _infoRow(
            useExpected ? 'Expected revenue' : 'Revenue from available stock',
            formatPeso(revenue),
            hint: '${formatKg(basisKg)} × ${formatPeso(price)} / kg',
          ),
          _infoRow('Total expenses', '− ${formatPeso(costs)}'),
          const Divider(height: 16),
          Row(
            children: [
              const Expanded(
                child: TrText('Estimated profit', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              ),
              TrText(
                formatPeso(profit),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: positive ? kSheetGreenDark : AppColors.ink(Colors.red.shade700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TrText(
            useExpected
                ? 'Estimate only: assumes the whole expected harvest sells at your current price, '
                    'and counts only the expenses recorded here.'
                : 'Estimate only: expected harvest is not set, so this uses your available stock at your '
                    'current price and counts only the expenses recorded here.',
            style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
          ),
        ],
      ),
    );
  }

  Widget _buildExpenses() {
    final expenses = _expenses;
    if (expenses == null) {
      if (_loadingExpenses) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator(color: kSheetGreen)),
        );
      }
      return SheetErrorState(
        message: _expensesError ?? 'Couldn\'t load expenses.',
        onRetry: _loadExpenses,
        compact: true,
      );
    }

    if (expenses.isEmpty) {
      return SheetEmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'No expenses recorded yet',
        message: 'Add seeds, fertilizer, labor and other costs to get a suggested price and a profit estimate.',
        action: OutlinedButton.icon(
          onPressed: () => _openExpenseForm(),
          icon: const Icon(Icons.add),
          label: const TrText('Add expense'),
          style: OutlinedButton.styleFrom(foregroundColor: kSheetGreenDark),
        ),
      );
    }

    final total = expenses.fold<double>(0, (sum, e) => sum + e.amount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropSection(
          icon: Icons.receipt_long_outlined,
          title: 'Total: {total}',
          titleValues: {'total': formatPeso(total)},
          summary: expenses.length == 1 ? '1 expense' : '{count} expenses',
          summaryValues: {'count': expenses.length},
          color: kSheetGreenDark,
          child: _expenseList(expenses),
        ),
        OutlinedButton.icon(
          onPressed: () => _openExpenseForm(),
          icon: const Icon(Icons.add, size: 18),
          label: const TrText('Add expense', style: TextStyle(fontWeight: FontWeight.bold)),
          style: OutlinedButton.styleFrom(
            foregroundColor: kSheetGreenDark,
            side: const BorderSide(color: kSheetGreen),
            minimumSize: const Size(0, 44),
          ),
        ),
      ],
    );
  }

  Widget _expenseList(List<ListingExpense> expenses) {
    return Column(
        children: [
          if (_loadingExpenses) const LinearProgressIndicator(color: kSheetGreen, minHeight: 2),
          if (_expensesError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TrText(
                'Showing the last loaded list. $_expensesError',
                style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.red.shade700)),
              ),
            ),
          for (int i = 0; i < expenses.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _expenseTile(expenses[i]),
          ],
        ],
    );
  }

  Widget _expenseTile(ListingExpense expense) {
    final deleting = _deletingExpenseId == expense.id;
    final busy = _deletingExpenseId != null;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      horizontalTitleGap: 10,
      leading: CircleAvatar(
        backgroundColor: AppColors.pale(kSheetGreenLight),
        child: Icon(_iconForTag(expense.tag), color: kSheetGreenDark, size: 20),
      ),
      title: TrText(
        expense.tag.isEmpty ? 'Untitled expense' : expense.tag,
        style: const TextStyle(fontWeight: FontWeight.w600),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: TrText(
        expense.expenseDate == null ? 'No date' : formatSheetDate(expense.expenseDate!),
        style: const TextStyle(fontSize: 12),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TrText(formatPeso(expense.amount), style: const TextStyle(fontWeight: FontWeight.bold)),
          if (deleting)
            const Padding(
              padding: EdgeInsets.all(12),
              child: ButtonSpinner(color: kSheetGreen),
            )
          else
            PopupMenuButton<String>(
              enabled: !busy,
              tooltip: 'Expense actions',
              onSelected: (action) {
                if (action == 'edit') _openExpenseForm(existing: expense);
                if (action == 'delete') _deleteExpense(expense);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: TrText('Edit')),
                PopupMenuItem(value: 'delete', child: TrText('Delete', style: TextStyle(color: Colors.red))),
              ],
            ),
        ],
      ),
      onTap: busy ? null : () => _openExpenseForm(existing: expense),
    );
  }
}

/// Edits the markup per kg. Stays open with a spinner until the PATCH
/// finishes; pops `true` only when the server accepted it.
class _MarkupDialog extends StatefulWidget {
  final String listingId;
  final double currentMarkup;

  const _MarkupDialog({required this.listingId, required this.currentMarkup});

  @override
  State<_MarkupDialog> createState() => _MarkupDialogState();
}

class _MarkupDialogState extends State<_MarkupDialog> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.currentMarkup.toStringAsFixed(2));
  String? _fieldError;
  String? _serverError;
  bool _saving = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = parseAmount(_ctrl.text);
    if (value == null) {
      setState(() => _fieldError = 'Enter an amount');
      return;
    }
    if (value < 0) {
      setState(() => _fieldError = 'Profit per kg can\'t be negative');
      return;
    }
    setState(() {
      _fieldError = null;
      _serverError = null;
      _saving = true;
    });
    final result = await ListingManagementService.instance.updateMarkup(widget.listingId, value);
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _serverError = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FormBackGuard(
      saving: _saving,
      hasChanges: () => _ctrl.text.trim() != widget.currentMarkup.toStringAsFixed(2),
      child: AlertDialog(
        title: const TrText('Your profit per kg (markup)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TrText(
              'Profit you add on top of your cost per kg when the suggested price is worked out.',
              style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              enabled: !_saving,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                prefixText: '₱ ',
                suffixText: '/ kg',
                errorText: _fieldError,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onSubmitted: (_) => _saving ? null : _save(),
            ),
            if (_serverError != null) ...[
              const SizedBox(height: 12),
              FormErrorBanner(_serverError!),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const TrText('Cancel'),
          ),
          ElevatedButton(
            onPressed: _saving ? null : _save,
            style: ElevatedButton.styleFrom(backgroundColor: kSheetGreen, foregroundColor: Colors.white),
            child: _saving ? const ButtonSpinner() : const TrText('Save'),
          ),
        ],
      ),
    );
  }
}

/// Add or edit one expense. Stays open (keeping the input) until the server
/// accepts it, reports the saved expense through [onSaved], then closes.
class _ExpenseFormSheet extends StatefulWidget {
  final String listingId;
  final ListingExpense? existing;
  /// The saved expense, or null when the server accepted it without echoing
  /// it back (the list is then re-read).
  final ValueChanged<ListingExpense?> onSaved;

  /// Ids of the expenses already saved (null if the list never loaded). Lets
  /// a slow "add" be checked against the server instead of being sent twice.
  final Set<int>? knownExpenseIds;

  const _ExpenseFormSheet({required this.listingId, this.existing, required this.onSaved, this.knownExpenseIds});

  @override
  State<_ExpenseFormSheet> createState() => _ExpenseFormSheetState();
}

class _ExpenseFormSheetState extends State<_ExpenseFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _tagCtrl = TextEditingController(text: widget.existing?.tag ?? '');
  late final TextEditingController _amountCtrl = TextEditingController(
    text: widget.existing == null ? '' : widget.existing!.amount.toStringAsFixed(2),
  );
  late DateTime? _date = widget.existing?.expenseDate;
  bool _saving = false;
  String? _serverError;

  bool get _isEdit => widget.existing != null;

  /// The expense endpoint can't clear a date once set, so only allow clearing
  /// one the farmer picked in this form.
  bool get _canClearDate => !_isEdit || widget.existing!.expenseDate == null;

  /// The form differs from what it opened with.
  bool get _hasChanges {
    final e = widget.existing;
    return _tagCtrl.text.trim() != (e?.tag ?? '') ||
        _amountCtrl.text.trim() != (e == null ? '' : e.amount.toStringAsFixed(2)) ||
        _date != e?.expenseDate;
  }

  @override
  void dispose() {
    _tagCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    // An expense is money already spent, so future dates can't be picked.
    // An older saved future date starts the picker at today.
    final now = DateTime.now();
    final last = DateTime(now.year, now.month, now.day);
    final current = _date;
    var initial = current == null ? last : DateTime(current.year, current.month, current.day);
    var first = DateTime(now.year - 10);
    if (initial.isAfter(last)) initial = last;
    if (initial.isBefore(first)) first = initial;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: 'EXPENSE DATE',
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final tag = _tagCtrl.text.trim();
    final amount = parseAmount(_amountCtrl.text)!;
    final service = ListingManagementService.instance;
    final ListingOpResult<ListingExpense> result;

    if (_isEdit) {
      final before = widget.existing!;
      final tagChanged = tag != before.tag;
      final amountChanged = amount.toStringAsFixed(2) != before.amount.toStringAsFixed(2);
      final beforeDate = before.expenseDate == null ? null : apiDate(before.expenseDate!);
      final afterDate = _date == null ? null : apiDate(_date!);
      final dateChanged = afterDate != beforeDate && _date != null;
      if (!tagChanged && !amountChanged && !dateChanged) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        _saving = true;
        _serverError = null;
      });
      result = await service.updateExpense(
        widget.listingId,
        before.id,
        tag: tagChanged ? tag : null,
        amount: amountChanged ? amount : null,
        date: dateChanged ? _date : null,
      );
    } else {
      setState(() {
        _saving = true;
        _serverError = null;
      });
      result = await service.addExpense(
        widget.listingId,
        tag: tag,
        amount: amount,
        date: _date,
        idsBefore: widget.knownExpenseIds,
      );
    }

    // Report a saved expense even if this sheet was swiped away meanwhile.
    if (result.success) widget.onSaved(result.data);
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = false;
      _serverError = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentTag = _tagCtrl.text.trim().toLowerCase();
    return FormBackGuard(
      isSheet: true,
      saving: _saving,
      hasChanges: () => _hasChanges,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrText(
                  _isEdit ? 'EDIT EXPENSE' : 'ADD EXPENSE',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: kSheetGreenDark),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final tag in _quickTags)
                      ChoiceChip(
                        label: TrText(tag),
                        selected: currentTag == tag.toLowerCase(),
                        selectedColor: kSheetGreenLight,
                        onSelected: _saving
                            ? null
                            : (_) => setState(() {
                                  _tagCtrl.text = tag;
                                  _serverError = null;
                                }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  inputFormatters: [CapitalizeInput.sentences],
                  controller: _tagCtrl,
                  enabled: !_saving,
                  maxLength: 100,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() => _serverError = null),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Pick a tag or type what it was for' : null,
                  decoration: InputDecoration(
                    labelText: 'What was it for?',
                    hintText: 'e.g. Seeds, or "Hired tractor"',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 4),
                TextFormField(
                  controller: _amountCtrl,
                  enabled: !_saving,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() => _serverError = null),
                  validator: (v) {
                    final value = parseAmount(v ?? '');
                    if (value == null) return 'Enter the amount';
                    if (roundedToCents(value) <= 0) return 'Amount must be at least ₱0.01';
                    return null;
                  },
                  decoration: InputDecoration(
                    labelText: 'Amount',
                    prefixText: '₱ ',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _saving ? null : _pickDate,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Date (optional)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      suffixIcon: (_date != null && _canClearDate)
                          ? IconButton(
                              tooltip: 'Clear date',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: _saving ? null : () => setState(() => _date = null),
                            )
                          : const Icon(Icons.calendar_month, color: kSheetGreen),
                    ),
                    child: TrText(
                      _date == null ? 'Not set' : formatSheetDate(_date!),
                      style: TextStyle(color: _date == null ? Colors.grey.shade500 : AppColors.text),
                    ),
                  ),
                ),
                if (_serverError != null) ...[
                  const SizedBox(height: 12),
                  FormErrorBanner(_serverError!),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kSheetGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _saving
                        ? const ButtonSpinner()
                        : TrText(
                            _isEdit ? 'Save expense' : 'Add expense',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
