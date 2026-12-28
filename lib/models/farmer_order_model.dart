import 'freshness.dart';
import '../services/ratings_service.dart' show RatingSummary;
import 'order_action.dart';
import 'order_history.dart';
// A buyer order as the farmer sees it (GET /api/farmers/orders/).
//
// The order JSON has not been verified against the live backend yet (no
// orders existed when this was written), so every field is read defensively
// and [FarmerOrderModel.fromJson] never throws. Missing values stay null so
// the UI can say "Not set" instead of showing invented data.

/// How an order's status is grouped for filters, colours and totals.
enum OrderStatusGroup { open, delivered, cancelled, other }

String? _str(dynamic v) {
  if (v == null || v is Map || v is List) return null;
  final s = v.toString().trim();
  if (s.isEmpty || s.toLowerCase() == 'null') return null;
  return s;
}

/// An id as text: 12 and 12.0 both become "12".
String? _idStr(dynamic v) {
  if (v is num) return v == v.truncate() ? v.toInt().toString() : v.toString();
  return _str(v);
}

double? _toDouble(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  if (v is String) {
    final cleaned = v.replaceAll(RegExp(r'[^0-9.\-]'), '');
    return cleaned.isEmpty ? null : double.tryParse(cleaned);
  }
  return null;
}

/// The first value among [keys] that parses as a number.
double? _firstNum(Map<String, dynamic> json, List<String> keys) {
  for (final k in keys) {
    final v = _toDouble(json[k]);
    if (v != null) return v;
  }
  return null;
}

String? _firstStr(Map json, List<String> keys) {
  for (final k in keys) {
    final v = _str(json[k]);
    if (v != null) return v;
  }
  return null;
}

DateTime? _date(dynamic v) {
  final s = _str(v);
  if (s == null) return null;
  return DateTime.tryParse(s)?.toLocal();
}

/// Reads a crop/listing reference that may be a name, an id or a nested map.
({String? id, String? name}) _ref(dynamic v) {
  if (v is Map) {
    String? name = _firstStr(v, const ['crop_name', 'title', 'name', 'listing_title', 'crop_type_name']);
    if (name == null && v['crop'] is Map) name = _ref(v['crop']).name;
    if (name == null && v['crop_type'] is Map) name = _ref(v['crop_type']).name;
    final id = _idStr(v['listing_id']) ?? _idStr(v['crop_id']) ?? _idStr(v['id']);
    return (id: id, name: name);
  }
  if (v is num) return (id: _idStr(v), name: null);
  final s = _str(v);
  if (s == null) return (id: null, name: null);
  if (int.tryParse(s) != null) return (id: s, name: null);
  return (id: null, name: s);
}

/// One crop line of an order.
class FarmerOrderItem {
  final String? cropName;
  final String? listingId;
  final double? quantityKg;
  final double? pricePerKg;
  final double? subtotal;

  const FarmerOrderItem({
    this.cropName,
    this.listingId,
    this.quantityKg,
    this.pricePerKg,
    this.subtotal,
  });

  /// The server's subtotal, else quantity x price when both are known.
  double? get lineTotal {
    if (subtotal != null) return subtotal;
    if (quantityKg != null && pricePerKg != null) return quantityKg! * pricePerKg!;
    return null;
  }

  bool get hasContent => cropName != null || listingId != null || quantityKg != null;

  factory FarmerOrderItem.fromJson(Map<String, dynamic> json) {
    final listing = _ref(json['listing']);
    final crop = _ref(json['crop']);
    double? price = _firstNum(json, const ['agreed_price_per_kg', 'price_per_kg', 'unit_price', 'price_per_unit']);
    if (price == null && json['listing'] is Map) {
      price = _toDouble((json['listing'] as Map)['price_per_kg']);
    }
    return FarmerOrderItem(
      cropName: _firstStr(json, const ['crop_name', 'listing_title', 'title', 'product_name']) ??
          listing.name ??
          crop.name ??
          _str(json['name']),
      listingId: _idStr(json['listing_id']) ?? listing.id,
      quantityKg: _firstNum(json, const ['quantity_kg', 'quantity', 'qty_kg', 'qty']),
      pricePerKg: price,
      subtotal: _firstNum(json, const ['subtotal', 'line_total', 'total_price', 'amount']),
    );
  }
}

