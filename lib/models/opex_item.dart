// View models for the farmer Expenses screen.
//
// Expenses live on the server per crop listing
// (/api/farmers/listings/<id>/expenses/). Nothing here is invented: every
// number is computed from the listing, its expenses, its pricing and its crop
// calendar as returned by the backend.

import '../services/listing_management_service.dart';
import 'crop_opex.dart';
import 'farmer_listing_model.dart';

/// Tags offered as one-tap chips when logging an expense. Any free text is
/// accepted as a tag as well.
/// Same categories as the "Add expenses" form ([OpexCategory]).
final List<String> kExpenseQuickTags = [for (final c in OpexCategory.values) c.label];

/// What the expected revenue of a listing is based on.
enum RevenueBasis {
  /// Expected harvest (kg) from the crop calendar x price per kg.
  expectedHarvest,

  /// Available stock (kg) on the listing x price per kg.
  availableStock,

  /// Neither the crop calendar nor the pricing answer is in yet (still
  /// loading, or both failed), so it is not known whether an expected harvest
  /// is set. No revenue is assumed.
  unknown,

  /// Neither an expected harvest nor stock (or no price) is set.
  none,
}

/// One crop listing together with its server-side expenses, pricing and
/// calendar, plus loading / error state for each of them.
class OpexListingEntry {
  OpexListingEntry(this.listing);

  FarmerListingModel listing;

  /// Null until loaded at least once.
  List<ListingExpense>? expenses;
  ListingPricing? pricing;
  ListingCalendar? calendar;

  /// Server / network message of the last failed fetch, cleared on success.
  String? expensesError;
  String? pricingError;
  String? calendarError;

  /// True once the first full load (expenses + pricing + calendar) finished,
  /// whether it succeeded or not.
  bool initialLoadDone = false;

  /// Requests in flight for this listing. Managed by OpexService.
  int pending = 0;

  /// Latest request number per resource; older answers are ignored.
  int expensesToken = 0;
  int pricingToken = 0;
  int calendarToken = 0;

  String get listingId => listing.listingId;
  bool get isLoading => pending > 0;
  bool get hasError => expensesError != null || pricingError != null || calendarError != null;

  /// "Mango · Batch #307"
  String get displayName {
    final name = listing.cropName.trim().isNotEmpty ? listing.cropName.trim() : listing.title.trim();
    final batch = listing.batchNumber?.trim();
    return batch != null && batch.isNotEmpty ? '$name · $batch' : name;
  }

  /// Sum of the loaded expense lines, or null when they are not loaded.
  double? get totalExpenses => expenses?.fold<double>(0, (sum, e) => sum + e.amount);

  /// Expected harvest from the calendar, falling back to the quantity the
  /// pricing endpoint reports. Null when not set (or not positive).
  double? get expectedQuantityKg {
    final q = calendar?.expectedQuantityKg ?? pricing?.expectedQuantityKg;
    return q != null && q > 0 ? q : null;
  }

  RevenueBasis get revenueBasis {
    if (listing.pricePerKg <= 0) return RevenueBasis.none;
    if (expectedQuantityKg != null) return RevenueBasis.expectedHarvest;
    // Without the calendar or the pricing answer we can't tell "no expected
    // harvest set" from "couldn't load it", so don't fall back to stock.
    if (calendar == null && pricing == null) return RevenueBasis.unknown;
    if (listing.availableStockKg > 0) return RevenueBasis.availableStock;
    return RevenueBasis.none;
  }

  /// The kg figure used for the revenue estimate, or null.
  double? get basisQuantityKg {
    switch (revenueBasis) {
      case RevenueBasis.expectedHarvest:
        return expectedQuantityKg;
      case RevenueBasis.availableStock:
        return listing.availableStockKg;
      case RevenueBasis.unknown:
      case RevenueBasis.none:
        return null;
    }
  }

  /// Basis quantity x price per kg, or null when there is no basis.
  double? get expectedRevenue {
    final q = basisQuantityKg;
    return q == null ? null : q * listing.pricePerKg;
  }

  /// Expected revenue - expenses. Null unless both are known.
  double? get estimatedProfit {
    final revenue = expectedRevenue;
    final costs = totalExpenses;
    if (revenue == null || costs == null) return null;
    return revenue - costs;
  }
}

/// Totals over a set of listings for the summary card.
class OpexSummary {
  final int listingCount;

  /// Listings whose expenses are loaded (and therefore counted).
  final int expensesCountedCount;

  /// Listings whose expenses could not be loaded at all.
  final int expensesMissingCount;

