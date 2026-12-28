import 'package:intl/intl.dart';
import '../models/buyer_order.dart';
import '../services/crop_service.dart';
import 'crop_status.dart';

// Delivery dates for buyers: the first date they may pick at checkout, and
// the estimated delivery window shown on the crop page, cart and orders.
// Nothing here invents a date: when the farmer set no harvest date and the
// crop is still growing, or an order's listing is unknown, there is no
// estimate (null).

/// The buffer added after ordering a crop that is already harvested. (A
/// crop still growing is delivered on a harvest day: see [harvestDelivery].) Change these two numbers to change every
/// estimate in the app.
class DeliveryBuffer {
  DeliveryBuffer._();

  /// Days to harvest, sort and pack an order before it leaves the farm.
  static const int processingDays = 2;

  /// Extra days for the trip and small delays on the road.
  static const int transitDays = 2;

  /// First and last day of the window, counted from the base date.
  static const int minDays = processingDays;
  static const int maxDays = processingDays + transitDays;
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// The server's "today". The server refuses delivery dates before its own
/// date and runs on UTC, so this is the later of the phone's date and the
/// UTC date (in the Philippines that is simply today).
DateTime serverToday({DateTime? now}) {
  final n = now ?? DateTime.now();
  final local = _dateOnly(n.toLocal());
  final utc = n.toUtc();
  final server = DateTime(utc.year, utc.month, utc.day);
  return server.isAfter(local) ? server : local;
}

/// The farmer's latest update says the crop is already being harvested
/// ("Harvesting", "Packing", "Ready"). Like [SaleStatusResolver], that
/// update wins over a planned harvest date that is still ahead.
bool harvestHasStarted(CropData crop) => CropStatusResolver.isHarvestStage(crop.growthStage);

/// First day of the farmer's harvest (date only), or null when not set.
/// Also null once [harvestHasStarted]: the harvest is under way, so a
/// planned date no longer holds deliveries back.
DateTime? harvestStartOf(CropData crop) =>
    (crop.hasHarvestDate && !harvestHasStarted(crop)) ? _dateOnly(crop.harvestDate) : null;

/// The first delivery date a buyer may pick for [crop]: the server's
/// today, but never before the harvest starts when the farmer set a date.
DateTime earliestDeliveryDate(CropData crop, {DateTime? now}) {
  final today = serverToday(now: now);
  final harvest = harvestStartOf(crop);
  return (harvest != null && harvest.isAfter(today)) ? harvest : today;
}

/// True when [date] is before [earliestDeliveryDate] (it has passed, or it
/// is before the harvest).
bool isTooEarlyForDelivery(CropData crop, DateTime date, {DateTime? now}) =>
    _dateOnly(date).isBefore(earliestDeliveryDate(crop, now: now));

/// Last day of the farmer's harvest window (date only), or the harvest start
/// date when no end date is set; null when the farmer set no harvest date.
DateTime? harvestEndOf(CropData crop) {
  if (!crop.hasHarvestDate) return null;
  final start = _dateOnly(crop.harvestDate);
  final end = crop.harvestEndDate == null ? start : _dateOnly(crop.harvestEndDate!);
  return end.isAfter(start) ? end : start;
}

/// True when [crop] is delivered on one of its harvest days: a Preorder, or
/// a harvest that is still ahead. The server then only accepts a delivery
/// date inside the harvesting dates.
bool deliversOnHarvestDay(CropData crop, {DateTime? now}) {
  final today = serverToday(now: now);
  final end = harvestEndOf(crop);
  if (end == null || end.isBefore(today)) return false;
  if (crop.isPreorder) return true;
  final start = harvestStartOf(crop);
  return start != null && start.isAfter(today);
}

/// The last day [crop] can be delivered: the end of the harvest when it is
/// [deliversOnHarvestDay], else [DeliveryBuffer.maxDays] from today.
DateTime latestDeliveryDate(CropData crop, {DateTime? now}) {
  final end = harvestEndOf(crop);
  if (end != null && deliversOnHarvestDay(crop, now: now)) return end;
  final earliest = earliestDeliveryDate(crop, now: now);
  return DateTime(earliest.year, earliest.month, earliest.day + DeliveryBuffer.maxDays);
}

/// True when [date] is after [latestDeliveryDate] (outside the crop's
/// harvest/estimated delivery window).
bool isTooLateForDelivery(CropData crop, DateTime date, {DateTime? now}) =>
    _dateOnly(date).isAfter(latestDeliveryDate(crop, now: now));

/// True when [date] is before [earliestDeliveryDate] or after
/// [latestDeliveryDate].
bool isOutsideDeliveryWindow(CropData crop, DateTime date, {DateTime? now}) =>
    isTooEarlyForDelivery(crop, date, now: now) || isTooLateForDelivery(crop, date, now: now);

/// When an order should arrive: one day the buyer picked, or a window.
class DeliveryEstimate {
  /// First and last day of the window (the same day for a picked date).
  final DateTime from;
  final DateTime to;