class FarmerOrderModel {
  /// The server's order id, or '' when it sent none.
  final String orderId;

  /// Every crop line in the order (never invented: empty when unknown).
  final List<FarmerOrderItem> items;

  /// The ordered crop's id (`crop_id`), the same id the farmer's listing has.
  final String? cropId;

  final String? farmName;

  /// A real buyer id from the server, or null. Never a placeholder.
  final String? buyerId;
  final String? buyerName;
  final String? businessName;

  final double? quantityKg;

  /// Order total in pesos, or null when the server gave no way to work it out.
  final double? totalPayment;

  /// Lower-case status from `reservation_status` / `status`, '' when missing.
  final String reservationStatus;

  /// Lower-case `delivery_status`, or null when missing.
  final String? deliveryStatus;

  /// Lower-case `order_status` when the server sends it as text (e.g.
  /// "delivered"). The live server sends a number id today, which is ignored.
  final String? orderStatus;

  /// Lower-case `payment_status` ("paid" when `is_paid` is true), or null.
  /// The live server sends neither today.
  final String? paymentStatus;

  /// `delivery_date` exactly as sent, and parsed when it is a date.
  final String? deliveryDateRaw;
  final DateTime? deliveryDate;

  final DateTime? createdAt;

  // --- v3 Orders (/api/farmers/v3/orders/) -----------------------------------
  // A v3 Order is proposed by the Buyer at an Agreed Price and answered by the
  // Farmer (Accept with a Pickup Date, or Decline). Old (v1/v2) orders leave
  // these empty.

  /// 3 for a v3 Order, 1 for an old order.
  final int version;

  /// Who carries it: `mover`, `farmer_delivers` or `buyer_pickup`.
  final String? fulfilment;
  final String? pickupDateRaw;
  final double? agreedPricePerKg;
  final double? listingPricePerKg;
  final double? produceTotal;
  final double? deliveryFee;
  final double? distanceKm;
  final bool isPreorder;
  final String? declineReason;
  final String? listingTitle;
  final bool hasArrivalPhoto;

  /// The 24-hour deadline for the Buyer to pay, while they are asked to.
  final DateTime? payBy;

  /// The Mover holding the Delivery: name and user id (for chat).
  final String? moverName;
  final String? moverUserId;

  /// The Buyer's record, shown before accepting: Violations and completed Orders.
  final int? buyerStrikes;
  final int? buyerCompletedOrders;

  /// The Buyer's rating summary (`buyer_rating`), null below 3 Ratings, and
  /// the Mover's (`mover.rating`), information only.
  final RatingSummary? buyerRating;
  final RatingSummary? moverRating;

  /// The harvest's Freshness and the server's ETA (v3; estimates).
  final Freshness? freshness;
  final ServerEta? eta;

  /// Shared pickup (capstone ticket 12): the Farmer said yes, and how many
  /// other Farms in the same town ship to the same area in this window
  /// (counts only; never who). [poolingFarms] is null when none.
  final bool openToSharedPickup;
  final int? poolingFarms;
  final double? poolingKg;

  /// Every status change, oldest first (v3 only).
  final List<OrderHistoryStep> history;

  /// What the farmer may do now, as the server says; null on old orders.
  final OrderActions? actions;

  const FarmerOrderModel({
    required this.orderId,
    this.items = const [],
    this.cropId,
    this.farmName,
    this.buyerId,
    this.buyerName,
    this.businessName,
    this.quantityKg,
    this.totalPayment,
    this.reservationStatus = '',
    this.deliveryStatus,
    this.orderStatus,
    this.paymentStatus,
    this.deliveryDateRaw,
    this.deliveryDate,
    this.createdAt,
    this.version = 1,
    this.fulfilment,
    this.pickupDateRaw,
    this.agreedPricePerKg,
    this.listingPricePerKg,
    this.produceTotal,
    this.deliveryFee,
    this.distanceKm,
    this.isPreorder = false,
    this.declineReason,
    this.listingTitle,
    this.hasArrivalPhoto = false,
    this.payBy,
    this.moverName,
    this.moverUserId,
    this.buyerStrikes,
    this.buyerCompletedOrders,
    this.buyerRating,
    this.moverRating,
    this.freshness,
    this.eta,
    this.openToSharedPickup = false,
    this.poolingFarms,
    this.poolingKg,
    this.history = const [],
    this.actions,
  });

