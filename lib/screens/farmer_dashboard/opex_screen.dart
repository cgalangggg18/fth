import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../models/opex_item.dart';
import '../../services/farm_service.dart';
import '../../services/listing_management_service.dart';
import '../../services/opex_service.dart';

const Color _primaryGreen = Color(0xFF4CAF50);
const Color _darkGreen = Color(0xFF2E7D32);
const Color _lightGreenBg = Color(0xFFE8F5E9);

final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);
final NumberFormat _kgNumber = NumberFormat.decimalPattern('en_PH');
final DateFormat _dateFormat = DateFormat('MMM d, yyyy');

String _kg(double value) => '${_kgNumber.format(value)} kg';
String _crops(int n) => n == 1 ? '1 crop' : '$n crops';

const TextStyle _sectionLabel = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.bold,
  color: _darkGreen,
  letterSpacing: 0.8,
);
const TextStyle _metricLabel = TextStyle(
  fontSize: 10,
  fontWeight: FontWeight.bold,
  color: Colors.grey,
  letterSpacing: 0.8,
);

/// Farmer expenses per crop listing, with a profit estimate. All figures come
/// from `/api/farmers/listings/<id>/expenses|pricing|calendar/`.
class OpexScreen extends StatefulWidget {
  const OpexScreen({super.key});

  @override
  State<OpexScreen> createState() => _OpexScreenState();
}

class _OpexScreenState extends State<OpexScreen> {
  final OpexService _service = OpexService.instance;

  /// Farm filter; null means all farms. Starts from the farm selected
  /// elsewhere in the app.
  int? _farmFilter;

  /// Expenses whose delete request is in flight.
  final Set<int> _deletingExpenseIds = {};