  /// The buyer picked this date at checkout.
  final bool chosenByBuyer;

  /// The harvest start the window was counted from; null when it was
  /// counted from today or the order date instead.
  final DateTime? harvestStart;

  /// The window is the harvest itself (a crop not harvested yet).
  final bool onHarvestDay;

  const DeliveryEstimate({
    required this.from,
    required this.to,
    this.chosenByBuyer = false,
    this.harvestStart,
    this.onHarvestDay = false,
  });

  /// The date the buyer picked.
  factory DeliveryEstimate.chosen(DateTime date) {
    final day = _dateOnly(date);
    return DeliveryEstimate(from: day, to: day, chosenByBuyer: true);
  }

  /// [DeliveryBuffer.minDays] to [DeliveryBuffer.maxDays] after [base].
  factory DeliveryEstimate.after(DateTime base, {DateTime? harvestStart}) {
    final day = _dateOnly(base);
    return DeliveryEstimate(
      from: DateTime(day.year, day.month, day.day + DeliveryBuffer.minDays),
      to: DateTime(day.year, day.month, day.day + DeliveryBuffer.maxDays),
      harvestStart: harvestStart,
    );
  }

  /// Delivered on a harvest day: from [start] (or [earliest], when the
  /// harvest is already under way) until [end].
  factory DeliveryEstimate.onHarvestDay(DateTime start, DateTime end, {required DateTime earliest}) {
    final first = _dateOnly(start);
    final last = _dateOnly(end);
    final day = _dateOnly(earliest);
    return DeliveryEstimate(
      from: day.isAfter(first) && !day.isAfter(last) ? day : first,
      to: last.isBefore(first) ? first : last,
      harvestStart: first,
      onHarvestDay: true,
    );
  }

  bool get isSingleDay => from == to;

  static final DateFormat _full = DateFormat('MMM d, yyyy');
  static final DateFormat _monthDay = DateFormat('MMM d');

  /// "Jan 12, 2027", "Jan 12–14, 2027", "Jan 30 – Feb 1, 2027" or
  /// "Dec 30, 2026 – Jan 1, 2027".
  String get label {
    if (isSingleDay) return _full.format(from);
    if (from.year != to.year) return '${_full.format(from)} – ${_full.format(to)}';
    if (from.month != to.month) return '${_monthDay.format(from)} – ${_full.format(to)}';
    return '${_monthDay.format(from)}–${to.day}, ${to.year}';
  }

  /// One plain line on where the date comes from.
  String get basis {
    if (chosenByBuyer) return 'The delivery date you picked.';
    if (onHarvestDay) return 'Delivered on a harvest day.';
    const days = '${DeliveryBuffer.minDays}–${DeliveryBuffer.maxDays} days';
    if (harvestStart != null) {
      return 'About $days after the harvest starts (${_full.format(harvestStart!)}), for packing and travel.';
    }
    return 'About $days for packing and travel.';
  }