  bool get isV3 => version == 3;

  /// The v3 status (`proposed`, `accepted`, …), or null for an old order.
  String? get v3Status => isV3 ? reservationStatus : null;

  /// Waiting for the Farmer to Accept or Decline.
  bool get needsAnswer => actions == null ? v3Status == 'proposed' : actions!.has('accept') || actions!.has('decline');

  bool get farmerDelivers => fulfilment == 'farmer_delivers';
  bool get isBuyerPickup => fulfilment == 'buyer_pickup';

  /// Shared pickup can be changed: an Accepted Order a Mover carries.
  bool get canSharePickup => v3Status == 'accepted' && fulfilment == 'mover';

  /// The Farmer marks it Picked Up: they set off with it (Farmer delivers),
  /// or the Buyer collected it at the Farm (Buyer Pickup).
  bool get canMarkPickedUp => actions == null
      ? v3Status == 'accepted' && (farmerDelivers || isBuyerPickup)
      : actions!.can('picked_up') || actions!.can('collected');

  /// The Farmer marks it Arrived, with a photo (Farmer delivers only).
  bool get canMarkArrived =>
      actions == null ? v3Status == 'picked_up' && farmerDelivers : actions!.can('arrived');

  DateTime? get pickupDate => _date(pickupDateRaw);

  int? get numericId => int.tryParse(orderId);

  String get displayId => orderId.isEmpty ? 'Order' : 'Order #$orderId';

  /// Business name first, then the buyer's own name; null when neither came.
  String? get buyerDisplayName => businessName ?? buyerName;

  bool get canMessageBuyer => buyerId != null && buyerId!.isNotEmpty;

  /// Crop names of all items, e.g. "Mango, Corn". 'Crop not specified' when none.
  String get cropName {
    final names = <String>[];
    for (final item in items) {
      final n = item.cropName;
      if (n != null && !names.contains(n)) names.add(n);
    }
    return names.isEmpty ? 'Crop not specified' : names.join(', ');
  }

  static String _normalise(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '_');

  static const _cancelledStatuses = {
    'cancelled', 'canceled', 'cancelled_by_buyer', 'rejected', 'declined', 'refunded', 'expired', 'void', 'failed',
    // v3 endings.
    'withdrawn', 'lapsed', 'unpaid',
  };
  static const _deliveredStatuses = {
    'delivered', 'completed', 'complete', 'fulfilled', 'done', 'received',
  };
  static const _openStatuses = {
    'reserved', 'pending', 'confirmed', 'accepted', 'processing', 'placed', 'new', 'open', 'paid', 'scheduled',
    'awaiting_trip', 'planned', 'in_transit', 'for_delivery', 'preorder', 'pre_order', 'preordered', 'pre_ordered',
    // v3: waiting for the Farmer, on its way, or waiting for the Buyer to pay.
    'proposed', 'picked_up', 'arrived',
  };

  OrderStatusGroup get statusGroup {
    final s = reservationStatus;
    final o = orderStatus ?? '';
    if (_cancelledStatuses.contains(s) || _cancelledStatuses.contains(o)) return OrderStatusGroup.cancelled;
    if (_deliveredStatuses.contains(s) ||
        _deliveredStatuses.contains(o) ||
        _deliveredStatuses.contains(deliveryStatus ?? '')) {
      return OrderStatusGroup.delivered;
    }
    if (_openStatuses.contains(s)) return OrderStatusGroup.open;
    return OrderStatusGroup.other;
  }

  bool get isCancelled => statusGroup == OrderStatusGroup.cancelled;

  static const _paidStatuses = {'paid', 'fully_paid', 'settled'};