  /// Listings still waiting for their first load, or reloading expenses that
  /// are not loaded yet.
  final int loadingCount;

  final int expenseLineCount;
  final double totalExpenses;
  final double expectedRevenue;
  final int expectedHarvestBasisCount;
  final int stockBasisCount;
  final int noBasisCount;

  /// Listings whose expected harvest could not be loaded, so their revenue
  /// is not counted.
  final int unknownBasisCount;

  const OpexSummary({
    required this.listingCount,
    required this.expensesCountedCount,
    required this.expensesMissingCount,
    required this.loadingCount,
    required this.expenseLineCount,
    required this.totalExpenses,
    required this.expectedRevenue,
    required this.expectedHarvestBasisCount,
    required this.stockBasisCount,
    required this.noBasisCount,
    required this.unknownBasisCount,
  });

  factory OpexSummary.of(Iterable<OpexListingEntry> entries) {
    var listingCount = 0;
    var counted = 0;
    var missing = 0;
    var loading = 0;
    var lines = 0;
    var expenses = 0.0;
    var revenue = 0.0;
    var harvestBasis = 0;
    var stockBasis = 0;
    var noBasis = 0;
    var unknownBasis = 0;

    for (final e in entries) {
      listingCount++;
      final list = e.expenses;
      // Not a failure while a (re)load of missing expenses is in flight.
      final waiting = !e.initialLoadDone || (list == null && e.isLoading);
      if (waiting) loading++;
      if (list != null) {
        counted++;
        lines += list.length;
        expenses += e.totalExpenses ?? 0;
      } else if (!waiting) {
        missing++;
      }
      switch (e.revenueBasis) {
        case RevenueBasis.expectedHarvest:
          harvestBasis++;
          revenue += e.expectedRevenue ?? 0;
        case RevenueBasis.availableStock:
          stockBasis++;
          revenue += e.expectedRevenue ?? 0;
        case RevenueBasis.unknown:
          unknownBasis++;
        case RevenueBasis.none:
          noBasis++;
      }
    }

    return OpexSummary(
      listingCount: listingCount,
      expensesCountedCount: counted,
      expensesMissingCount: missing,
      loadingCount: loading,
      expenseLineCount: lines,
      totalExpenses: expenses,
      expectedRevenue: revenue,
      expectedHarvestBasisCount: harvestBasis,
      stockBasisCount: stockBasis,
      noBasisCount: noBasis,
      unknownBasisCount: unknownBasis,
    );
  }

  /// True while some listings have not finished their first load.
  bool get isLoading => loadingCount > 0;

  /// True when every listing's expenses and revenue basis are known, so the
  /// profit figure is not missing any costs or revenue.
  bool get isComplete => !isLoading && expensesMissingCount == 0 && unknownBasisCount == 0;

  double get estimatedProfit => expectedRevenue - totalExpenses;

  /// Profit as a % of expected revenue, or null when there is no revenue.
  double? get marginPercent => expectedRevenue > 0 ? estimatedProfit / expectedRevenue * 100 : null;
}

/// Spend on one tag across all listings, for the breakdown bars.
class OpexTagTotal {
  final String label;
  final double amount;
  final int count;

  /// Share of all expenses, 0..1.
  final double share;

  const OpexTagTotal({required this.label, required this.amount, required this.count, required this.share});

  /// Groups expense lines by tag (case-insensitive), largest first.
  static List<OpexTagTotal> breakdown(Iterable<OpexListingEntry> entries) {
    final labels = <String, String>{};
    final amounts = <String, double>{};
    final counts = <String, int>{};
    var total = 0.0;

    for (final entry in entries) {
      for (final expense in entry.expenses ?? const <ListingExpense>[]) {
        // Group "Fertilizer — 2 sacks urea" (Crops tab note) under "Fertilizer".
        final raw = OpexTag.parse(expense.tag).label;
        final key = raw.toLowerCase();
        labels.putIfAbsent(key, () {
          if (raw.isEmpty) return 'Untagged';
          for (final quick in kExpenseQuickTags) {
            if (quick.toLowerCase() == key) return quick;
          }
          return raw;
        });
        amounts[key] = (amounts[key] ?? 0) + expense.amount;
        counts[key] = (counts[key] ?? 0) + 1;
        total += expense.amount;
      }
    }

    final result = [
      for (final key in amounts.keys)
        OpexTagTotal(
          label: labels[key]!,
          amount: amounts[key]!,
          count: counts[key]!,
          share: total > 0 ? amounts[key]! / total : 0,
        ),
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    return result;
  }
}