  /// The whole window is before today (an open order is running late).
  bool isPastDue({DateTime? now}) => to.isBefore(_dateOnly(now ?? DateTime.now()));
}

/// True when [crop] is still growing and the farmer set no harvest date, so
/// nobody knows yet when it can be delivered. A crop on sale without a
/// harvest date was already harvested (often before the farmer used the
/// app): it is delivered a few days after ordering.
bool _growingWithNoDate(CropData crop, {DateTime? now}) =>
    !crop.hasHarvestDate && (crop.isPreorder || SaleStatusResolver.of(crop, now: now) == SaleStatus.preOrder);

/// Said in place of a missing harvest date: a crop on sale was already
/// harvested, one still growing has no date yet.
String noHarvestDateLabel(CropData crop) => _growingWithNoDate(crop) ? 'Harvest date not set' : 'Already harvested';

/// The estimate for ordering [crop] now: the buyer's [chosenDate] when set
/// and inside `[earliestDeliveryDate, latestDeliveryDate]`, else the harvest
/// days of a crop not harvested yet, else 2–4 days from today. A chosen
/// date outside the allowed window is not used. Null when the crop is still
/// growing and has no harvest date.
DeliveryEstimate? estimateForCrop(CropData crop, {DateTime? chosenDate, DateTime? now}) {
  if (_growingWithNoDate(crop, now: now)) return null;
  if (chosenDate != null && !isOutsideDeliveryWindow(crop, chosenDate, now: now)) {
    return DeliveryEstimate.chosen(chosenDate);
  }
  final today = serverToday(now: now);
  if (deliversOnHarvestDay(crop, now: now)) {
    return DeliveryEstimate.onHarvestDay(crop.harvestDate, harvestEndOf(crop)!, earliest: today);
  }
  final harvest = harvestStartOf(crop);
  final fromHarvest = harvest != null && !harvest.isBefore(today);
  return DeliveryEstimate.after(fromHarvest ? harvest : today, harvestStart: fromHarvest ? harvest : null);
}

/// The listing [order] was placed for: by listing id, else by crop
/// calendar id (the live order list only sends the calendar id).
CropData? listingForOrder(BuyerOrder order, List<CropData> listings) {
  final listingId = order.listingId;
  if (listingId != null) {
    for (final crop in listings) {
      if (crop.listingId == '$listingId') return crop;
    }
  }
  final calendarId = order.calendarId;
  if (calendarId != null) {
    for (final crop in listings) {
      if (crop.calendarId == '$calendarId') return crop;
    }
  }
  return null;
}

/// Every listing the buyer feed showed during this session, by listing id
/// and by crop calendar id. The server leaves sold-out listings out of the
/// feed, so an order that bought the last kg loses its listing there; its
/// name and harvest date are still known from here. Only for naming orders
/// and estimating their delivery: the stock and price kept here can be old.
class SeenListings {
  SeenListings._();

  static final Map<String, CropData> _byListingId = {};
  static final Map<String, CropData> _byCalendarId = {};

  /// The feed last copied into the maps.
  static List<CropData>? _feedSeen;
  static bool _listening = false;

  /// Remembers every feed loaded from now on (call it when the buyer
  /// dashboard opens). Safe to call again.
  static void startListening() {
    if (_listening) return;
    _listening = true;
    CropService.marketplaceFeedVersion.addListener(_rememberFeed);
  }

  static void _rememberFeed() {
    final feed = CropService.lastMarketplaceListings;
    if (identical(feed, _feedSeen)) return;
    _feedSeen = feed;
    remember(feed);
  }

  /// Remembers [listings], e.g. the cart lines just ordered. A newer copy
  /// replaces an older one.
  static void remember(Iterable<CropData> listings) {
    for (final crop in listings) {
      final listingId = crop.listingId;
      final calendarId = crop.calendarId;
      if (listingId != null) _byListingId[listingId] = crop;
      if (calendarId != null) _byCalendarId[calendarId] = crop;
    }
  }

