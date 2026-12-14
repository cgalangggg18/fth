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
  });

  static const Set<String> _cancellableStatuses = {
    'reserved',
    'pending',
    'pending_confirmation',
    'awaiting_confirmation',
  };

  /// Only orders still reserved/pending, with a numeric id and no delivery
  /// trip assigned, can be cancelled from the app.
  bool get canCancel =>
      id != null && _cancellableStatuses.contains(status) && (tripId == null || tripId!.isEmpty);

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
    final double? pricePerKg = _asDouble(json['price_per_kg']) ??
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
    double? total = _asDouble(_pick(json, const ['total_price', 'total_amount', 'total_payment', 'price']));
    if (total == null && quantity != null && pricePerKg != null) total = quantity * pricePerKg;

    final statusText = _asText(_pick(json, const ['reservation_status', 'status']));
    final status = statusText == null ? 'unknown' : statusText.toLowerCase().replaceAll(' ', '_');

    final delivery = _asMap(json['delivery']);
    final deliveryStatus = _asText(_pick(json, const ['delivery_status', 'trip_status'])) ?? _asText(delivery?['status']);

    final deliveryDateText = _asText(_pick(json, const ['delivery_date', 'scheduled_delivery_date'])) ??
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

    final createdText = _asText(_pick(json, const ['created_at', 'reserved_at', 'ordered_at', 'date']));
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