  /// The buyer has paid: a "paid" payment, reservation or order status.
  /// A paid order stays open on the Orders tab until it is delivered.
  bool get isPaid =>
      v3Status == 'completed' ||
      _paidStatuses.contains(paymentStatus ?? '') ||
      _paidStatuses.contains(reservationStatus) ||
      _paidStatuses.contains(orderStatus ?? '');

  /// A copy whose items read [name] where they say [typeName]. Orders name
  /// a typed crop by its catch-all type ("Other"); the farmer's listing
  /// knows the real name ("Dragon fruit").
  FarmerOrderModel withCropName(String typeName, String name) {
    final type = typeName.trim().toLowerCase();
    return _copy(
      items: List.unmodifiable([
        for (final item in items)
          item.cropName?.trim().toLowerCase() == type
              ? FarmerOrderItem(
                  cropName: name,
                  listingId: item.listingId,
                  quantityKg: item.quantityKg,
                  pricePerKg: item.pricePerKg,
                  subtotal: item.subtotal,
                )
              : item,
      ]),
    );
  }

  /// A copy that shows [name] as the buyer. Old orders send only the
  /// buyer's id; the name comes from the farmer's chats.
  FarmerOrderModel withBuyerName(String name) => _copy(buyerName: name);

  FarmerOrderModel _copy({List<FarmerOrderItem>? items, String? buyerName}) {
    return FarmerOrderModel(
      orderId: orderId,
      items: items ?? this.items,
      cropId: cropId,
      farmName: farmName,
      buyerId: buyerId,
      buyerName: buyerName ?? this.buyerName,
      businessName: businessName,
      quantityKg: quantityKg,
      totalPayment: totalPayment,
      reservationStatus: reservationStatus,
      deliveryStatus: deliveryStatus,
      orderStatus: orderStatus,
      paymentStatus: paymentStatus,
      deliveryDateRaw: deliveryDateRaw,
      deliveryDate: deliveryDate,
      createdAt: createdAt,
      version: version,
      fulfilment: fulfilment,
      pickupDateRaw: pickupDateRaw,
      agreedPricePerKg: agreedPricePerKg,
      listingPricePerKg: listingPricePerKg,
      produceTotal: produceTotal,
      deliveryFee: deliveryFee,
      distanceKm: distanceKm,
      isPreorder: isPreorder,
      declineReason: declineReason,
      listingTitle: listingTitle,
      hasArrivalPhoto: hasArrivalPhoto,
      payBy: payBy,
      moverName: moverName,
      moverUserId: moverUserId,
      buyerStrikes: buyerStrikes,
      buyerCompletedOrders: buyerCompletedOrders,
      buyerRating: buyerRating,
      moverRating: moverRating,
      freshness: freshness,
      eta: eta,
      openToSharedPickup: openToSharedPickup,
      poolingFarms: poolingFarms,
      poolingKg: poolingKg,
      history: history,
      actions: actions,
    );
  }

  /// The day this order counts on in the monthly sales report: its delivery
  /// date, else when it was placed. Null when the server sent neither.
  DateTime? get salesDate => deliveryDate ?? createdAt;

  static String _humanise(String raw) {
    final words = raw.split('_').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return raw;
    final text = words.join(' ');
    return text[0].toUpperCase() + text.substring(1);
  }

  /// e.g. "Reserved", or "Status not set" when the server sent none.
  String get statusLabel {
    // Delivered per delivery_status while the reservation still says e.g. "reserved".
    if (statusGroup == OrderStatusGroup.delivered && !_deliveredStatuses.contains(reservationStatus)) {
      return 'Delivered';
    }
    // Cancelled per order_status while the reservation still says e.g. "reserved".
    if (statusGroup == OrderStatusGroup.cancelled && !_cancelledStatuses.contains(reservationStatus)) {
      return 'Cancelled';
    }
    return reservationStatus.isEmpty ? 'Status not set' : _humanise(reservationStatus);
  }

