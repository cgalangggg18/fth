// Monthly sales report of the farmer, worked out from the farmer's real
// orders (GET /api/farmers/orders/) and listing expenses
// (GET /api/farmers/listings/<id>/expenses/). Nothing is guessed: orders or
// expenses that miss a number or a date are counted and reported instead.
//
// Rules (the live API has no payment status yet):
// - A sale is an order that was delivered (order or reservation status
//   "delivered", or delivery status "completed") or paid (a "paid" payment,
//   reservation or order status). Cancelled orders are left out. Every
//   other order is pending (not delivered or paid yet).
// - An order counts in the month of its delivery date, else the day it was
//   placed (phone's local time).
// - An expense counts in the month of its expense date. Expenses without a
//   date are "undated" and are not counted in any month.

import 'package:intl/intl.dart';
import '../services/listing_management_service.dart';
import 'crop_opex.dart';
import 'farmer_order_model.dart';
import 'opex_item.dart';

/// A calendar month, e.g. December 2026.
class SalesMonth implements Comparable<SalesMonth> {
  final int year;

  /// 1 = January ... 12 = December.
  final int month;

  const SalesMonth(this.year, this.month);

  factory SalesMonth.of(DateTime date) => SalesMonth(date.year, date.month);

  SalesMonth get previous => month == 1 ? SalesMonth(year - 1, 12) : SalesMonth(year, month - 1);
  SalesMonth get next => month == 12 ? SalesMonth(year + 1, 1) : SalesMonth(year, month + 1);

  /// Day 0 of the next month is the last day of this one.
  int get daysInMonth => DateTime(year, month + 1, 0).day;

  bool contains(DateTime date) => date.year == year && date.month == month;

  bool isAfter(SalesMonth other) => compareTo(other) > 0;
  bool isBefore(SalesMonth other) => compareTo(other) < 0;

  /// "December 2026"
  String get label => DateFormat('MMMM y').format(DateTime(year, month));

  /// "Dec 2026"
  String get shortLabel => DateFormat('MMM y').format(DateTime(year, month));

  @override
  int compareTo(SalesMonth other) => year != other.year ? year.compareTo(other.year) : month.compareTo(other.month);

  @override
  bool operator ==(Object other) => other is SalesMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => label;
}

/// How an order counts in the report. (Not the buyer's "On sale /
/// Pre-order" badge, which is `SaleStatus` in utils/crop_status.dart.)
enum OrderSaleStatus { sold, pending, cancelled }

OrderSaleStatus orderSaleStatusOf(FarmerOrderModel order) {
  switch (order.statusGroup) {
    case OrderStatusGroup.cancelled:
      return OrderSaleStatus.cancelled;
    case OrderStatusGroup.delivered:
      return OrderSaleStatus.sold;
    case OrderStatusGroup.open:
    case OrderStatusGroup.other:
      // Paid but not delivered yet (e.g. still in transit) is a sale too.
      return order.isPaid ? OrderSaleStatus.sold : OrderSaleStatus.pending;
  }
}

/// Change from [previous] to [current] in percent, e.g. 25.0 for +25%.
/// Null when [previous] is 0 (no base to compare with).
double? percentChange(double previous, double current) =>
    previous > 0 ? (current - previous) / previous * 100 : null;

/// One crop's sales in the month.
class CropSales {
  final String name;
  final double revenue;
  final double kg;
  final int orders;

  /// Part of the month's revenue, 0..1.
  final double share;

  const CropSales({
    required this.name,
    required this.revenue,
    required this.kg,
    required this.orders,
    required this.share,
  });
}

/// Sales of one 7-day block of the month (days 1-7, 8-14, ...).
class WeekSales {
  final int firstDay;
  final int lastDay;
  final double revenue;
  final int orders;

  const WeekSales({required this.firstDay, required this.lastDay, required this.revenue, required this.orders});
}

class MonthlySalesReport {
  static const String noCropName = 'Crop not specified';

  final SalesMonth month;

  /// Sum of the sold (delivered or paid) orders' totals.
  final double revenue;
  final int soldOrders;
  final double kgSold;

  /// Revenue / kg over the orders that have both, or null.
  final double? averagePricePerKg;

  /// Every crop sold this month, biggest revenue first.
  final List<CropSales> crops;
  final List<WeekSales> weeks;

  /// Orders of this month not delivered or paid yet (not in [revenue]).
  final int pendingOrders;
  final double pendingValue;
  final double pendingKg;

  /// Sold orders without a total (counted as orders, not as revenue).
  final int soldWithoutTotal;