  @override
  void initState() {
    super.initState();
    _farmFilter = FarmService.instance.selectedFarmId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _service.refresh();
      // Farm names for the filter chips; ids are shown if this fails.
      if (FarmService.instance.farms.isEmpty && !FarmService.instance.isLoading) {
        FarmService.instance.fetchFarms();
      }
    });
  }

  List<OpexListingEntry> _visibleEntries(List<OpexListingEntry> all) {
    final farm = _farmFilter;
    if (farm == null) return all;
    return all.where((e) => e.listing.farmId == null || e.listing.farmId == farm).toList();
  }

  List<int> _farmIds(List<OpexListingEntry> all) {
    final ids = <int>{
      for (final e in all)
        if (e.listing.farmId != null) e.listing.farmId!,
    };
    if (_farmFilter != null) ids.add(_farmFilter!);
    return ids.toList()..sort();
  }

  String _farmLabel(int id) {
    for (final farm in FarmService.instance.farms) {
      if (farm.id == id && farm.name.trim().isNotEmpty) return farm.name.trim();
    }
    return 'Farm #$id';
  }

  // --- Actions --------------------------------------------------------------

  Future<void> _openExpenseSheet({
    required List<OpexListingEntry> entries,
    String? initialListingId,
    ListingExpense? existing,
  }) async {
    final message = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // The sheet must stay open until the server answers.
      enableDrag: false,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _ExpenseFormSheet(
        entries: entries,
        initialListingId: initialListingId,
        existing: existing,
      ),
    );
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: _darkGreen, behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _confirmDelete(OpexListingEntry entry, ListingExpense expense) async {
    final tag = expense.tag.trim().isEmpty ? 'Untagged' : expense.tag.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete this expense?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text(
          '"$tag" (${_peso.format(expense.amount)}) will be removed from ${entry.displayName}. This can\'t be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deletingExpenseIds.add(expense.id));
    final result = await _service.deleteExpense(entry.listingId, expense.id);
    if (!mounted) return;
    setState(() => _deletingExpenseIds.remove(expense.id));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.message.isNotEmpty
              ? result.message
              : (result.success ? 'Expense deleted.' : 'Couldn\'t delete the expense. Please try again.'),
        ),
        backgroundColor: result.success ? _darkGreen : Colors.red.shade700,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // --- Build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_service, FarmService.instance]),
      builder: (context, _) {
        final all = _service.entries;
        final visible = _visibleEntries(all);
        final canAdd = _service.hasLoaded && visible.isNotEmpty;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Expenses & Profit', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            backgroundColor: Colors.white,
            foregroundColor: Colors.black87,
            elevation: 0.5,
          ),
          floatingActionButton: canAdd
              ? FloatingActionButton.extended(
                  onPressed: () => _openExpenseSheet(entries: visible),
                  backgroundColor: _primaryGreen,
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.add),
                  label: const Text('Add expense', style: TextStyle(fontWeight: FontWeight.bold)),
                )
              : null,
          body: RefreshIndicator(
            color: _primaryGreen,
            onRefresh: _service.refresh,
            child: _buildBody(all, visible),
          ),
        );
      },
    );
  }

  Widget _buildBody(List<OpexListingEntry> all, List<OpexListingEntry> visible) {
    final listingsError = _service.listingsError;

    if (all.isEmpty) {
      if (listingsError != null && !_service.isLoadingListings) {
        return _ScrollableMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Couldn\'t load your crops',
          message: listingsError,
          actionLabel: 'Try again',
          onAction: _service.refresh,
          isError: true,
        );
      }
      if (!_service.hasLoaded || _service.isLoadingListings) {
        return const _ScrollableLoading();
      }
      return _ScrollableMessage(
        icon: Icons.receipt_long_outlined,
        title: 'No crops published yet',
        message: 'Expenses are tracked per crop listing. Publish a crop first '
            '(Home > Add Crop), then come back to log its seeds, fertilizer, '
            'labor and other costs.',
        actionLabel: 'Back to Home',
        onAction: () => Navigator.of(context).maybePop(),
      );
    }

    final farmIds = _farmIds(all);
    final children = <Widget>[
      if (_service.isLoadingListings)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: LinearProgressIndicator(minHeight: 2, color: _primaryGreen, backgroundColor: _lightGreenBg),
        ),
      if (listingsError != null) _buildRefreshErrorBanner(listingsError),
      if (farmIds.length > 1 || _farmFilter != null) _buildFarmFilter(farmIds),
    ];

    if (visible.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 8),
          child: Column(
            children: [
              const Icon(Icons.agriculture_outlined, size: 52, color: _primaryGreen),
              const SizedBox(height: 12),
              Text(
                'No crops on ${_farmLabel(_farmFilter!)}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              const Text(
                'Publish a crop for this farm, or look at all your farms.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => setState(() => _farmFilter = null),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _darkGreen,
                  side: const BorderSide(color: _primaryGreen),
                ),
                child: const Text('Show all farms'),
              ),
            ],
          ),
        ),
      );
    } else {
      final summary = OpexSummary.of(visible);
      final expandByDefault = visible.length <= 2;
      children.addAll([
        _buildSummaryCard(summary),
        const SizedBox(height: 16),
        _buildBreakdownCard(visible, summary),
        const SizedBox(height: 20),
        Row(
          children: [
            const Text('EXPENSES BY CROP', style: _sectionLabel),
            const Spacer(),
            Text(_crops(visible.length), style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
        const SizedBox(height: 10),
        for (final entry in visible) _buildListingCard(entry, visible, expandByDefault),
        if (_service.mayHaveMoreListings)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Totals cover the first ${OpexService.listingsLimit} crop listings loaded. '
              'Listings beyond that are not included.',
              style: TextStyle(fontSize: 11, color: Colors.grey, fontStyle: FontStyle.italic),
            ),
          ),
      ]);
    }

    // Room for the floating "Add expense" button.
    children.add(const SizedBox(height: 88));

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: children,
    );
  }

  Widget _buildRefreshErrorBanner(String message) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade100),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_outlined, color: Colors.red.shade400, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Couldn\'t refresh your crops. Showing the last loaded data. $message',
              style: TextStyle(fontSize: 12, color: Colors.red.shade800),
            ),
          ),
          TextButton(
            onPressed: _service.isLoadingListings ? null : _service.refresh,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildFarmFilter(List<int> farmIds) {
    Widget chip(String label, int? farmId) {
      final selected = _farmFilter == farmId;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => setState(() => _farmFilter = farmId),
          selectedColor: _lightGreenBg,
          side: BorderSide(color: selected ? _primaryGreen : Colors.grey.shade300),
          labelStyle: TextStyle(
            color: selected ? _darkGreen : Colors.black87,
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          ),
          checkmarkColor: _darkGreen,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            chip('All farms', null),
            for (final id in farmIds) chip(_farmLabel(id), id),
          ],
        ),
      ),
    );
  }

  // --- Summary --------------------------------------------------------------

  Widget _buildSummaryCard(OpexSummary s) {
    final ready = !s.isLoading;
    // Profit and margin would be inflated if some costs or revenue were
    // missing, so they are only shown when every crop loaded.
    final complete = s.isComplete;
    final profit = s.estimatedProfit;
    final margin = s.marginPercent;
    final done = s.listingCount - s.loadingCount;
    final noExpensesLoaded = s.expensesCountedCount == 0 && s.expensesMissingCount > 0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _primaryGreen.withValues(alpha: 0.3), width: 1.5),
        boxShadow: [
          BoxShadow(color: _primaryGreen.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('PROFIT ESTIMATE', style: _sectionLabel),
              const SizedBox(width: 8),
              const _Tag(label: 'Estimate', color: _darkGreen, background: _lightGreenBg),
              const Spacer(),
              Flexible(
                child: Text(
                  _farmFilter == null ? 'All farms' : _farmLabel(_farmFilter!),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _Metric(
                  label: 'TOTAL EXPENSES',
                  value: ready && !noExpensesLoaded ? _peso.format(s.totalExpenses) : '—',
                  color: Colors.red.shade600,
                ),
              ),
              Container(
                height: 36,
                width: 1,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: Colors.grey.shade200,
              ),
              Expanded(
                child: _Metric(
                  label: 'EXPECTED REVENUE',
                  value: ready ? _peso.format(s.expectedRevenue) : '—',
                  color: Colors.blue.shade700,
                  alignEnd: true,
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                child: _Metric(
                  label: 'ESTIMATED PROFIT',
                  value: complete ? _peso.format(profit) : '—',
                  color: !complete ? Colors.grey : (profit >= 0 ? _darkGreen : Colors.red),
                  large: true,
                ),
              ),
              _Metric(
                label: 'MARGIN',
                value: complete && margin != null ? '${margin.toStringAsFixed(1)}%' : '—',
                color: complete && margin != null && margin < 0 ? Colors.red : Colors.black87,
                alignEnd: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!ready) ...[
            LinearProgressIndicator(
              value: s.listingCount == 0 ? null : done / s.listingCount,
              minHeight: 4,
              color: _primaryGreen,
              backgroundColor: _lightGreenBg,
              borderRadius: BorderRadius.circular(2),
            ),
            const SizedBox(height: 6),
            Text(
              'Loading expenses for crop $done of ${s.listingCount}…',
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ] else
            ..._summaryNotes(s),
        ],
      ),
    );
  }

  List<Widget> _summaryNotes(OpexSummary s) {
    final notes = <(String, bool)>[];

    final basis = <String>[
      if (s.expectedHarvestBasisCount > 0) 'expected harvest × price for ${_crops(s.expectedHarvestBasisCount)}',
      if (s.stockBasisCount > 0)
        'available stock × price for ${_crops(s.stockBasisCount)} without an expected harvest',
    ];
    if (basis.isNotEmpty) notes.add(('Revenue basis: ${basis.join('; ')}.', false));
    if (s.noBasisCount > 0) {
      notes.add((
        '${_crops(s.noBasisCount)} ${s.noBasisCount == 1 ? 'has' : 'have'} no expected harvest, stock or price yet, '
            'so ${s.noBasisCount == 1 ? 'it adds' : 'they add'} no revenue.',
        false,
      ));
    }
    if (s.expensesMissingCount > 0) {
      notes.add((
        'Expenses for ${_crops(s.expensesMissingCount)} couldn\'t be loaded and are not included, '
            'so profit can\'t be estimated yet. '
            'Use Retry on ${s.expensesMissingCount == 1 ? 'that crop' : 'those crops'} below.',
        true,
      ));
    }
    if (s.unknownBasisCount > 0) {
      notes.add((
        'The expected harvest for ${_crops(s.unknownBasisCount)} couldn\'t be loaded, so '
            '${s.unknownBasisCount == 1 ? 'its' : 'their'} revenue is not included and profit can\'t be '
            'estimated yet. Use Retry on ${s.unknownBasisCount == 1 ? 'that crop' : 'those crops'} below.',
        true,
      ));
    }
    if (s.isComplete && s.expensesCountedCount > 0 && s.expenseLineCount == 0) {
      notes.add(('No expenses logged yet, so profit equals expected revenue. Add your costs for a real estimate.', false));
    }
    notes.add(('Estimate only: actual harvest, sales and prices may differ.', false));

    return [
      for (final (text, isWarning) in notes)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isWarning ? Icons.warning_amber_rounded : Icons.info_outline,
                size: 14,
                color: isWarning ? Colors.orange.shade800 : Colors.grey,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(fontSize: 11, color: isWarning ? Colors.orange.shade900 : Colors.grey.shade700),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  // --- Breakdown ------------------------------------------------------------

  Widget _buildBreakdownCard(List<OpexListingEntry> visible, OpexSummary s) {
    final tags = OpexTagTotal.breakdown(visible);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('WHERE THE MONEY GOES', style: _sectionLabel),
          const SizedBox(height: 2),
          Text(
            tags.isEmpty
                ? 'Spending by tag'
                : 'Spending by tag across ${_crops(s.expensesCountedCount)}',
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          if (tags.isEmpty)
            Text(
              s.isLoading
                  ? 'Loading expenses…'
                  : (s.expensesCountedCount == 0 ? 'Expenses couldn\'t be loaded.' : 'No expenses logged yet.'),
              style: const TextStyle(fontSize: 12, color: Colors.grey, fontStyle: FontStyle.italic),
            )
          else
            for (final tag in tags) _TagBar(total: tag),
        ],
      ),
    );
  }

  // --- Listing cards --------------------------------------------------------

  Widget _buildListingCard(OpexListingEntry e, List<OpexListingEntry> pickable, bool expandByDefault) {
    final total = e.totalExpenses;
    final profit = e.estimatedProfit;

    final String subtitle;
    if (total == null) {
      subtitle = e.isLoading ? 'Loading expenses…' : 'Expenses not loaded';
    } else {
      subtitle = 'Expenses ${_peso.format(total)}'
          '${profit != null ? ' · Est. profit ${_peso.format(profit)}' : ''}';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: e.hasError ? Colors.red.shade100 : Colors.grey.shade200),
      ),
      child: Column(
        children: [
          ExpansionTile(
            key: PageStorageKey<String>('opex-listing-${e.listingId}'),
            initiallyExpanded: expandByDefault,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            iconColor: _darkGreen,
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            leading: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: _lightGreenBg, shape: BoxShape.circle),
              child: Text(e.listing.cropEmoji, style: const TextStyle(fontSize: 20)),
            ),
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    e.displayName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                if (!e.listing.isActive) ...[
                  const SizedBox(width: 6),
                  _Tag(label: 'Hidden', color: Colors.grey.shade700, background: Colors.grey.shade200),
                ],
              ],
            ),
            subtitle: Text(
              subtitle,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: total == null ? Colors.grey : _darkGreen,
              ),
            ),
            children: [
              const Divider(height: 1),
              if (e.isLoading)
                const LinearProgressIndicator(minHeight: 2, color: _primaryGreen, backgroundColor: _lightGreenBg),
              const SizedBox(height: 12),
              ..._buildListingFigures(e),
              const SizedBox(height: 14),
              const Text('EXPENSE LINES', style: _metricLabel),
              const SizedBox(height: 4),
              ..._buildExpenseLines(e, pickable),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _openExpenseSheet(entries: pickable, initialListingId: e.listingId),
                  icon: const Icon(Icons.add, size: 16, color: _darkGreen),
                  label: const Text(
                    'Add expense to this crop',
                    style: TextStyle(color: _darkGreen, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: _primaryGreen),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],
          ),
          if (e.hasError) _buildInlineError(e),
        ],
      ),
    );
  }

  List<Widget> _buildListingFigures(OpexListingEntry e) {
    final price = e.listing.pricePerKg;
    final revenue = e.expectedRevenue;
    final profit = e.estimatedProfit;
    final quantity = e.basisQuantityKg;

    final String revenueCaption;
    switch (e.revenueBasis) {
      case RevenueBasis.expectedHarvest:
        revenueCaption = '${_kg(quantity!)} expected harvest × ${_peso.format(price)}/kg';
      case RevenueBasis.availableStock:
        revenueCaption = '${_kg(quantity!)} in stock × ${_peso.format(price)}/kg (no expected harvest set)';
      case RevenueBasis.unknown:
        revenueCaption = e.isLoading
            ? 'Loading the expected harvest…'
            : 'Couldn\'t load the expected harvest. Use Retry below.';
      case RevenueBasis.none:
        revenueCaption = price <= 0
            ? 'Set a price per kg on this listing.'
            : 'Set the expected harvest in the crop calendar, or add stock.';
    }

    final String profitCaption;
    if (profit != null) {
      profitCaption = 'Expected revenue − expenses';
    } else if (e.totalExpenses == null) {
      profitCaption = e.isLoading ? 'Waiting for expenses…' : 'Expenses couldn\'t be loaded.';
    } else if (e.revenueBasis == RevenueBasis.unknown) {
      profitCaption = e.isLoading ? 'Waiting for the expected harvest…' : 'Expected harvest couldn\'t be loaded.';
    } else {
      profitCaption = 'Needs an expected revenue.';
    }

    final pricing = e.pricing;
    final String suggestedValue;
    final String suggestedCaption;
    if (pricing != null && pricing.suggestedPricePerKg != null) {
      suggestedValue = '${_peso.format(pricing.suggestedPricePerKg)}/kg';
      suggestedCaption = 'From your expenses, expected harvest and '
          '${_peso.format(pricing.markupPerKg)}/kg markup. You sell at ${_peso.format(price)}/kg.';
    } else if (pricing != null) {
      suggestedValue = 'Not available';
      suggestedCaption = pricing.unavailableExplanation ?? 'The server gave no suggested price.';
    } else if (e.pricingError != null) {
      suggestedValue = 'Couldn\'t load';
      suggestedCaption = 'Use Retry below.';
    } else {
      suggestedValue = '…';
      suggestedCaption = 'Loading pricing…';
    }

    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _Figure(
              label: 'EXPECTED REVENUE',
              value: revenue != null
                  ? _peso.format(revenue)
                  : (e.revenueBasis == RevenueBasis.unknown ? '—' : 'Not set'),
              caption: revenueCaption,
              color: revenue != null ? Colors.blue.shade700 : Colors.grey,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _Figure(
              label: 'EST. PROFIT',
              value: profit != null ? _peso.format(profit) : '—',
              caption: profitCaption,
              color: profit == null ? Colors.grey : (profit >= 0 ? _darkGreen : Colors.red),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      _Figure(
        label: 'SUGGESTED PRICE',
        value: suggestedValue,
        caption: suggestedCaption,
        color: pricing?.suggestedPricePerKg != null ? Colors.black87 : Colors.grey,
      ),
    ];
  }

  List<Widget> _buildExpenseLines(OpexListingEntry e, List<OpexListingEntry> pickable) {
    final expenses = e.expenses;
    if (expenses == null) {
      return [
        Text(
          e.isLoading ? 'Loading…' : 'Couldn\'t load this crop\'s expenses.',
          style: const TextStyle(fontSize: 12, color: Colors.grey, fontStyle: FontStyle.italic),
        ),
      ];
    }
    if (expenses.isEmpty) {
      return const [
        Text(
          'No expenses logged for this crop yet.',
          style: TextStyle(fontSize: 12, color: Colors.grey, fontStyle: FontStyle.italic),
        ),
      ];
    }

    // Newest first; undated lines last.
    final sorted = [...expenses]
      ..sort((a, b) {
        final da = a.expenseDate;
        final db = b.expenseDate;
        if (da == null && db == null) return b.id.compareTo(a.id);
        if (da == null) return 1;
        if (db == null) return -1;
        final byDate = db.compareTo(da);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });

    return [
      for (final expense in sorted) _buildExpenseRow(e, expense, pickable),
    ];
  }

  Widget _buildExpenseRow(OpexListingEntry e, ListingExpense expense, List<OpexListingEntry> pickable) {
    final deleting = _deletingExpenseIds.contains(expense.id);
    final tag = expense.tag.trim().isEmpty ? 'Untagged' : expense.tag.trim();
    final date = expense.expenseDate;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          const Icon(Icons.receipt_outlined, size: 18, color: Colors.grey),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tag, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                Text(
                  date != null ? _dateFormat.format(date) : 'No date',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
          Text(
            _peso.format(expense.amount),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87),
          ),
          if (deleting)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 22),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.redAccent),
              ),
            )
          else ...[
            IconButton(
              tooltip: 'Edit expense',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_outlined, size: 18, color: Colors.blueAccent),
              onPressed: () => _openExpenseSheet(entries: pickable, initialListingId: e.listingId, existing: expense),
            ),
            IconButton(
              tooltip: 'Delete expense',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
              onPressed: () => _confirmDelete(e, expense),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInlineError(OpexListingEntry e) {
    final errors = <(String, String)>[
      if (e.expensesError != null) ('Expenses', e.expensesError!),
      if (e.pricingError != null) ('Pricing', e.pricingError!),
      if (e.calendarError != null) ('Calendar', e.calendarError!),
    ];
    final distinct = errors.map((x) => x.$2).toSet();
    final text = distinct.length == 1 ? distinct.first : errors.map((x) => '${x.$1}: ${x.$2}').join('\n');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(15)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: Colors.red.shade400),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 12, color: Colors.red.shade800))),
          if (e.isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            TextButton(
              onPressed: () => _service.retryListing(e.listingId),
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }
}