  String get deliveryStatusLabel {
    if (isV3) {
      switch (fulfilment) {
        case 'buyer_pickup':
          return 'Buyer picks up at the farm';
        case 'farmer_delivers':
          return 'You deliver';
        case 'mover':
          return moverName != null ? 'Mover: $moverName' : 'A Mover will deliver';
      }
    }
    final d = deliveryStatus;
    if (d == null || d.isEmpty) return 'Delivery not set';
    switch (d) {
      case 'not_assigned':
        return 'No delivery scheduled yet';
      case 'awaiting_trip':
        return 'Awaiting trip';
      case 'planned':
        return 'Trip planned';
      case 'in_transit':
        return 'In transit';
      case 'completed':
      case 'delivered':
        return 'Delivered';
      default:
        return _humanise(d);
    }
  }

  /// Never throws: anything unreadable is left null.
  factory FarmerOrderModel.fromJson(Map<String, dynamic> json) {
    final items = <FarmerOrderItem>[];
    final rawItems = json['items'] ?? json['order_items'] ?? json['lines'];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is! Map) continue;
        try {
          final item = FarmerOrderItem.fromJson(Map<String, dynamic>.from(e));
          if (item.hasContent) items.add(item);
        } catch (_) {}
      }
    }
    // Single-crop orders may put the crop and quantity on the order itself.
    FarmerOrderItem? top;
    try {
      final t = FarmerOrderItem.fromJson(json);
      if (t.hasContent) top = t;
    } catch (_) {}
    if (items.isEmpty && top != null) {
      items.add(FarmerOrderItem(
        cropName: top.cropName,
        listingId: top.listingId,
        quantityKg: top.quantityKg,
        pricePerKg: top.pricePerKg,
      ));
    } else if (top?.cropName != null && items.every((i) => i.cropName == null)) {
      // Live items only carry calendar_id, quantity_kg and price_per_kg; the
      // order's one crop is named on the order itself (`crop_name`).
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        items[i] = FarmerOrderItem(
          cropName: top!.cropName,
          listingId: item.listingId,
          quantityKg: item.quantityKg,
          pricePerKg: item.pricePerKg,
          subtotal: item.subtotal,
        );
      }
    }

    String? buyerId;
    String? buyerName;
    String? businessName;
    try {
      buyerId = _idStr(json['buyer_id']) ?? _idStr(json['business_id']);
      buyerName = _str(json['buyer_name']);
      businessName = _str(json['business_name']);
      final buyer = json['buyer'] ?? json['business'];
      if (buyer is Map) {
        buyerId ??= _idStr(buyer['user_id']) ?? _idStr(buyer['id']) ?? _idStr(buyer['business_id']);
        final first = _str(buyer['first_name']);
        final last = _str(buyer['last_name']);
        final joined = [?first, ?last].join(' ').trim();
        buyerName ??= _firstStr(buyer, const ['name', 'full_name', 'contact_name']) ??
            (joined.isEmpty ? null : joined) ??
            _str(buyer['username']);
        businessName ??= _str(buyer['business_name']);
      } else if (buyer is num) {
        buyerId ??= _idStr(buyer);
      } else {
        final s = _str(buyer);
        if (s != null && int.tryParse(s) != null) {
          buyerId ??= s;
        } else if (s != null) {
          buyerName ??= s;
        }
      }
    } catch (_) {}

    double? quantity;
    double? total;
    try {
      quantity = _firstNum(json, const ['quantity_kg', 'quantity', 'total_quantity_kg']);
      if (quantity == null && items.isNotEmpty && items.every((i) => i.quantityKg != null)) {
        quantity = items.fold<double>(0, (sum, i) => sum + i.quantityKg!);
      }

      total = _firstNum(json, const ['total_price', 'total_amount', 'total_payment', 'total', 'price']);
      if (total == null && items.isNotEmpty && items.every((i) => i.lineTotal != null)) {
        total = items.fold<double>(0, (sum, i) => sum + i.lineTotal!);
      }
      if (total == null && quantity != null) {
        final ppk = _toDouble(json['price_per_kg']);
        if (ppk != null) total = quantity * ppk;
      }
    } catch (_) {}

    String? farmName;
    try {
      farmName = _str(json['farm_name']);
      final farm = json['farm'];
      if (farmName == null && farm is Map) {
        farmName = _firstStr(farm, const ['farm_name', 'name']);
      } else if (farmName == null && farm is String && int.tryParse(farm.trim()) == null) {
        farmName = _str(farm);
      }
    } catch (_) {}

    String status = '';
    String? delivery;
    String? orderStatus;
    String? payment;
    try {
      status = _normalise(_str(json['reservation_status']) ?? _str(json['status']) ?? '');
      final d = _str(json['delivery_status']) ?? _str(json['trip_status']);
      delivery = d == null ? null : _normalise(d);
      // A number here is an internal status id with no meaning for the app.
      final o = _str(json['order_status']);
      if (o != null && num.tryParse(o) == null) orderStatus = _normalise(o);
      final p = _str(json['payment_status']);
      if (p != null) {
        payment = _normalise(p);
      } else if (_str(json['is_paid'])?.toLowerCase() == 'true') {
        payment = 'paid';
      }
    } catch (_) {}

    final isV3 = _toDouble(json['version']) == 3;
    final pickupRaw = _str(json['pickup_date']);
    // A v3 Order's day is its Pickup Date.
    final deliveryRaw = _str(json['delivery_date']) ?? (isV3 ? pickupRaw : null);
    final mover = json['mover'];
    final record = json['buyer_record'];
    int? recordInt(String key) => record is Map ? _toDouble(record[key])?.toInt() : null;

    return FarmerOrderModel(
      orderId: _idStr(json['order_id']) ?? _idStr(json['reservation_id']) ?? _idStr(json['id']) ?? '',
      items: List.unmodifiable(items),
      cropId: _idStr(json['crop_id']) ?? _ref(json['crop']).id,
      farmName: farmName,
      buyerId: buyerId,
      buyerName: buyerName,
      businessName: businessName,
      quantityKg: quantity,
      totalPayment: total,
      reservationStatus: status,
      deliveryStatus: delivery,
      orderStatus: orderStatus,
      paymentStatus: payment,
      deliveryDateRaw: deliveryRaw,
      deliveryDate: _date(deliveryRaw),
      createdAt: _date(
        json['created_at'] ?? json['proposed_at'] ?? json['reserved_at'] ?? json['ordered_at'] ?? json['date'],
      ),
      version: isV3 ? 3 : 1,
      fulfilment: isV3 ? _str(json['fulfilment']) : null,
      pickupDateRaw: pickupRaw,
      agreedPricePerKg: isV3 ? _toDouble(json['agreed_price_per_kg']) : null,
      listingPricePerKg: isV3 ? _toDouble(json['listing_price_per_kg']) : null,
      produceTotal: isV3 ? _toDouble(json['produce_total']) : null,
      deliveryFee: isV3 ? _toDouble(json['delivery_fee']) : null,
      distanceKm: isV3 ? _toDouble(json['distance_km']) : null,
      isPreorder: json['is_preorder'] == true,
      declineReason: _str(json['decline_reason']),
      listingTitle: _str(json['listing_title']),
      hasArrivalPhoto: json['has_arrival_photo'] == true,
      history: OrderHistoryStep.listFrom(json['history']),
      actions: isV3 ? OrderActions.tryParse(json['actions']) : null,
      payBy: _date(json['pay_by']),
      moverName: mover is Map ? _str(mover['name']) : null,
      moverUserId: mover is Map ? _idStr(mover['user_id']) : null,
      buyerStrikes: recordInt('strikes'),
      buyerCompletedOrders: recordInt('completed_orders'),
      buyerRating: RatingSummary.tryParse(json['buyer_rating']),
      moverRating: mover is Map ? RatingSummary.tryParse(mover['rating']) : null,
      freshness: Freshness.tryParse(json['freshness']),
      eta: ServerEta.tryParse(json['eta']),
      openToSharedPickup: json['open_to_shared_pickup'] == true,
      poolingFarms: json['pooling'] is Map ? _toDouble((json['pooling'] as Map)['nearby_farms'])?.toInt() : null,
      poolingKg: json['pooling'] is Map ? _toDouble((json['pooling'] as Map)['total_kg']) : null,
    );
  }
}