  const MonthlySalesReport({
    required this.month,
    required this.revenue,
    required this.soldOrders,
    required this.kgSold,
    required this.averagePricePerKg,
    required this.crops,
    required this.weeks,
    required this.pendingOrders,
    required this.pendingValue,
    required this.pendingKg,
    required this.soldWithoutTotal,
  });

  bool get hasSales => soldOrders > 0;

  factory MonthlySalesReport.of(Iterable<FarmerOrderModel> orders, SalesMonth month) {
    var revenue = 0.0, kg = 0.0, pricedRevenue = 0.0, pricedKg = 0.0;
    var sold = 0, noTotal = 0;
    var pending = 0;
    var pendingValue = 0.0, pendingKg = 0.0;

    // Crops grouped by lower-case name; the first spelling seen is shown.
    final cropNames = <String, String>{};
    final cropRevenue = <String, double>{};
    final cropKg = <String, double>{};
    final cropOrders = <String, int>{};

    final weekCount = (month.daysInMonth - 1) ~/ 7 + 1;
    final weekRevenue = List<double>.filled(weekCount, 0);
    final weekOrders = List<int>.filled(weekCount, 0);

    for (final o in orders) {
      final date = o.salesDate;
      if (date == null || !month.contains(date)) continue;
      final status = orderSaleStatusOf(o);
      final total = o.totalPayment;
      final qty = o.quantityKg;

      if (status == OrderSaleStatus.pending) {
        pending++;
        pendingValue += total ?? 0;
        pendingKg += qty ?? 0;
        continue;
      }
      if (status != OrderSaleStatus.sold) continue;

      sold++;
      if (total == null) {
        noTotal++;
      } else {
        revenue += total;
      }
      if (qty != null) kg += qty;
      if (total != null && qty != null && qty > 0) {
        pricedRevenue += total;
        pricedKg += qty;
      }

      final week = (date.day - 1) ~/ 7;
      weekRevenue[week] += total ?? 0;
      weekOrders[week]++;

      for (final line in _cropLines(o)) {
        final key = line.name.toLowerCase();
        cropNames.putIfAbsent(key, () => line.name);
        cropRevenue[key] = (cropRevenue[key] ?? 0) + (line.revenue ?? 0);
        cropKg[key] = (cropKg[key] ?? 0) + (line.kg ?? 0);
        cropOrders[key] = (cropOrders[key] ?? 0) + 1;
      }
    }

    final crops = [
      for (final key in cropNames.keys)
        CropSales(
          name: cropNames[key]!,
          revenue: cropRevenue[key]!,
          kg: cropKg[key]!,
          orders: cropOrders[key]!,
          share: revenue > 0 ? cropRevenue[key]! / revenue : 0,
        ),
    ]..sort((a, b) {
        final byRevenue = b.revenue.compareTo(a.revenue);
        return byRevenue != 0 ? byRevenue : b.kg.compareTo(a.kg);
      });

    final weeks = [
      for (var i = 0; i < weekCount; i++)
        WeekSales(
          firstDay: i * 7 + 1,
          lastDay: i == weekCount - 1 ? month.daysInMonth : i * 7 + 7,
          revenue: weekRevenue[i],
          orders: weekOrders[i],
        ),
    ];

    return MonthlySalesReport(
      month: month,
      revenue: revenue,
      soldOrders: sold,
      kgSold: kg,
      averagePricePerKg: pricedKg > 0 ? pricedRevenue / pricedKg : null,
      crops: List.unmodifiable(crops),
      weeks: List.unmodifiable(weeks),
      pendingOrders: pending,
      pendingValue: pendingValue,
      pendingKg: pendingKg,
      soldWithoutTotal: noTotal,
    );
  }

  /// An order split by crop. Live orders hold one crop, so the order's own
  /// total and kg are used; several items are split by their line totals.
  static List<({String name, double? revenue, double? kg})> _cropLines(FarmerOrderModel o) {
    final items = o.items;
    if (items.length <= 1) {
      final name = items.isEmpty ? null : items.first.cropName;
      return [(name: name ?? noCropName, revenue: o.totalPayment, kg: o.quantityKg)];
    }
    return [
      for (final item in items) (name: item.cropName ?? noCropName, revenue: item.lineTotal, kg: item.quantityKg),
    ];
  }

  /// Months with at least one sale (delivered or paid), newest first.
  static List<SalesMonth> monthsWithSales(Iterable<FarmerOrderModel> orders) {
    final months = <SalesMonth>{
      for (final o in orders)
        if (orderSaleStatusOf(o) == OrderSaleStatus.sold && o.salesDate != null) SalesMonth.of(o.salesDate!),
    };
    return months.toList()..sort((a, b) => b.compareTo(a));
  }