  /// The listing [order] was placed for, if it was seen this session.
  static CropData? forOrder(BuyerOrder order) {
    _rememberFeed();
    final listingId = order.listingId;
    final calendarId = order.calendarId;
    return (listingId == null ? null : _byListingId['$listingId']) ??
        (calendarId == null ? null : _byCalendarId['$calendarId']);
  }

  /// Forgets everything (on logout).
  static void clear() {
    _byListingId.clear();
    _byCalendarId.clear();
    _feedSeen = null;
  }
}

/// The listing [order] was placed for: the copy in the last loaded feed,
/// else one seen earlier this session that has left the feed since (see
/// [SeenListings]). Null when nothing is known about it.
CropData? knownListingForOrder(BuyerOrder order) =>
    listingForOrder(order, CropService.lastMarketplaceListings) ?? SeenListings.forOrder(order);

/// The order (or its delivery trip) is done: delivered or completed.
bool orderDelivered(BuyerOrder order) {
  final delivery = (order.deliveryStatus ?? '').toLowerCase();
  return const {'delivered', 'completed', 'fulfilled', 'received'}.contains(order.status) ||
      delivery == 'completed' ||
      delivery == 'delivered';
}

/// The order was cancelled, rejected or expired: nothing will be delivered.
bool orderStopped(BuyerOrder order) {
  final status = order.status;
  return status.contains('cancel') ||
      const {'rejected', 'expired', 'failed', 'declined', 'withdrawn', 'lapsed', 'unpaid'}.contains(status);
}

/// The steps of a v3 Order: the buyer sends it, the farmer accepts it with
/// a pickup date, it leaves the farm, it arrives, and paying completes it.
const List<String> buyerV3OrderSteps = [
  'Order Sent',
  'Accepted',
  'Picked Up',
  'Arrived',
  'Paid',
];

/// The step names for [order]: v3 or old.
List<String> buyerOrderStepsFor(BuyerOrder order) => order.isV3 ? buyerV3OrderSteps : buyerOrderSteps;

/// The buyer must pay now: a delivered Order has arrived, or a Buyer
/// Pickup was collected (and no problem report is waiting for Staff). The
/// server's `actions` decide when it sent them.
bool orderAwaitsPayment(BuyerOrder order) =>
    order.isV3 &&
    !order.paymentSucceeded &&
    (order.actions?.has('pay') ??
        (!order.problemWaiting &&
            (order.status == 'arrived' || (order.status == 'picked_up' && order.fulfilment == 'buyer_pickup'))));

/// The steps of an order as the backend really tracks them today:
/// the order is placed and the farmer's stock is reserved at once, a
/// logistics company then plans a delivery trip, the trip starts (in
/// transit), and completing it marks the order delivered. The backend has
/// no farmer "accept" step.
const List<String> buyerOrderSteps = [
  'Order Placed',
  'Stock Reserved',
  'Delivery Scheduled',
  'In Transit',
  'Delivered',
];

/// Index in [buyerOrderSteps] the open [order] has reached (0 to 4).
///
/// The buyer order list sends the reservation status and the trip id, not
/// the trip's own status, so a planned trip and a trip on the road both show
/// as "Delivery Scheduled" until the server also sends `delivery_status`
/// (the farmer list already does) or the order is delivered.
int buyerOrderStep(BuyerOrder order) {
  if (order.isV3) {
    switch (order.status) {
      case 'completed':
        return 4;
      case 'arrived':
        return 3;
      case 'picked_up':
        // A collected Buyer Pickup has no Arrived step: it is at the buyer.
        return order.fulfilment == 'buyer_pickup' ? 3 : 2;
      case 'accepted':
        return 1;
      default:
        return 0;
    }
  }
  if (orderDelivered(order)) return 4;
  const moving = {'in_transit', 'shipped', 'out_for_delivery', 'dispatched', 'on_the_way', 'picked_up'};
  final delivery = (order.deliveryStatus ?? '').toLowerCase().replaceAll(' ', '_');
  if (moving.contains(order.status) || moving.contains(delivery)) return 3;
  const scheduled = {'planned', 'scheduled', 'awaiting_trip', 'packed', 'packing', 'ready', 'ready_for_pickup'};
  if ((order.tripId ?? '').trim().isNotEmpty || scheduled.contains(order.status) || delivery == 'planned') return 2;
  const reserved = {'reserved', 'confirmed', 'accepted', 'pending', 'placed'};
  if (reserved.contains(order.status)) return 1;
  return 0;
}

/// Short status for the buyer's order card: "Delivered", "In transit",
/// "Delivery scheduled", "Reserved", or the server's own word when the order
/// was cancelled or has a status this app doesn't know.
String buyerOrderStatusLabel(BuyerOrder order) {
  if (orderStopped(order)) return order.statusLabel;
  if (order.isV3) {
    if (orderAwaitsPayment(order)) return order.status == 'arrived' ? 'Arrived: pay now' : 'Collected: pay now';
    switch (order.status) {
      case 'proposed':
        return 'Waiting for the farmer';
      case 'accepted':
        return 'Accepted';
      case 'picked_up':
        return 'On the way';
      case 'arrived':
        return 'Arrived';
      case 'completed':
        return 'Paid';
    }
    return order.statusLabel;
  }
  switch (buyerOrderStep(order)) {
    case 4:
      return 'Delivered';
    case 3:
      return 'In transit';
    case 2:
      return 'Delivery scheduled';
    case 1:
      return 'Reserved';
    default:
      return order.statusLabel;
  }
}

/// Delivered or stopped: nothing left to estimate.
bool orderIsFinished(BuyerOrder order) => orderDelivered(order) || orderStopped(order);

/// An open order that is on its way: a delivery trip has been assigned to
/// it, or its status says it is moving. (A delivery company the buyer only
/// asked for doesn't count.)
bool orderOnTheWay(BuyerOrder order) {
  if (orderIsFinished(order)) return false;
  if (order.isV3) return order.status == 'picked_up' || order.status == 'arrived';
  if ((order.tripId ?? '').trim().isNotEmpty) return true;
  const moving = {'in_transit', 'shipped', 'out_for_delivery', 'dispatched', 'on_the_way', 'picked_up'};
  final delivery = (order.deliveryStatus ?? '').toLowerCase().replaceAll(' ', '_');
  return moving.contains(order.status) || moving.contains(delivery);
}

/// The estimate for an order that is still on its way: the delivery date
/// that was set; else the harvest days of a crop not harvested yet when it
/// was ordered, else 2–4 days after the order date. The harvest is read from
/// its listing (found in [listings], by default
/// [knownListingForOrder]). Null for finished orders, for a growing crop
/// with no harvest date, and when the listing is unknown: without it
/// nothing says whether the crop is harvested yet, so no date is guessed.
DeliveryEstimate? estimateForOrder(BuyerOrder order, {List<CropData>? listings, DateTime? now}) {
  if (orderIsFinished(order)) return null;
  final picked = order.deliveryDate;
  // A "2027-01-10" date: keep the calendar day as the server wrote it.
  if (picked != null) return DeliveryEstimate.chosen(picked);

  final crop = listings != null ? listingForOrder(order, listings) : knownListingForOrder(order);
  final placed = order.createdAt == null ? null : _dateOnly(order.createdAt!.toLocal());
  final base = placed ?? serverToday(now: now);
  if (crop == null) {
    // The server says it isn't a Preorder: the stock was on hand.
    return order.isV3 && !order.isPreorder ? DeliveryEstimate.after(base) : null;
  }
  if (_growingWithNoDate(crop, now: now)) return null;
  final harvest = harvestStartOf(crop);
  if (crop.hasHarvestDate && (order.isPreorder || (harvest != null && harvest.isAfter(base)))) {
    final today = serverToday(now: now);
    return DeliveryEstimate.onHarvestDay(crop.harvestDate, harvestEndOf(crop)!, earliest: today.isAfter(base) ? today : base);
  }
  final fromHarvest = harvest != null && !harvest.isBefore(base);
  return DeliveryEstimate.after(fromHarvest ? harvest : base, harvestStart: fromHarvest ? harvest : null);
}
