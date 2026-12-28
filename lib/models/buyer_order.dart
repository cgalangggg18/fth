import 'freshness.dart';
import '../services/ratings_service.dart' show RatingSummary;
import 'order_action.dart';
import 'order_history.dart';
// Bulk buyer order models, parsed defensively: the business order JSON has
// not been verified against the live server yet, so every field is optional
// and nothing is invented when a field is missing.

int? _asInt(dynamic v) {
  if (v is int) return v;
  if (v is num && v == v.roundToDouble()) return v.toInt();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

double? _asDouble(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim().replaceAll(',', ''));
  return null;
}

String? _asText(dynamic v) {
  if (v == null || v is Map || v is List) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

Map<String, dynamic>? _asMap(dynamic v) => v is Map<String, dynamic> ? v : null;

/// First non-null value of [keys] in [json].
dynamic _pick(Map<String, dynamic>? json, List<String> keys) {
  if (json == null) return null;
  for (final key in keys) {
    final v = json[key];
    if (v != null) return v;
  }
  return null;
}

/// Name out of a person/company value that may be a string or a map.
String? _nameOf(dynamic v) {
  final map = _asMap(v);
  if (map == null) {
    final s = _asText(v);
    // A bare number is an id, not a name.
    return (s != null && int.tryParse(s) == null) ? s : null;
  }
  final direct = _asText(_pick(map, const ['name', 'full_name', 'company_name', 'business_name', 'farm_name']));
  if (direct != null) return direct;
  final first = _asText(map['first_name']) ?? '';
  final last = _asText(map['last_name']) ?? '';
  final joined = '$first $last'.trim();
  return joined.isNotEmpty ? joined : _asText(map['username']);
}

class BuyerOrder {
  /// Numeric order id used for the cancel route, when the server sent one.
  final int? id;

  /// Human-readable order reference for display.
  final String displayCode;

  final int? listingId;

  /// Crop / listing title, null when the server sent none.
  final String? title;
  final double? quantityKg;
  final double? pricePerKg;

  /// Order total from the server (or quantity x price per kg when both are
  /// present); null when unknown.
  final double? total;

  /// Reservation / order status in lower case, 'unknown' when missing.
  final String status;
  final String? deliveryStatus;
  final String? deliveryDateText;
  final DateTime? deliveryDate;
  final String? deliveryCompany;

  /// The delivery company the buyer chose. The live order list sends only
  /// this id (`delivery_company_id`), not the name.
  final int? deliveryCompanyId;
  final String? farmerName;
  final String? farmName;
  final DateTime? createdAt;
  final String? tripId;

  /// Crop calendar the order's stock came from. The live order list sends
  /// it inside `items` instead of a listing id; listings carry the same
  /// `calendar_id`, so it links an order back to its listing.
  final int? calendarId;

  /// The crop type ("Onion") when the server sent `crop_name`.
  final String? cropTypeName;

  /// The farmer's own listing title ("White") when the server sent it.
  final String? listingTitle;

  /// Id of the farmer who sold the order, when the server sent it.
  final String? farmerId;

  /// The original JSON, for debugging unverified formats.
  final Map<String, dynamic> raw;

  // --- v3 Orders (/api/businesses/v3/orders/) ---------------------------------
  // The buyer proposes at an Agreed Price; the farmer accepts (with a Pickup
  // Date) or declines; the buyer pays on receipt. Old orders leave these
  // empty and [version] is 1.

  final int version;

  /// Who carries it: `mover`, `farmer_delivers` or `buyer_pickup`.
  final String? fulfilment;

  /// The harvest's Freshness and the server's ETA (v3; estimates).
  final Freshness? freshness;
  final ServerEta? eta;

  /// The Mover's rating summary (`mover.rating`), information only.
  final RatingSummary? moverRating;
  final double? listingPricePerKg;
  final double? produceTotal;
  final double? deliveryFee;
  final double? distanceKm;

  /// "© OpenStreetMap contributors": shown next to [distanceKm].
  final String? routeAttribution;
  final bool isPreorder;
  final String? declineReason;

  /// For an Accepted Order: from this moment, withdrawing gives a Violation.
  final DateTime? withdrawFreeUntil;

  /// While the buyer is asked to pay: the 24-hour deadline.
  final DateTime? payBy;
  final DateTime? paymentRequestedAt;
  final bool hasArrivalPhoto;

  /// When the produce left the farm, and when it reached the buyer (the
  /// arrival photo's time): for the proof of delivery.
  final DateTime? pickedUpAt;
  final DateTime? arrivedAt;

  /// The Mover holding the delivery (name and user id, for chat).
  final String? moverName;
  final String? moverUserId;

  /// No Mover chose the delivery: the buyer may cancel or switch to pickup
  /// until [unchosenChoiceUntil].
  final bool unchosenChoiceOpen;
  final DateTime? unchosenChoiceUntil;

  /// The current Payment's status (`pending`, `succeeded`, …) and checkout
  /// page, when there is one.
  final String? paymentStatus;
  final String? checkoutUrl;
  final String? problemKind;

  /// Staff settled the reported problem: [total] is what is owed now.
  final DateTime? problemSettledAt;

  /// The 24 hours to pay ran out (a Violation was recorded); paying still works.
  final DateTime? paymentOverdueAt;

  /// Every status change, oldest first (v3 only).
  final List<OrderHistoryStep> history;

  /// What the buyer may do now, as the server says; null on old orders.
  final OrderActions? actions;

  const BuyerOrder({
    required this.id,
    required this.displayCode,
    required this.status,
    required this.raw,
    this.listingId,
    this.title,
    this.quantityKg,
    this.pricePerKg,
    this.total,
    this.deliveryStatus,
    this.deliveryDateText,
    this.deliveryDate,
    this.deliveryCompany,
    this.deliveryCompanyId,
    this.farmerName,
    this.farmName,
    this.createdAt,
    this.tripId,
    this.calendarId,
    this.cropTypeName,
    this.listingTitle,
    this.farmerId,
    this.version = 1,
    this.fulfilment,
    this.freshness,
    this.eta,
    this.moverRating,
    this.listingPricePerKg,
    this.produceTotal,
    this.deliveryFee,
    this.distanceKm,
    this.routeAttribution,
    this.isPreorder = false,
    this.declineReason,
    this.withdrawFreeUntil,
    this.payBy,
    this.paymentRequestedAt,
    this.hasArrivalPhoto = false,
    this.pickedUpAt,
    this.arrivedAt,
    this.moverName,
    this.moverUserId,
    this.unchosenChoiceOpen = false,
    this.unchosenChoiceUntil,
    this.paymentStatus,
    this.checkoutUrl,
    this.problemKind,
    this.problemSettledAt,
    this.paymentOverdueAt,
    this.history = const [],
    this.actions,
  });

  /// A reported problem is waiting for Staff (paying is paused).
  bool get problemWaiting => problemKind != null && problemSettledAt == null;

  /// The GCash payment went through; the order turns Completed once the
  /// gateway's confirmation is processed.
  bool get paymentSucceeded => paymentStatus == 'succeeded';

  bool get isV3 => version == 3;

  /// Withdrawing a v3 Order is allowed while it is Proposed or Accepted
  /// (the server's `actions` decide when it sent them).
  bool get canWithdraw =>
      isV3 && id != null && (actions?.can('withdraw') ?? (status == 'proposed' || status == 'accepted'));

  /// Withdrawing now records a Violation (Accepted, less than 24 hours before
  /// the start of the Pickup Date).
  bool withdrawGivesStrike({DateTime? now}) {
    final until = withdrawFreeUntil;
    return status == 'accepted' && until != null && !(now ?? DateTime.now()).isBefore(until);
  }

  static const Set<String> _cancellableStatuses = {
    'reserved',
    'pending',
    'pending_confirmation',
    'awaiting_confirmation',
  };

  /// Only orders still reserved/pending, with a numeric id and no delivery
  /// trip assigned, can be cancelled from the app.
  bool get canCancel =>
      !isV3 && id != null && _cancellableStatuses.contains(status) && (tripId == null || tripId!.isEmpty);

  /// "in_transit" -> "In transit".
  static String humanize(String value) {
    final s = value.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    if (s.isEmpty) return value;
    return s[0].toUpperCase() + s.substring(1).toLowerCase();
  }

  String get statusLabel => status == 'unknown' ? 'Status unknown' : humanize(status);

  factory BuyerOrder.fromJson(Map<String, dynamic> json) {
    final listing = _asMap(json['listing']);
    final crop = _asMap(json['crop']) ?? _asMap(listing?['crop']);

    final rawId = json['id'];
    final int? id = rawId is int ? rawId : (_asInt(json['order_id']) ?? _asInt(rawId));

    final String? code = _asText(_pick(json, const ['order_code', 'order_number', 'reference', 'reference_number', 'code'])) ??
        (_asInt(json['order_id']) == null ? _asText(json['order_id']) : null);
    final String displayCode = code != null
        ? (code.startsWith('#') ? code : (RegExp(r'^\d+$').hasMatch(code) ? '#$code' : code))
        : (id != null ? '#$id' : 'Order');

    final int? listingId = _asInt(json['listing_id']) ??
        _asInt(json['listing']) ??
        _asInt(_pick(listing, const ['listing_id', 'id']));

    final String? title = _asText(_pick(json, const ['listing_title', 'crop_name', 'title'])) ??
        _asText(_pick(listing, const ['title', 'crop_name'])) ??
        _asText(_pick(crop, const ['crop_name', 'name']));

    // The live order list puts quantity, price and calendar in "items" (one
    // item per order). Keys at the top level win when they are present.
    final items = json['items'];
    final Map<String, dynamic>? item = (items is List && items.length == 1) ? _asMap(items.first) : null;

    final double? quantity = _asDouble(_pick(json, const ['quantity_kg', 'quantity'])) ??
        _asDouble(_pick(item, const ['quantity_kg', 'quantity_ordered_kg', 'quantity']));
    final double? pricePerKg = _asDouble(json['agreed_price_per_kg']) ??
        _asDouble(json['price_per_kg']) ??
        _asDouble(json['unit_price']) ??
        _asDouble(listing?['price_per_kg']) ??
        _asDouble(_pick(item, const ['price_per_kg', 'price_at_purchase']));

    final int? calendarId =
        _asInt(json['calendar_id']) ?? _asInt(item?['calendar_id']) ?? _asInt(listing?['calendar_id']);
    final String? cropTypeName = _asText(json['crop_name']) ??
        _asText(listing?['crop_name']) ??
        _asText(_pick(crop, const ['crop_name', 'name']));
    final String? listingTitle = _asText(json['listing_title']) ?? _asText(_pick(listing, const ['listing_title', 'title']));
    final farmerMap = _asMap(json['farmer']) ?? _asMap(listing?['farmer']);
    final String? farmerId = _asText(json['farmer_id']) ??
        _asText(_pick(farmerMap, const ['farmer_id', 'user_id', 'id'])) ??
        _asText(listing?['farmer_id']);
    double? total = _asDouble(_pick(json, const ['total_price', 'total_amount', 'total_payment', 'total', 'price']));
    if (total == null && quantity != null && pricePerKg != null) total = quantity * pricePerKg;

    final statusText = _asText(_pick(json, const ['reservation_status', 'status']));
    final status = statusText == null ? 'unknown' : statusText.toLowerCase().replaceAll(' ', '_');

    final delivery = _asMap(json['delivery']);
    final deliveryStatus = _asText(_pick(json, const ['delivery_status', 'trip_status'])) ?? _asText(delivery?['status']);

    // A v3 Order's day is its Pickup Date (set by the farmer on accepting).
    final deliveryDateText = _asText(_pick(json, const ['delivery_date', 'scheduled_delivery_date', 'pickup_date'])) ??
        _asText(delivery?['delivery_date']);
    final deliveryDate = deliveryDateText == null ? null : DateTime.tryParse(deliveryDateText);

    final deliveryCompany = _asText(json['delivery_company_name']) ??
        _nameOf(json['delivery_company']) ??
        _nameOf(delivery?['company']);
    final companyMap = _asMap(json['delivery_company']) ?? _asMap(delivery?['company']);
    final int? deliveryCompanyId = _asInt(json['delivery_company_id']) ??
        _asInt(json['delivery_company']) ??
        _asInt(_pick(companyMap, const ['company_id', 'delivery_company_id', 'id']));

    final farmerName = _asText(json['farmer_name']) ??
        _nameOf(json['farmer']) ??
        _asText(listing?['farmer_name']) ??
        _nameOf(listing?['farmer']);
    final farmName = _asText(json['farm_name']) ??
        _nameOf(json['farm']) ??
        _asText(listing?['farm_name']) ??
        _nameOf(listing?['farm']);

    final createdText = _asText(_pick(json, const ['created_at', 'proposed_at', 'reserved_at', 'ordered_at', 'date']));
    final isV3 = _asInt(json['version']) == 3;
    final mover = _asMap(json['mover']);
    final payment = _asMap(json['payment']);
    final actions = isV3 ? OrderActions.tryParse(json['actions']) : null;
    DateTime? when(String key) => _asText(json[key]) == null ? null : DateTime.tryParse(_asText(json[key])!)?.toLocal();
    final trip = json['trip'];
    final tripId = _asText(json['trip_id']) ??
        _asText(json['delivery_trip_id']) ??
        (trip is Map<String, dynamic> ? _asText(trip['trip_id'] ?? trip['id']) : _asText(trip));

    return BuyerOrder(
      id: id,
      displayCode: displayCode,
      listingId: listingId,
      title: title,
      quantityKg: quantity,
      pricePerKg: pricePerKg,
      total: total,
      status: status,
      deliveryStatus: deliveryStatus,
      deliveryDateText: deliveryDateText,
      deliveryDate: deliveryDate,
      deliveryCompany: deliveryCompany,
      deliveryCompanyId: deliveryCompanyId,
      farmerName: farmerName,
      farmName: farmName,
      createdAt: createdText == null ? null : DateTime.tryParse(createdText)?.toLocal(),
      tripId: tripId,
      calendarId: calendarId,
      cropTypeName: cropTypeName,
      listingTitle: listingTitle,
      farmerId: farmerId,
      raw: json,
      version: isV3 ? 3 : 1,
      fulfilment: isV3 ? _asText(json['fulfilment']) : null,
      freshness: isV3 ? Freshness.tryParse(json['freshness']) : null,
      eta: isV3 ? ServerEta.tryParse(json['eta']) : null,
      moverRating: isV3 && json['mover'] is Map ? RatingSummary.tryParse((json['mover'] as Map)['rating']) : null,
      listingPricePerKg: isV3 ? _asDouble(json['listing_price_per_kg']) : null,
      produceTotal: isV3 ? _asDouble(json['produce_total']) : null,
      deliveryFee: isV3 ? _asDouble(json['delivery_fee']) : null,
      distanceKm: isV3 ? _asDouble(json['distance_km']) : null,
      routeAttribution: _asText(json['route_attribution']),
      isPreorder: json['is_preorder'] == true,
      declineReason: _asText(json['decline_reason']),
      withdrawFreeUntil: actions?['withdraw']?.deadlineAt ?? when('withdraw_free_until'),
      payBy: actions?['pay']?.deadlineAt ?? when('pay_by'),
      paymentRequestedAt: when('payment_requested_at'),
      hasArrivalPhoto: json['has_arrival_photo'] == true,
      pickedUpAt: when('picked_up_at'),
      arrivedAt: when('arrived_at'),
      moverName: _asText(mover?['name']),
      moverUserId: _asText(mover?['user_id']),
      unchosenChoiceOpen: actions?.can('unchosen_choice') ?? (json['unchosen_choice_open'] == true),
      unchosenChoiceUntil: actions?['unchosen_choice']?.deadlineAt ?? when('unchosen_choice_until'),
      paymentStatus: _asText(payment?['status']),
      checkoutUrl: _asText(payment?['checkout_url']),
      problemKind: _asText(json['problem_kind']),
      problemSettledAt: when('problem_settled_at'),
      paymentOverdueAt: when('payment_overdue_at'),
      history: OrderHistoryStep.listFrom(json['history']),
      actions: actions,
    );
  }
}

/// A delivery company the buyer may request for an order.
class BuyerDeliveryCompany {
  final int id;
  final String name;
  final String? contactNumber;
  final String? estimatedDays;

  const BuyerDeliveryCompany({
    required this.id,
    required this.name,
    this.contactNumber,
    this.estimatedDays,
  });

  /// Null when the entry has no usable id or name (never invented).
  static BuyerDeliveryCompany? tryParse(dynamic json) {
    final map = _asMap(json);
    if (map == null) return null;
    final id = _asInt(_pick(map, const ['id', 'delivery_company_id', 'company_id', 'logistics_id']));
    final name = _asText(_pick(map, const ['name', 'company_name', 'business_name', 'display_name']));
    if (id == null || name == null) return null;
    return BuyerDeliveryCompany(
      id: id,
      name: name,
      contactNumber: _asText(_pick(map, const ['contact_number', 'phone', 'phone_number'])),
      estimatedDays: _asText(_pick(map, const ['estimated_delivery_days', 'estimated_days'])),
    );
  }
}