  /// Sales with neither a delivery date nor an order date, so they fall in
  /// no month.
  static int undatedSales(Iterable<FarmerOrderModel> orders) =>
      orders.where((o) => orderSaleStatusOf(o) == OrderSaleStatus.sold && o.salesDate == null).length;

  /// Orders not cancelled that are dated after [month], e.g. a delivery set
  /// for next month (pending, or paid ahead). Future months can't be
  /// opened, so they are counted.
  static int pendingAfter(Iterable<FarmerOrderModel> orders, SalesMonth month) => orders.where((o) {
        final date = o.salesDate;
        return date != null &&
            orderSaleStatusOf(o) != OrderSaleStatus.cancelled &&
            SalesMonth.of(date).isAfter(month);
      }).length;

  /// The month of the oldest dated order of any status, or null.
  static SalesMonth? earliestMonth(Iterable<FarmerOrderModel> orders) {
    SalesMonth? earliest;
    for (final o in orders) {
      final date = o.salesDate;
      if (date == null) continue;
      final m = SalesMonth.of(date);
      if (earliest == null || m.isBefore(earliest)) earliest = m;
    }
    return earliest;
  }
}

/// Spend on one expense category in the month.
class OpexCategoryAmount {
  final String label;
  final double amount;
  final int count;

  const OpexCategoryAmount({required this.label, required this.amount, required this.count});
}

/// The farmer's expenses (OPEX) of one month, from every crop listing.
class MonthlyOpex {
  final SalesMonth month;

  /// Expenses dated in [month].
  final double total;
  final int count;

  /// [total] by category, biggest first.
  final List<OpexCategoryAmount> byCategory;

  /// Expenses with no date: shown, but in no month's total.
  final double undatedTotal;
  final int undatedCount;

  /// Crop listings looked at.
  final int cropCount;

  /// Crops whose expenses are still loading.
  final int loadingCount;

  /// Crops whose expenses couldn't be loaded (not counted).
  final int failedCount;

  const MonthlyOpex({
    required this.month,
    required this.total,
    required this.count,
    required this.byCategory,
    required this.undatedTotal,
    required this.undatedCount,
    required this.cropCount,
    required this.loadingCount,
    required this.failedCount,
  });

  bool get isLoading => loadingCount > 0;

  /// True when every crop's expenses are counted.
  bool get isComplete => loadingCount == 0 && failedCount == 0;

  factory MonthlyOpex.of(Iterable<OpexListingEntry> entries, SalesMonth month) {
    var total = 0.0, undatedTotal = 0.0;
    var count = 0, undatedCount = 0, crops = 0, loading = 0, failed = 0;
    final amounts = <String, double>{};
    final counts = <String, int>{};

    for (final entry in entries) {
      crops++;
      final expenses = entry.expenses;
      if (expenses == null) {
        // Same rule as the Expenses screen: not a failure while loading.
        if (!entry.initialLoadDone || entry.isLoading) {
          loading++;
        } else {
          failed++;
        }
        continue;
      }
      for (final ListingExpense e in expenses) {
        final raw = e.expenseDate;
        if (raw == null) {
          undatedTotal += e.amount;
          undatedCount++;
          continue;
        }
        final date = raw.isUtc ? raw.toLocal() : raw;
        if (!month.contains(date)) continue;
        total += e.amount;
        count++;
        final label = OpexTag.parse(e.tag).category.label;
        amounts[label] = (amounts[label] ?? 0) + e.amount;
        counts[label] = (counts[label] ?? 0) + 1;
      }
    }

    final byCategory = [
      for (final label in amounts.keys)
        OpexCategoryAmount(label: label, amount: amounts[label]!, count: counts[label]!),
    ]..sort((a, b) => b.amount.compareTo(a.amount));

    return MonthlyOpex(
      month: month,
      total: total,
      count: count,
      byCategory: List.unmodifiable(byCategory),
      undatedTotal: undatedTotal,
      undatedCount: undatedCount,
      cropCount: crops,
      loadingCount: loading,
      failedCount: failed,
    );
  }

  /// The oldest month with a dated expense, or null.
  static SalesMonth? earliestMonth(Iterable<OpexListingEntry> entries) {
    SalesMonth? earliest;
    for (final entry in entries) {
      for (final e in entry.expenses ?? const <ListingExpense>[]) {
        final date = e.expenseDate;
        if (date == null) continue;
        final m = SalesMonth.of(date.isUtc ? date.toLocal() : date);
        if (earliest == null || m.isBefore(earliest)) earliest = m;
      }
    }
    return earliest;
  }
}
