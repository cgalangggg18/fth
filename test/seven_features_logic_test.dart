import 'package:farmm/models/buyer_order.dart';
import 'package:farmm/models/farmer_listing_model.dart';
import 'package:farmm/models/farmer_order_model.dart';
import 'package:farmm/models/opex_item.dart';
import 'package:farmm/models/sales_report.dart';
import 'package:farmm/providers/cart_provider.dart';
import 'package:farmm/services/crop_service.dart';
import 'package:farmm/services/listing_management_service.dart';
import 'package:farmm/utils/crop_status.dart';
import 'package:farmm/utils/custom_crop.dart';
import 'package:farmm/utils/delivery_estimate.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pure logic behind the features added in this round: custom ("Other")
/// crops, the Pre-order / On sale badge, delivery dates tied to the harvest,
/// and the farmer's monthly sales report. No network and no real clock:
/// every check passes a fixed "now".
void main() {
  // 9 in the morning, so the phone's date and the UTC date are the same day
  // in every time zone the tests may run in.
  final now = DateTime(2026, 12, 15, 9);

  // A buyer-feed listing as the live server sends it today (no dates).
  Map<String, dynamic> feedListing({
    String cropName = 'Peanut',
    double stock = 50,
    String? harvestStart,
    List<Map<String, dynamic>> stagePhotos = const [],
  }) =>
      {
        'listing_id': 18,
        'title': cropName,
        'crop_name': cropName,
        'farm_name': null,
        'farmer_id': 83,
        'calendar_id': 18,
        'price_per_kg': 75.0,
        'available_stock_kg': stock,
        'image_url': null,
        'stage_photos': stagePhotos,
        // The undeployed backend change nests the calendar like this.
        if (harvestStart != null) 'calendar': {'calendar_id': 18, 'harvesting_start': harvestStart},
      };

  CropData crop({double stock = 50, String? harvestStart, String? stage}) => CropService.parseMarketplaceListing(
        feedListing(
          stock: stock,
          harvestStart: harvestStart,
          stagePhotos: [
            if (stage != null) {'photo_id': 1, 'stage': stage, 'taken_on': '2026-12-01'},
          ],
        ),
      );

  group('CustomCrop', () {
    test('validateName needs a real, non-empty name', () {
      expect(CustomCrop.validateName(null), 'Type the name of your crop.');
      expect(CustomCrop.validateName('   '), 'Type the name of your crop.');
      expect(CustomCrop.validateName('12345'), contains('needs letters'));
      expect(CustomCrop.validateName('Other'), contains('real name'));
      expect(CustomCrop.validateName('Iba pa'), contains('real name'));
      expect(CustomCrop.validateName('<script>'), contains('Use only letters'));
      expect(CustomCrop.validateName('a' * 256), contains('too long'));
    });

    test('validateName accepts a typed name with extra spaces', () {
      expect(CustomCrop.validateName('  dragon   fruit '), isNull);
      expect(CustomCrop.validateName('Pechay (Baguio)'), isNull);
      expect(CustomCrop.tidyName('  dragon   fruit '), 'Dragon fruit');
    });

    test('matchType ignores case, spaces, marks and simple plurals', () {
      const types = ['Tomatoes', 'Red Onions', 'Strawberries', 'Pea', 'Peas'];
      expect(CustomCrop.matchType('tomato', types), 'Tomatoes');
      expect(CustomCrop.matchType('red-onion', types), 'Red Onions');
      expect(CustomCrop.matchType('STRAWBERRY', types), 'Strawberries');
      // An exact match wins over a plural one.
      expect(CustomCrop.matchType('peas', types), 'Peas');
      expect(CustomCrop.matchType('dragon fruit', types), isNull);
      expect(CustomCrop.matchType('   ', types), isNull);
    });

    test('matchType never picks a catch-all or group type', () {
      const types = ['Other', 'Others', 'Other vegetables', 'Iba pa'];
      expect(CustomCrop.matchType('other', types), isNull);
      expect(CustomCrop.matchType('vegetables', types), isNull);
      expect(CustomCrop.matchType('iba pa', types), isNull);
    });

    test('choose: a listed crop type comes first', () {
      final choice = CustomCrop.choose('tomato', types: const ['Other', 'Tomatoes']);
      expect(choice.cropType, 'Tomatoes');
      expect(choice.matched, isTrue);
      expect(choice.usesFallback, isFalse);
      expect(choice.title, 'Tomatoes');
    });

    test('choose: else the catch-all type, with the name in the title', () {
      final choice = CustomCrop.choose(' dragon  fruit', title: 'Red', types: const ['Tomatoes', 'Iba pa']);
      expect(choice.cropName, 'Dragon fruit');
      expect(choice.cropType, 'Iba pa');
      expect(choice.matched, isFalse);
      expect(choice.usesFallback, isTrue);
      expect(choice.title, 'Dragon fruit – Red');
    });

    test('choose: else no type at all, so crop_name is sent', () {
      final choice = CustomCrop.choose('dragon fruit', types: const ['Tomatoes']);
      expect(choice.cropType, isNull);
      expect(choice.usesFallback, isFalse);
      expect(choice.cropName, 'Dragon fruit');
      expect(choice.title, 'Dragon fruit');
    });

    test('titleFor keeps a title that already starts with the crop name', () {
      expect(CustomCrop.titleFor('dragon fruit', ''), 'Dragon fruit');
      expect(CustomCrop.titleFor('dragon fruit', 'Dragon fruit - Red'), 'Dragon fruit - Red');
      expect(CustomCrop.titleFor('Dragon fruit', 'a' * 300).length, CustomCrop.maxLength);
    });

    test('splitTitle splits only on a spaced dash', () {
      final red = CustomCrop.splitTitle('Dragon fruit – Red');
      expect(red.name, 'Dragon fruit');
      expect(red.extra, 'Red');
      expect(CustomCrop.splitTitle('Dragon fruit - Red').name, 'Dragon fruit');
      expect(CustomCrop.splitTitle('Dragon fruit').extra, isNull);
      expect(CustomCrop.splitTitle('Pre-cut kamote').name, 'Pre-cut kamote');
    });

    test('displayName shows the typed name only for generic types', () {
      expect(CustomCrop.displayName('Onion', 'White onions'), 'Onion');
      expect(CustomCrop.displayName('Other', 'Dragon fruit – Red'), 'Dragon fruit');
      expect(CustomCrop.displayName('Other vegetables', 'Alugbati'), 'Alugbati');
      expect(CustomCrop.displayName(null, 'Kamote'), 'Kamote');
      expect(CustomCrop.displayName('Other', null), 'Other');
      expect(CustomCrop.displayName(null, '  '), isNull);
    });

    test('a farmer listing under "Other" is named by its title', () {
      final listing = FarmerListingModel.fromJson({
        'listing_id': 7,
        'crop_name': 'Other',
        'title': 'Dragon fruit – Red',
        'price_per_kg': 120,
        'available_stock_kg': 30,
        'is_active': true,
      });
      expect(listing.isCustomCrop, isTrue);
      expect(listing.cropName, 'Dragon fruit');
      expect(listing.cropTypeName, 'Other');
      // Renaming the title renames the crop.
      expect(listing.copyWith(title: 'Pitaya – White').cropName, 'Pitaya');
    });
  });

  group('SaleStatusResolver', () {
    test("today's feed (no dates, no stage) is On sale", () {
      final c = crop();
      expect(SaleStatusResolver.of(c, now: now), SaleStatus.onSale);
      expect(SaleStatusResolver.label(SaleStatus.onSale), 'On sale');
      expect(SaleStatusResolver.expectedHarvest(c, now: now), isNull);
    });

    test('a future harvest date is a Pre-order with that date', () {
      final c = crop(harvestStart: '2027-01-10');
      expect(SaleStatusResolver.of(c, now: now), SaleStatus.preOrder);
      expect(SaleStatusResolver.expectedHarvest(c, now: now), DateTime(2027, 1, 10));
      expect(SaleStatusResolver.labelWithDate(c, now: now), 'Pre-order · Harvest Jan 10');
    });

    test('a harvest date that has come is On sale', () {
      expect(SaleStatusResolver.of(crop(harvestStart: '2026-12-15'), now: now), SaleStatus.onSale);
      expect(SaleStatusResolver.of(crop(harvestStart: '2026-12-01'), now: now), SaleStatus.onSale);
    });

    test('a "growing" stage photo is a Pre-order, with no made-up date', () {
      final c = crop(stage: 'growing');
      expect(c.growthStage, 'Growing');
      expect(SaleStatusResolver.of(c, now: now), SaleStatus.preOrder);
      expect(SaleStatusResolver.labelWithDate(c, now: now), 'Pre-order');
      expect(SaleStatusResolver.of(crop(stage: 'land_preparation'), now: now), SaleStatus.preOrder);
    });

    test('a "harvesting" stage is On sale even before the planned date', () {
      final c = crop(stage: 'harvesting', harvestStart: '2027-01-10');
      expect(SaleStatusResolver.of(c, now: now), SaleStatus.onSale);
      expect(SaleStatusResolver.expectedHarvest(c, now: now), isNull);
    });

    test('sold-out stock keeps its sale status; crops without harvest date can be ordered', () {
      final soldOut = crop(stock: 0, stage: 'harvesting', harvestStart: '2026-12-10');
      expect(SaleStatusResolver.of(soldOut, now: now), SaleStatus.onSale);
      expect(CartProvider.unavailableLabel(soldOut), 'Sold out');
      expect(CartProvider.maxKgFor(soldOut), 0);
      final soldOutPreOrder = crop(stock: 0, harvestStart: '2027-01-10');
      expect(SaleStatusResolver.of(soldOutPreOrder, now: now), SaleStatus.preOrder);
      // No harvest date no longer blocks ordering.
      expect(CartProvider.unavailableLabel(crop()), isNull);
      expect(CartProvider.unavailableReason(crop()), isNull);
      expect(CartProvider.unavailableLabel(crop(harvestStart: '2027-01-10')), isNull);
    });

    test('CartProvider adds a crop without a harvest date', () {
      final cart = CartProvider();
      final res = cart.addItem(crop(), 10);
      expect(res.added, isTrue);
      cart.removeItem(crop().listingId!);
      expect(cart.isEmpty, isTrue);

      final dated = crop(harvestStart: '2027-01-10');
      expect(cart.addItem(dated, 10).added, isTrue);
      expect(cart.itemCount, 1);
    });
  });

  group('delivery estimate', () {
    test('earliest date is today when there is no harvest date', () {
      expect(earliestDeliveryDate(crop(), now: now), DateTime(2026, 12, 15));
    });

    test('earliest date is never before the harvest start', () {
      final c = crop(harvestStart: '2027-01-10');
      expect(earliestDeliveryDate(c, now: now), DateTime(2027, 1, 10));
      expect(isTooEarlyForDelivery(c, DateTime(2027, 1, 9), now: now), isTrue);
      expect(isTooEarlyForDelivery(c, DateTime(2027, 1, 10), now: now), isFalse);
    });

    test('latest date caps delivery to the harvest/estimated window', () {
      final singleDay = crop(harvestStart: '2027-01-10');
      expect(latestDeliveryDate(singleDay, now: now), DateTime(2027, 1, 10));
      expect(isOutsideDeliveryWindow(singleDay, DateTime(2027, 1, 9), now: now), isTrue);
      expect(isOutsideDeliveryWindow(singleDay, DateTime(2027, 1, 10), now: now), isFalse);
      expect(isOutsideDeliveryWindow(singleDay, DateTime(2027, 1, 11), now: now), isTrue);

      final windowed = CropService.parseMarketplaceListing({
        ...feedListing(harvestStart: '2027-01-10'),
        'calendar': {
          'calendar_id': 18,
          'harvesting_start': '2027-01-10',
          'harvesting_end': '2027-01-20',
        },
      });
      expect(latestDeliveryDate(windowed, now: now), DateTime(2027, 1, 20));
      expect(isOutsideDeliveryWindow(windowed, DateTime(2027, 1, 20), now: now), isFalse);
      expect(isOutsideDeliveryWindow(windowed, DateTime(2027, 1, 21), now: now), isTrue);
      // The estimate is the harvest itself.
      expect(estimateForCrop(windowed, now: now)!.label, 'Jan 10–20, 2027');
      // Halfway the harvest: a Preorder can still come from today on; stock
      // that is already harvested comes 2–4 days after ordering.
      final halfway = DateTime(2027, 1, 15, 9);
      expect(estimateForCrop(windowed..isPreorder = true, now: halfway)!.label, 'Jan 15–20, 2027');
      expect(estimateForCrop(windowed..isPreorder = false, now: halfway)!.label, 'Jan 17–19, 2027');
    });

    test('earliest date is never before today, even for a past harvest', () {
      final c = crop(harvestStart: '2026-12-01');
      expect(earliestDeliveryDate(c, now: now), DateTime(2026, 12, 15));
      expect(latestDeliveryDate(c, now: now), DateTime(2026, 12, 19));
      expect(isTooEarlyForDelivery(c, DateTime(2026, 12, 14), now: now), isTrue);
      expect(isTooLateForDelivery(c, DateTime(2026, 12, 20), now: now), isTrue);
    });

    test("the buyer's chosen date is the estimate when inside the window", () {
      final c = crop(harvestStart: '2027-01-10');
      final e = estimateForCrop(c, chosenDate: DateTime(2027, 1, 10), now: now)!;
      expect(e.chosenByBuyer, isTrue);
      expect(e.isSingleDay, isTrue);
      expect(e.label, 'Jan 10, 2027');
    });

    test('chosen dates outside the window fall back to the harvest', () {
      final c = crop(harvestStart: '2027-01-10');
      // Jan 5 is before the harvest, Jan 20 is after the window: neither is used.
      for (final bad in [DateTime(2027, 1, 5), DateTime(2027, 1, 20)]) {
        final e = estimateForCrop(c, chosenDate: bad, now: now)!;
        expect(e.chosenByBuyer, isFalse);
        expect(e.harvestStart, DateTime(2027, 1, 10));
        expect(e.onHarvestDay, isTrue);
        expect(e.label, 'Jan 10, 2027');
      }
    });

    test('an on-sale dated crop is counted from today; a window may cross the year', () {
      final today = estimateForCrop(crop(harvestStart: '2026-12-15'), now: now)!;
      expect(today.harvestStart, DateTime(2026, 12, 15));
      expect(today.label, 'Dec 17–19, 2026');
      final late = estimateForCrop(crop(harvestStart: '2026-12-29'), now: now)!;
      expect(late.label, 'Dec 29, 2026');
      final crossing = estimateForCrop(crop(harvestStart: '2026-12-01'), now: DateTime(2026, 12, 29, 9))!;
      expect(crossing.label, 'Dec 31, 2026 – Jan 2, 2027');
    });

    // An order as GET /api/businesses/orders/ sends it (one item).
    BuyerOrder order(Map<String, dynamic> extra) => BuyerOrder.fromJson({
          'order_id': 501,
          'reservation_status': 'reserved',
          'crop_name': 'Peanut',
          'items': [
            {'calendar_id': 18, 'quantity_kg': 10, 'price_per_kg': 75},
          ],
          'created_at': '2026-12-14T09:00:00',
          ...extra,
        });

    test('no harvest date: on sale comes in 2–4 days, still growing has no estimate', () {
      // Harvested before the farmer used the app: nothing to pick.
      final onSale = estimateForCrop(crop(), now: now)!;
      expect(onSale.onHarvestDay, isFalse);
      expect(onSale.label, 'Dec 17–19, 2026');
      expect(estimateForOrder(order({}), listings: [crop()], now: now)!.label, 'Dec 16–18, 2026');
      expect(estimateForCrop(crop(stage: 'growing'), now: now), isNull);
    });

    test('an open order uses its delivery date, else the harvest', () {
      final listings = [crop(harvestStart: '2027-01-10')];
      final picked = estimateForOrder(order({'delivery_date': '2027-01-20'}), listings: listings, now: now)!;
      expect(picked.chosenByBuyer, isTrue);
      expect(picked.from, DateTime(2027, 1, 20));

      final fromHarvest = estimateForOrder(order({}), listings: listings, now: now)!;
      expect(fromHarvest.label, 'Jan 10, 2027');
      // Unknown listing: no date is guessed.
      expect(estimateForOrder(order({}), listings: const [], now: now), isNull);
    });

    test('delivered or cancelled orders have no estimate', () {
      final listings = [crop(harvestStart: '2027-01-10')];
      final delivered = order({'reservation_status': 'delivered', 'delivery_date': '2027-01-12'});
      final tripDone = order({'delivery_status': 'completed'});
      final cancelled = order({'reservation_status': 'cancelled', 'delivery_date': '2027-01-12'});
      expect(estimateForOrder(delivered, listings: listings, now: now), isNull);
      expect(estimateForOrder(tripDone, listings: listings, now: now), isNull);
      expect(estimateForOrder(cancelled, listings: listings, now: now), isNull);
    });
  });

  group('monthly sales report', () {
    const december = SalesMonth(2026, 12);

    // A farmer order as GET /api/farmers/orders/ sends it: the crop is named
    // on the order, the item only has calendar, kg and price.
    FarmerOrderModel farmerOrder(
      int id, {
      required String crop,
      required double kg,
      required double price,
      String status = 'delivered',
      String? deliveryStatus,
      String? paymentStatus,
      String? deliveryDate,
      String? createdAt,
    }) =>
        FarmerOrderModel.fromJson({
          'order_id': id,
          'reservation_status': status,
          'order_status': 3, // a number id on the live server: ignored
          'crop_name': crop,
          'items': [
            {'calendar_id': id, 'quantity_kg': kg, 'price_per_kg': price},
          ],
          'total_payment': kg * price,
          'delivery_status': ?deliveryStatus,
          'payment_status': ?paymentStatus,
          'delivery_date': ?deliveryDate,
          'created_at': ?createdAt,
        });

    final orders = [
      // Placed in November, delivered in December: counts in December.
      farmerOrder(1, crop: 'Tomato', kg: 10, price: 50, deliveryDate: '2026-12-05', createdAt: '2026-11-28T10:00:00'),
      // No delivery date: counts by the day it was placed.
      farmerOrder(2,
          crop: 'Onion',
          kg: 20,
          price: 40,
          status: 'reserved',
          deliveryStatus: 'completed',
          createdAt: '2026-12-10T08:00:00'),
      farmerOrder(3, crop: 'tomato', kg: 4, price: 50, deliveryDate: '2026-12-12'),
      // Cancelled: left out.
      farmerOrder(4, crop: 'Tomato', kg: 5, price: 50, status: 'cancelled', deliveryDate: '2026-12-08'),
      // Not delivered or paid yet: pending, not revenue.
      farmerOrder(5, crop: 'Onion', kg: 3, price: 40, status: 'reserved', deliveryDate: '2026-12-20'),
      // Placed in December, delivered in January.
      farmerOrder(6, crop: 'Peanut', kg: 2, price: 75, deliveryDate: '2027-01-03', createdAt: '2026-12-28T09:00:00'),
    ];

    test('orders fall in the month of their delivery date, else created_at', () {
      expect(orders[0].salesDate, DateTime(2026, 12, 5));
      expect(orders[1].salesDate, DateTime(2026, 12, 10, 8));
      expect(orders[5].salesDate, DateTime(2027, 1, 3));
    });

    test('revenue counts sold orders only; cancelled is left out', () {
      final report = MonthlySalesReport.of(orders, december);
      expect(report.hasSales, isTrue);
      expect(report.soldOrders, 3);
      expect(report.revenue, 500 + 800 + 200);
      expect(report.kgSold, 34);
      expect(report.averagePricePerKg, closeTo(1500 / 34, 0.001));
      expect(orderSaleStatusOf(orders[3]), OrderSaleStatus.cancelled);
    });

    test('pending orders are reported separately', () {
      final report = MonthlySalesReport.of(orders, december);
      expect(report.pendingOrders, 1);
      expect(report.pendingValue, 120);
      expect(report.pendingKg, 3);
    });

    test('a paid order counts as a sale before it is delivered', () {
      final paid = farmerOrder(7,
          crop: 'Kamote', kg: 1, price: 60, status: 'reserved', paymentStatus: 'paid', deliveryDate: '2026-12-22');
      expect(orderSaleStatusOf(paid), OrderSaleStatus.sold);
      expect(MonthlySalesReport.of([paid], december).revenue, 60);
    });

    test('top crops are grouped by name, biggest revenue first', () {
      final crops = MonthlySalesReport.of(orders, december).crops;
      expect(crops.map((c) => c.name), ['Onion', 'Tomato']);
      expect(crops[0].revenue, 800);
      expect(crops[1].revenue, 700);
      expect(crops[1].orders, 2);
      expect(crops[0].share, closeTo(800 / 1500, 0.001));
    });

    test('December rolls over to January of the next year', () {
      expect(december.next, const SalesMonth(2027, 1));
      expect(const SalesMonth(2027, 1).previous, december);
      expect(december.label, 'December 2026');
      final january = MonthlySalesReport.of(orders, december.next);
      expect(january.revenue, 150);
      expect(january.crops.single.name, 'Peanut');
      expect(MonthlySalesReport.monthsWithSales(orders), [const SalesMonth(2027, 1), december]);
      // Order 1 was placed in November but counts by its December delivery.
      expect(MonthlySalesReport.earliestMonth(orders), december);
    });

    test('an empty month has no sales', () {
      final report = MonthlySalesReport.of(orders, const SalesMonth(2026, 10));
      expect(report.hasSales, isFalse);
      expect(report.revenue, 0);
      expect(report.crops, isEmpty);
    });

    OpexListingEntry entry(int id, List<Map<String, dynamic>>? expenses, {bool loaded = true}) {
      final e = OpexListingEntry(FarmerListingModel.fromJson({
        'listing_id': id,
        'crop_name': 'Tomato',
        'title': 'Tomato',
        'price_per_kg': 50,
        'available_stock_kg': 10,
        'is_active': true,
      }));
      e.expenses = expenses?.map(ListingExpense.fromJson).toList();
      e.initialLoadDone = loaded;
      return e;
    }

    final entries = [
      entry(1, [
        {'expense_id': 1, 'tag': 'Fertilizer — 2 sacks urea', 'amount': '300.00', 'expense_date': '2026-12-03'},
        {'expense_id': 2, 'tag': 'Labor', 'amount': 200, 'expense_date': '2026-12-20'},
        {'expense_id': 3, 'tag': 'Seeds', 'amount': 100, 'expense_date': '2026-11-30'},
        {'expense_id': 4, 'tag': 'Transport', 'amount': 50, 'expense_date': null},
      ]),
      entry(2, [
        {'expense_id': 5, 'tag': 'Packaging', 'amount': 80, 'expense_date': '2027-01-02'},
      ]),
    ];

    test("OPEX counts that month's dated expenses by category", () {
      final opex = MonthlyOpex.of(entries, december);
      expect(opex.total, 500);
      expect(opex.count, 2);
      expect(opex.byCategory.map((c) => c.label), ['Fertilizer', 'Labor']);
      expect(opex.undatedTotal, 50);
      expect(opex.undatedCount, 1);
      expect(opex.isComplete, isTrue);
      expect(MonthlyOpex.of(entries, december.next).total, 80);
    });

    test('net is revenue minus that month\'s OPEX', () {
      final report = MonthlySalesReport.of(orders, december);
      final opex = MonthlyOpex.of(entries, december);
      expect(report.revenue - opex.total, 1000);
    });

    test('OPEX that is loading or failed is reported, not counted', () {
      final opex = MonthlyOpex.of([...entries, entry(3, null, loaded: false), entry(4, null)], december);
      expect(opex.total, 500);
      expect(opex.cropCount, 4);
      expect(opex.loadingCount, 1);
      expect(opex.failedCount, 1);
      expect(opex.isLoading, isTrue);
      expect(opex.isComplete, isFalse);
    });
  });
}