// --- Small widgets ------------------------------------------------------------

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    required this.color,
    this.alignEnd = false,
    this.large = false,
  });

  final String label;
  final String value;
  final Color color;
  final bool alignEnd;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(label, style: _metricLabel),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: large ? 20 : 17,
              fontWeight: large ? FontWeight.w900 : FontWeight.bold,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, required this.caption, required this.color});

  final String label;
  final String value;
  final String caption;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _metricLabel),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
        const SizedBox(height: 2),
        Text(caption, style: const TextStyle(fontSize: 11, color: Colors.grey)),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color, required this.background});

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(10)),
      child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color)),
    );
  }
}

class _TagBar extends StatelessWidget {
  const _TagBar({required this.total});

  final OpexTagTotal total;

  @override
  Widget build(BuildContext context) {
    final percent = total.share * 100;
    final percentText = percent > 0 && percent < 10 ? percent.toStringAsFixed(1) : percent.toStringAsFixed(0);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  total.count > 1 ? '${total.label} (${total.count})' : total.label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              Text(_peso.format(total.amount), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              SizedBox(
                width: 52,
                child: Text(
                  '$percentText%',
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              width: double.infinity,
              child: DecoratedBox(
                decoration: const BoxDecoration(color: _lightGreenBg),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: total.share.clamp(0.0, 1.0),
                    heightFactor: 1,
                    child: const DecoratedBox(decoration: BoxDecoration(color: _primaryGreen)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScrollableLoading extends StatelessWidget {
  const _ScrollableLoading();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: const [
        SizedBox(height: 160),
        Center(child: CircularProgressIndicator(color: _primaryGreen)),
        SizedBox(height: 16),
        Center(child: Text('Loading your crops and expenses…', style: TextStyle(color: Colors.grey))),
      ],
    );
  }
}

/// Full-screen message that still supports pull-to-refresh.
class _ScrollableMessage extends StatelessWidget {
  const _ScrollableMessage({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.isError = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: (constraints.maxHeight - 48).clamp(0.0, double.infinity)),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 56, color: isError ? Colors.red.shade300 : _primaryGreen),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: onAction,
                    icon: Icon(isError ? Icons.refresh : Icons.home_outlined),
                    label: Text(actionLabel),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primaryGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// --- Add / edit sheet -----------------------------------------------------------

class _ExpenseFormSheet extends StatefulWidget {
  const _ExpenseFormSheet({required this.entries, this.initialListingId, this.existing});

  /// Listings the expense can be filed under.
  final List<OpexListingEntry> entries;
  final String? initialListingId;

  /// The expense being edited, or null to add one.
  final ListingExpense? existing;

  @override
  State<_ExpenseFormSheet> createState() => _ExpenseFormSheetState();
}

class _ExpenseFormSheetState extends State<_ExpenseFormSheet> {
  late final TextEditingController _tagCtrl;
  late final TextEditingController _amountCtrl;
  String? _listingId;
  DateTime? _date;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _tagCtrl = TextEditingController(text: existing?.tag ?? '')..addListener(_onTagChanged);
    _amountCtrl = TextEditingController(text: existing != null ? existing.amount.toStringAsFixed(2) : '');
    _date = existing?.expenseDate;

    final initial = widget.initialListingId;
    if (initial != null && widget.entries.any((e) => e.listingId == initial)) {
      _listingId = initial;
    } else if (widget.entries.length == 1) {
      _listingId = widget.entries.first.listingId;
    }
  }

  @override
  void dispose() {
    _tagCtrl.removeListener(_onTagChanged);
    _tagCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  // Rebuild so the matching quick-tag chip shows as selected.
  void _onTagChanged() {
    if (mounted) setState(() {});
  }

  static bool _sameDay(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == b;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final current = _date ?? now;
    var first = DateTime(2000);
    var last = DateTime(now.year + 2, 12, 31);
    if (current.isBefore(first)) first = current;
    if (current.isAfter(last)) last = current;

    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: first,
      lastDate: last,
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (_saving) return;

    final listingId = _listingId;
    final tag = _tagCtrl.text.trim();
    final amount = double.tryParse(_amountCtrl.text.trim().replaceAll(',', ''));

    if (listingId == null) {
      setState(() => _error = 'Choose which crop this expense is for.');
      return;
    }
    if (tag.isEmpty) {
      setState(() => _error = 'Enter a tag, e.g. Seeds or Labor.');
      return;
    }
    if (amount == null || !amount.isFinite) {
      setState(() => _error = 'Enter the amount in pesos, e.g. 1500.');
      return;
    }
    if (double.parse(amount.toStringAsFixed(2)) <= 0) {
      setState(() => _error = 'The amount must be more than ₱0.');
      return;
    }

    final existing = widget.existing;
    if (existing != null &&
        tag == existing.tag.trim() &&
        (amount - existing.amount).abs() < 0.005 &&
        _sameDay(_date, existing.expenseDate)) {
      Navigator.of(context).pop();
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });

    final ListingOpResult<ListingExpense> result = existing == null
        ? await OpexService.instance.addExpense(listingId, tag: tag, amount: amount, date: _date)
        : await OpexService.instance.updateExpense(listingId, existing.id, tag: tag, amount: amount, date: _date);
    if (!mounted) return;

    if (result.success) {
      Navigator.of(context).pop(
        result.message.isNotEmpty ? result.message : (existing == null ? 'Expense added.' : 'Expense updated.'),
      );
    } else {
      setState(() {
        _saving = false;
        _error = result.message.isNotEmpty ? result.message : 'Couldn\'t save the expense. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final existingDate = widget.existing?.expenseDate;
    // The API can't clear a date once set, so only offer "remove" for new dates.
    final canClearDate = _date != null && existingDate == null;
    final selectedTag = _tagCtrl.text.trim().toLowerCase();
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(12));

    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 12,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _isEditing ? 'Edit expense' : 'Add expense',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // CROP LISTING
              DropdownButtonFormField<String>(
                initialValue: _listingId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Crop',
                  border: border,
                  helperText: _isEditing ? 'To move an expense to another crop, delete it and add it there.' : null,
                  helperMaxLines: 2,
                ),
                hint: const Text('Choose a crop'),
                items: [
                  for (final e in widget.entries)
                    DropdownMenuItem(
                      value: e.listingId,
                      child: Text(
                        e.listing.isActive ? e.displayName : '${e.displayName} (hidden)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (_isEditing || _saving) ? null : (value) => setState(() => _listingId = value),
              ),
              const SizedBox(height: 14),

              // TAG
              TextField(
                controller: _tagCtrl,
                enabled: !_saving,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Tag',
                  hintText: 'Tap a tag below or type your own',
                  border: border,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final quick in kExpenseQuickTags)
                    ChoiceChip(
                      label: Text(quick),
                      selected: selectedTag == quick.toLowerCase(),
                      onSelected: _saving
                          ? null
                          : (_) {
                              _tagCtrl.value = TextEditingValue(
                                text: quick,
                                selection: TextSelection.collapsed(offset: quick.length),
                              );
                            },
                      selectedColor: _lightGreenBg,
                      checkmarkColor: _darkGreen,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        color: selectedTag == quick.toLowerCase() ? _darkGreen : Colors.black87,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),

              // AMOUNT
              TextField(
                controller: _amountCtrl,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: InputDecoration(
                  labelText: 'Amount',
                  hintText: '0.00',
                  prefixText: '₱ ',
                  border: border,
                ),
              ),
              const SizedBox(height: 14),

              // DATE (optional)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : _pickDate,
                      icon: const Icon(Icons.calendar_today, size: 16, color: _darkGreen),
                      label: Text(
                        _date == null ? 'Add date (optional)' : 'Date: ${_dateFormat.format(_date!)}',
                        style: const TextStyle(color: Colors.black87),
                      ),
                      style: OutlinedButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  if (canClearDate)
                    IconButton(
                      tooltip: 'Remove date',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: _saving ? null : () => setState(() => _date = null),
                    ),
                ],
              ),
              const SizedBox(height: 16),

              if (_error != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: Colors.redAccent, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: TextStyle(fontSize: 12, color: Colors.red.shade800, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),

              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primaryGreen,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: _primaryGreen.withValues(alpha: 0.6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _saving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : Text(
                          _isEditing ? 'Save changes' : 'Add expense',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
