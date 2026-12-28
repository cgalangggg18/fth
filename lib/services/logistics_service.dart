import 'dart:async';
import '../models/freshness.dart';
import 'ratings_service.dart' show RatingSummary;
import '../models/account_strike.dart';
import '../models/order_action.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'auth_service.dart';
import 'dart:io';
import '../utils/photo_privacy.dart';
import 'buyer_order_service.dart' show BuyerOrderService;

// The logistics company's work, from the backend's /api/movers/ routes (a
// logistics company is a "Mover" on the server):
//
//   v3 (Orders proposed by buyers and accepted by farmers):
//   GET    open-deliveries/                 deliveries nobody chose yet
//   POST   open-deliveries/<id>/choose/     take one (it is then ours)
//   GET    v3/deliveries/                   our chosen deliveries
//   POST   v3/trips/                        {driver_id, vehicle_id, order_ids, eta?}
//   POST   v3/deliveries/<id>/picked-up/    left the farm (must be on a trip)
//   POST   v3/deliveries/<id>/photo-slot/ + arrived/   reached the buyer (photo)
//   POST   v3/deliveries/<id>/release/      give it back (before pickup)
//   A v3 trip moves by itself: in transit at the first pickup, completed
//   when every delivery on it has arrived.
//
//   Old orders (buyers chose a company):
//   GET    deliveries/, POST trips/ (now needs driver_id), PATCH trips/<id>/
//
//   Both: GET trips/, vehicles/ and drivers/ (add, change, remove).

double? _asDouble(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

int? _asInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

String? _asText(dynamic v) {
  if (v == null || v is Map || v is List) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

/// A pickup or drop-off address.
class LogisticsAddress {
  final String? street;
  final String? barangay;
  final String? city;
  final String? province;
  final String? postalCode;

  /// The map pin, "lat,lng" (only on chosen Deliveries).
  final String? gps;

  const LogisticsAddress({this.street, this.barangay, this.city, this.province, this.postalCode, this.gps});

  /// "Brgy. Calulut, San Fernando": short enough for a route stop.
  String get shortPlace => [if (barangay != null) 'Brgy. $barangay', ?city].join(', ');

  static LogisticsAddress? tryParse(dynamic json) {
    if (json is! Map) return null;
    final address = LogisticsAddress(
      street: _asText(json['street_address']),
      barangay: _asText(json['barangay']),
      city: _asText(json['municipality_city']),
      province: _asText(json['province']),
      postalCode: _asText(json['postal_code']),
      gps: _asText(json['gps_coordinates']),
    );
    return address.oneLine.isEmpty ? null : address;
  }

  /// "12 Rizal St., Brgy. San Jose, Arayat, Pampanga 2012".
  String get oneLine {
    final parts = [
      ?street,
      if (barangay != null) 'Brgy. $barangay',
      ?city,
      if (province != null) postalCode == null ? province! : '$province $postalCode',
    ];
    return parts.join(', ');
  }
}

/// One buyer order this company was asked to deliver.
class LogisticsDelivery {
  final int orderId;
  final int? tripId;
  final DateTime? deliveryDate;

  /// "reserved" (waiting) or "delivered".
  final String status;
  final String? buyerId;
  final String? farmerId;
  final LogisticsAddress? pickup;
  final LogisticsAddress? destination;
  final double? quantityKg;

  // --- v3 Deliveries (chosen by this company) ---------------------------------

  /// A v3 Delivery this company chose (else an old, assigned order).
  final bool isV3;
  final String? cropName;
  final double? deliveryFee;
  final double? distanceKm;

  /// The harvest's Freshness and the server's ETA (estimates).
  final Freshness? freshness;
  final ServerEta? eta;

  /// What the company may do with it now, as the server says; null on old
  /// orders.
  final OrderActions? actions;

  const LogisticsDelivery({
    required this.orderId,
    required this.status,
    this.tripId,
    this.deliveryDate,
    this.buyerId,
    this.farmerId,
    this.pickup,
    this.destination,
    this.quantityKg,
    this.isV3 = false,
    this.cropName,
    this.deliveryFee,
    this.distanceKm,
    this.freshness,
    this.eta,
    this.actions,
  });

  /// Delivered: an old order marked delivered, or a v3 Delivery that arrived
  /// (the buyer is then asked to pay).
  bool get isDelivered => status == 'delivered' || status == 'arrived';

  /// Waiting to be put on a trip.
  bool get isWaiting => !isDelivered && tripId == null && status != 'picked_up';

  /// v3: on a trip, not picked up yet.
  bool get canMarkPickedUp => isV3 && (actions?.can('picked_up') ?? (status == 'accepted' && tripId != null));

  /// v3: picked up, not arrived yet.
  bool get canMarkArrived => isV3 && (actions?.can('arrived') ?? status == 'picked_up');

  /// v3: can still be given back (not picked up).
  bool get canRelease => isV3 && (actions?.can('give_back') ?? status == 'accepted');

  /// v3: until when giving it back is free, as the server says.
  DateTime? get giveBackFreeUntil => actions?['give_back']?.deadlineAt;

  /// v3: giving it back now records a Violation: less than 24 hours before the
  /// start of its pickup date, i.e. from midnight (Philippine time) at the
  /// start of the day before.
  bool releaseGivesStrike({DateTime? now}) {
    final until = giveBackFreeUntil;
    if (until != null) return !(now ?? DateTime.now()).isBefore(until);
    final day = deliveryDate;
    if (day == null) return false;
    final cutoff = DateTime.utc(day.year, day.month, day.day - 1).subtract(const Duration(hours: 8));
    return !(now ?? DateTime.now()).toUtc().isBefore(cutoff);
  }

  static LogisticsDelivery? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _asInt(json['order_id']);
    if (id == null) return null;
    // A chosen v3 Delivery has delivery_id and an Order status; an old
    // order has reservation_status.
    final v3 = json.containsKey('delivery_id') || json.containsKey('chosen_at');
    final date = _asText(json['delivery_date']) ?? _asText(json['pickup_date']);
    return LogisticsDelivery(
      orderId: id,
      tripId: _asInt(json['trip_id']),
      deliveryDate: date == null ? null : DateTime.tryParse(date),
      status: (_asText(v3 ? json['status'] : json['reservation_status']) ?? (v3 ? 'accepted' : 'reserved')).toLowerCase(),
      buyerId: _asText(json['buyer_id']),
      farmerId: _asText(json['farmer_id']),
      pickup: LogisticsAddress.tryParse(json['pickup_address']),
      destination: LogisticsAddress.tryParse(json['destination_address'] ?? json['dropoff_address']),
      quantityKg: _asDouble(json['quantity_kg'] ?? json['weight_kg']),
      isV3: v3,
      cropName: _asText(json['crop_name']),
      deliveryFee: _asDouble(json['delivery_fee']),
      distanceKm: _asDouble(json['distance_km']),
      freshness: Freshness.tryParse(json['freshness']),
      eta: ServerEta.tryParse(json['eta']),
      actions: v3 ? OrderActions.tryParse(json['actions']) : null,
    );
  }
}

/// One of the company's Vehicles a load fits (`fits_vehicles`, capstone
/// ticket 34): the snuggest fit comes first.
class VehicleFit {
  final int vehicleId;
  final String name;
  final String? plateNumber;
  final double capacityKg;
  final double loadKg;

  const VehicleFit({required this.vehicleId, required this.name, required this.capacityKg, required this.loadKg, this.plateNumber});

  static VehicleFit? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _asInt(json['vehicle_id']);
    final cap = _asDouble(json['max_weight_capacity_kg']);
    if (id == null || cap == null) return null;
    return VehicleFit(
      vehicleId: id,
      name: _asText(json['name']) ?? _asText(json['plate_number']) ?? 'Vehicle',
      plateNumber: _asText(json['plate_number']),
      capacityKg: cap,
      loadKg: _asDouble(json['load_kg']) ?? 0,
    );
  }

  static List<VehicleFit>? listFrom(dynamic json) =>
      json is List ? json.map(VehicleFit.tryParse).whereType<VehicleFit>().toList() : null;
}

/// A Consolidation Group (capstone tickets 10 and 11): Open Deliveries to
/// the same drop-off town, picked up in one province within a few days.
/// Suggested by FTH; a Ready Load once [totalKg] reaches [thresholdKg]
/// (Staff's Weight Threshold for the destination province).
class ConsolidationGroup {
  final List<int> orderIds;
  final List<OpenDelivery> deliveries;
  final double totalKg;
  final double totalDeliveryFee;
  final DateTime? pickupFrom;
  final DateTime? pickupTo;
  final int? windowDays;
  final List<String> pickupAreas;
  final String? dropoffArea;
  final double? thresholdKg;
  final bool ready;
  final double kgToThreshold;
  final bool openToSharedPickup;
  final List<VehicleFit> fitsVehicles;

  const ConsolidationGroup({
    required this.orderIds,
    this.deliveries = const [],
    this.totalKg = 0,
    this.totalDeliveryFee = 0,
    this.pickupFrom,
    this.pickupTo,
    this.windowDays,
    this.pickupAreas = const [],
    this.dropoffArea,
    this.thresholdKg,
    this.ready = false,
    this.kgToThreshold = 0,
    this.openToSharedPickup = false,
    this.fitsVehicles = const [],
  });

  static String? _town(dynamic area) {
    if (area is! Map) return null;
    final parts = [_asText(area['municipality_city']), _asText(area['province'])].whereType<String>();
    return parts.isEmpty ? null : parts.join(', ');
  }

  static ConsolidationGroup? tryParse(dynamic json) {
    if (json is! Map) return null;
    final ids = json['order_ids'];
    final orderIds = [
      if (ids is List)
        for (final o in ids)
          if (_asInt(o) != null) _asInt(o)!,
    ];
    if (orderIds.length < 2) return null;
    final rows = json['deliveries'];
    final areas = json['pickup_areas'];
    DateTime? day(dynamic v) {
      final t = _asText(v);
      return t == null ? null : DateTime.tryParse(t);
    }

    return ConsolidationGroup(
      orderIds: orderIds,
      deliveries: rows is List ? rows.map(OpenDelivery.tryParse).whereType<OpenDelivery>().toList() : const [],
      totalKg: _asDouble(json['total_kg']) ?? 0,
      totalDeliveryFee: _asDouble(json['total_delivery_fee']) ?? 0,
      pickupFrom: day(json['pickup_from']),
      pickupTo: day(json['pickup_to']),
      windowDays: _asInt(json['window_days']),
      pickupAreas: [
        if (areas is List)
          for (final a in areas)
            if (_town(a) != null) _town(a)!,
      ],
      dropoffArea: _town(json['dropoff_area']),
      thresholdKg: _asDouble(json['threshold_kg']),
      ready: json['ready'] == true,
      kgToThreshold: _asDouble(json['kg_to_threshold']) ?? 0,
      openToSharedPickup: json['open_to_shared_pickup'] == true,
      fitsVehicles: VehicleFit.listFrom(json['fits_vehicles']) ?? const [],
    );
  }
}

/// Trip status numbers the backend uses.
class TripStatus {
  TripStatus._();
  static const int planned = 1;
  static const int inTransit = 2;
  static const int completed = 3;

  static String label(int status) => switch (status) {
        planned => 'Planned',
        inTransit => 'In transit',
        completed => 'Completed',
        _ => 'Unknown',
      };
}

class LogisticsTrip {
  final int tripId;
  final int? vehicleId;
  final int status;
  final DateTime? eta;
  final double? weightUtilizationPct;

  /// In drop-off order.
  final List<int> orderIds;

  /// The Driver carrying it (null on trips made before Drivers existed).
  final int? driverId;
  final String? driverName;

  /// `v3`: it follows its Deliveries (no Start / Complete buttons).
  final String flow;

  /// Whose stop order the Trip has: `suggested` (the server's Suggested Stop
  /// Order, with [routeKm] and [routeMinutes]) or `mover` (the company's own).
  final String? stopOrderSource;
  final List<int> pickupOrderIds;
  final double? routeKm;
  final int? routeMinutes;

  const LogisticsTrip({
    required this.tripId,
    required this.status,
    required this.orderIds,
    this.vehicleId,
    this.eta,
    this.weightUtilizationPct,
    this.driverId,
    this.driverName,
    this.flow = 'v1',
    this.stopOrderSource,
    this.pickupOrderIds = const [],
    this.routeKm,
    this.routeMinutes,
  });

  bool get isV3 => flow == 'v3';

  bool get isActive => status == TripStatus.planned || status == TripStatus.inTransit;

  static LogisticsTrip? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _asInt(json['trip_id']);
    if (id == null) return null;
    final eta = _asText(json['eta']);
    final orders = json['order_ids'];
    final pickups = json['pickup_order_ids'];
    final route = json['route'];
    return LogisticsTrip(
      stopOrderSource: _asText(json['stop_order_source']),
      pickupOrderIds: [
        if (pickups is List)
          for (final o in pickups)
            if (_asInt(o) != null) _asInt(o)!,
      ],
      routeKm: route is Map ? _asDouble(route['total_km']) : null,
      routeMinutes: route is Map ? _asInt(route['total_minutes']) : null,
      tripId: id,
      vehicleId: _asInt(json['vehicle_id']),
      status: _asInt(json['trip_status']) ?? 0,
      eta: eta == null ? null : DateTime.tryParse(eta)?.toLocal(),
      weightUtilizationPct: _asDouble(json['weight_utilization_pct']),
      driverId: _asInt(json['driver_id']),
      driverName: _asText(json['driver_name']),
      flow: _asText(json['flow']) ?? 'v1',
      orderIds: [
        if (orders is List)
          for (final o in orders)
            if (_asInt(o) != null) _asInt(o)!,
      ],
    );
  }
}

class LogisticsVehicle {
  final int id;
  final String model;
  final String plateNumber;
  final double? maxWeightKg;
  final double? maxVolumeM3;
  final int? bodyType;
  final bool refrigerated;
  final bool? airConditioned;

  const LogisticsVehicle({
    required this.id,
    required this.model,
    required this.plateNumber,
    this.maxWeightKg,
    this.maxVolumeM3,
    this.bodyType,
    this.refrigerated = false,
    this.airConditioned,
  });

  static LogisticsVehicle? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _asInt(json['vehicle_id']);
    if (id == null) return null;
    final aircon = _asInt(json['is_air_conditioned']);
    return LogisticsVehicle(
      id: id,
      model: _asText(json['truck_model']) ?? 'Vehicle',
      plateNumber: _asText(json['plate_number']) ?? '—',
      maxWeightKg: _asDouble(json['max_weight_capacity_kg']),
      maxVolumeM3: _asDouble(json['max_volume_capacity_m3']),
      bodyType: _asInt(json['body_type']),
      refrigerated: _asInt(json['is_refrigerated']) == 1,
      airConditioned: aircon == null ? null : aircon == 1,
    );
  }
}

/// A Driver the company keeps on record (not an account). A Driver with a
/// Vehicle carries a trip.
class LogisticsDriver {
  final int id;
  final String fullName;
  final String phoneNumber;
  final String licenceNumber;
  final DateTime? licenceExpiry;

  const LogisticsDriver({
    required this.id,
    required this.fullName,
    required this.phoneNumber,
    required this.licenceNumber,
    this.licenceExpiry,
  });

  static LogisticsDriver? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _asInt(json['driver_id']);
    if (id == null) return null;
    final expiry = _asText(json['licence_expiry']);
    return LogisticsDriver(
      id: id,
      fullName: _asText(json['full_name']) ?? 'Driver',
      phoneNumber: _asText(json['phone_number']) ?? '',
      licenceNumber: _asText(json['licence_number']) ?? '',
      licenceExpiry: expiry == null ? null : DateTime.tryParse(expiry),
    );
  }
}

/// A v3 Delivery no company has chosen yet. Only the areas are shown until
/// it is chosen.
class OpenDelivery {
  final int orderId;
  final DateTime? pickupDate;
  final String? pickupArea;
  final String? dropoffArea;
  final String? cropName;
  final double? weightKg;
  final double? distanceKm;
  final double? deliveryFee;
  final String? routeAttribution;

  /// The buyer's record (they pay on arrival): Violations, completed orders.
  final int? buyerStrikes;
  final int? buyerCompletedOrders;

  /// Rating summaries (null below 3 revealed Ratings).
  final RatingSummary? buyerRating;
  final RatingSummary? farmerRating;

  final Freshness? freshness;
  final ServerEta? eta;

  /// This company's Vehicles it fits (null when the server didn't say).
  final List<VehicleFit>? fitsVehicles;

  /// What the company may do with it now (`choose`), as the server says.
  final OrderActions? actions;

  const OpenDelivery({
    required this.orderId,
    this.pickupDate,
    this.pickupArea,
    this.dropoffArea,
    this.cropName,
    this.weightKg,
    this.distanceKm,
    this.deliveryFee,
    this.routeAttribution,
    this.buyerStrikes,
    this.buyerCompletedOrders,
    this.buyerRating,
    this.farmerRating,
    this.freshness,
    this.eta,
    this.fitsVehicles,
    this.actions,
  });

  static String? _area(dynamic json) {
    if (json is! Map) return null;
    final parts = [
      if (_asText(json['barangay']) != null) 'Brgy. ${_asText(json['barangay'])}',
      ?_asText(json['municipality_city']),
      ?_asText(json['province']),
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }

  static OpenDelivery? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _asInt(json['order_id']);
    if (id == null) return null;
    final date = _asText(json['pickup_date']);
    final record = json['buyer_record'];
    return OpenDelivery(
      orderId: id,
      pickupDate: date == null ? null : DateTime.tryParse(date),
      pickupArea: _area(json['pickup_area']),
      dropoffArea: _area(json['dropoff_area']),
      cropName: _asText(json['crop_name']),
      weightKg: _asDouble(json['weight_kg']),
      distanceKm: _asDouble(json['distance_km']),
      deliveryFee: _asDouble(json['delivery_fee']),
      routeAttribution: _asText(json['route_attribution']),
      buyerStrikes: record is Map ? _asInt(record['strikes']) : null,
      buyerCompletedOrders: record is Map ? _asInt(record['completed_orders']) : null,
      buyerRating: RatingSummary.tryParse(json['buyer_rating']),
      farmerRating: RatingSummary.tryParse(json['farmer_rating']),
      freshness: Freshness.tryParse(json['freshness']),
      eta: ServerEta.tryParse(json['eta']),
      fitsVehicles: VehicleFit.listFrom(json['fits_vehicles']),
      actions: OrderActions.tryParse(json['actions']),
    );
  }
}

/// One Violation against the company: `late_release` (gave a delivery back less
/// than 24 hours before pickup) or `no_show`.
typedef MoverStrike = AccountStrike;

/// The answer of one request: [data] when it worked, else [message].
class LogisticsResult<T> {
  final T? data;
  final String message;

  /// The login is over (the user must log in again).
  final bool authExpired;

  /// The server couldn't be reached: the phone has no (or a weak) signal.
  final bool unreachable;

  /// Field name -> server message, for forms.
  final Map<String, String> fieldErrors;

  /// The server's short name for the error ("over_weight"), when it sent one.
  final String? code;

  const LogisticsResult.ok(this.data)
      : message = '',
        code = null,
        unreachable = false,
        authExpired = false,
        fieldErrors = const {};

  const LogisticsResult.failed(this.message, {
    this.authExpired = false,
    this.unreachable = false,
    this.fieldErrors = const {},
    this.code,
  }) : data = null;

  bool get success => message.isEmpty;
}

class LogisticsService {
  LogisticsService._();
  static final LogisticsService instance = LogisticsService._();

  static const String _base = '/api/movers';

  /// The free server can take up to a minute to wake up.
  static const Duration _timeout = Duration(seconds: 60);

  Uri _url(String path) => Uri.parse('${ApiConstants.baseUrl}$_base/$path');

  Future<LogisticsResult<dynamic>> _send(String method, String path, {Object? body, required String what}) async {
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(() {
        final url = _url(path);
        final headers = AuthService.authenticatedHeaders;
        final encoded = body == null ? null : jsonEncode(body);
        final Future<http.Response> request;
        switch (method) {
          case 'POST':
            request = http.post(url, headers: headers, body: encoded);
          case 'PATCH':
            request = http.patch(url, headers: headers, body: encoded);
          case 'PUT':
            request = http.put(url, headers: headers, body: encoded);
          case 'DELETE':
            request = http.delete(url, headers: headers);
          default:
            request = http.get(url, headers: headers);
        }
        return request.timeout(_timeout);
      });
    } on TimeoutException {
      return LogisticsResult.failed('The server took too long to $what. Please try again.', unreachable: true);
    } catch (e) {
      debugPrint('[Logistics] $method $path failed: ${e.runtimeType}');
      return LogisticsResult.failed('Couldn\'t reach the server to $what. Check your connection and try again.', unreachable: true);
    }

    debugPrint('[Logistics] $method $path -> ${response.statusCode}');
    dynamic decoded;
    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        decoded = null;
      }
    }
    final code = response.statusCode;
    if (code >= 200 && code < 300) return LogisticsResult.ok(decoded);
    // Ratings Due (capstone ticket 40): the rating screen opens by itself
    // (see RatingsDue); this is not a sign-in problem.
    if (code == 403 && decoded is Map && decoded['code'] == 'ratings_pending') {
      return const LogisticsResult.failed('Rate or skip the people on your Completed Orders first, then try again.');
    }
    if (code == 401 || code == 403) {
      return const LogisticsResult.failed('Your session has expired. Please log in again.', authExpired: true);
    }
    // The list routes answer 404 only when this user has no logistics company.
    if (code == 404 && method == 'GET') {
      return const LogisticsResult.failed('No logistics company is linked to this account yet.');
    }
    final fieldErrors = <String, String>{};
    if (decoded is Map) {
      decoded.forEach((key, value) {
        final text = value is List ? value.join(' ') : (value is String ? value : null);
        if (text != null && text.trim().isNotEmpty && key != 'detail' && key != 'code') fieldErrors[key.toString()] = text.trim();
      });
    }
    return LogisticsResult.failed(
      BuyerOrderService.serverMessage(decoded, code, fallback: 'Couldn\'t $what (HTTP $code).'),
      fieldErrors: fieldErrors,
      code: BuyerOrderService.serverCode(decoded),
    );
  }

  List<T> _list<T>(dynamic data, T? Function(dynamic) parse) {
    final rows = data is List ? data : (data is Map && data['results'] is List ? data['results'] as List : const []);
    final out = <T>[];
    for (final row in rows) {
      final item = parse(row);
      if (item != null) out.add(item);
    }
    return out;
  }

  Future<LogisticsResult<List<LogisticsDelivery>>> fetchDeliveries() async {
    final r = await _send('GET', 'deliveries/', what: 'load your deliveries');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    return LogisticsResult.ok(_list(r.data, LogisticsDelivery.tryParse));
  }

  /// The v3 Deliveries this company chose (Accepted, Picked Up, Arrived).
  Future<LogisticsResult<List<LogisticsDelivery>>> fetchChosenDeliveries() async {
    final r = await _send('GET', 'v3/deliveries/?limit=100', what: 'load your chosen deliveries');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    return LogisticsResult.ok(_list(r.data, LogisticsDelivery.tryParse));
  }

  /// v3 Deliveries no company has chosen yet, by pickup date.
  /// [query]: filters only the server can apply (straight-line km from the
  /// company address), e.g. `max_km_to_pickup=25`.
  Future<LogisticsResult<List<OpenDelivery>>> fetchOpenDeliveries({String query = ''}) async {
    final r = await _send('GET', 'open-deliveries/?limit=100${query.isEmpty ? '' : '&$query'}', what: 'load the open deliveries');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    return LogisticsResult.ok(_list(r.data, OpenDelivery.tryParse));
  }

  /// The company's saved Open Delivery filters (shared by every manager and
  /// device; `load.ready` notifications follow them). Query-parameter names.
  Future<LogisticsResult<Map<String, dynamic>>> fetchSavedFilters() async {
    final r = await _send('GET', 'open-deliveries/filters/', what: 'load your saved filters');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    return LogisticsResult.ok(r.data is Map ? Map<String, dynamic>.from(r.data as Map) : <String, dynamic>{});
  }

  /// Replaces the saved filters (`{}` clears them).
  Future<LogisticsResult<Map<String, dynamic>>> saveFilters(Map<String, Object?> filters) async {
    final r = await _send('PUT', 'open-deliveries/filters/', body: filters, what: 'save your filters');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired, fieldErrors: r.fieldErrors);
    return LogisticsResult.ok(r.data is Map ? Map<String, dynamic>.from(r.data as Map) : <String, dynamic>{});
  }

  /// Consolidation Groups among the Open Deliveries (Ready Loads first).
  Future<LogisticsResult<List<ConsolidationGroup>>> fetchGroups() async {
    final r = await _send('GET', 'open-deliveries/groups/', what: 'load the suggested groups');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    return LogisticsResult.ok(_list(r.data, ConsolidationGroup.tryParse));
  }

  /// Chooses a whole group: all of its Deliveries or none.
  Future<LogisticsResult<List<LogisticsDelivery>>> chooseGroup(List<int> orderIds) async {
    final r = await _send('POST', 'open-deliveries/groups/choose/', body: {'order_ids': orderIds}, what: 'choose the group');
    if (!r.success) {
      final message = r.message.contains('no longer open')
          ? '${r.message} Pull down to see the ones still open.'
          : r.message;
      return LogisticsResult.failed(message, authExpired: r.authExpired);
    }
    final data = r.data;
    return LogisticsResult.ok(_list(data is Map ? data['deliveries'] : null, LogisticsDelivery.tryParse));
  }

  /// Asks the server to suggest a Planned v3 Trip's stop order (all pickups,
  /// then the drop-offs). [detail] says why nothing changed, if so.
  Future<LogisticsResult<({LogisticsTrip trip, bool optimized, String? detail})>> optimizeTrip(int tripId) async {
    final r = await _send('POST', 'v3/trips/$tripId/optimize/', what: 'suggest a stop order');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    final trip = LogisticsTrip.tryParse(r.data);
    if (trip == null) return const LogisticsResult.failed('The server did not send the trip back.');
    final data = r.data as Map;
    return LogisticsResult.ok((trip: trip, optimized: data['optimized'] == true, detail: _asText(data['optimize_detail'])));
  }

  /// Saves the company's own stop order on a Planned v3 Trip.
  Future<LogisticsResult<LogisticsTrip>> saveStops(int tripId, {required List<int> pickupOrderIds, List<int>? dropoffOrderIds}) async {
    final r = await _send(
      'PUT',
      'v3/trips/$tripId/stops/',
      body: {
        'pickup_order_ids': pickupOrderIds,
        'order_ids': ?dropoffOrderIds,
      },
      what: 'save the stop order',
    );
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    final trip = LogisticsTrip.tryParse(r.data);
    return trip == null ? const LogisticsResult.failed('The server did not send the trip back.') : LogisticsResult.ok(trip);
  }

  /// Road km and driving minutes between every pair of [stops] ("lat,lng"
  /// order kept). A cell is null where no road joins them. Estimates.
  Future<LogisticsResult<({List<List<double?>> km, List<List<int?>> minutes})>> roadMatrix(
    List<({double lat, double lng})> stops,
  ) async {
    final r = await _send(
      'POST',
      'v3/road-matrix/',
      body: {
        'stops': [for (final s in stops) {'latitude': s.lat, 'longitude': s.lng}],
      },
      what: 'get road distances',
    );
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    final data = r.data;
    if (data is! Map || data['km'] is! List || data['minutes'] is! List) {
      return const LogisticsResult.failed('The server sent no road distances.');
    }
    return LogisticsResult.ok((
      km: [for (final row in data['km'] as List) [if (row is List) for (final v in row) _asDouble(v)]],
      minutes: [for (final row in data['minutes'] as List) [if (row is List) for (final v in row) _asInt(v)]],
    ));
  }

  /// Takes an Open Delivery for this company.
  Future<LogisticsResult<LogisticsDelivery>> chooseDelivery(int orderId) async {
    final r = await _send('POST', 'open-deliveries/$orderId/choose/', what: 'choose the delivery');
    if (!r.success) {
      final message = r.message.contains('already chosen')
          ? 'Another company chose this delivery first. Pull down to see the ones still open.'
          : (r.message.contains('not an Open Delivery')
              ? 'This delivery is no longer open (the order changed). Pull down to refresh.'
              : r.message);
      return LogisticsResult.failed(message, authExpired: r.authExpired);
    }
    final d = LogisticsDelivery.tryParse(r.data);
    return d == null ? const LogisticsResult.failed('The server did not send the delivery back.') : LogisticsResult.ok(d);
  }

  /// Gives a chosen Delivery back (before pickup). [strike] is true when it
  /// was too late (less than 24 hours before the pickup date).
  Future<LogisticsResult<({bool strike})>> releaseDelivery(int orderId) async {
    final r = await _send('POST', 'v3/deliveries/$orderId/release/', what: 'give the delivery back');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    final data = r.data;
    return LogisticsResult.ok((strike: data is Map && data['strike'] == true));
  }

  /// The produce left the farm. The delivery must be on a trip.
  Future<LogisticsResult<LogisticsDelivery>> markPickedUp(int orderId) async {
    final r = await _send('POST', 'v3/deliveries/$orderId/picked-up/', what: 'mark it picked up');
    if (!r.success) {
      final message = r.message.contains('on a Trip first') ? 'Put this delivery on a trip first.' : r.message;
      return LogisticsResult.failed(message, authExpired: r.authExpired, unreachable: r.unreachable);
    }
    final d = LogisticsDelivery.tryParse(r.data);
    return d == null ? const LogisticsResult.failed('The server did not send the delivery back.') : LogisticsResult.ok(d);
  }

  /// The produce reached the buyer. A photo is required: asks for an upload
  /// slot, uploads [localPath], then marks it Arrived. The buyer is then
  /// asked to pay.
  Future<LogisticsResult<LogisticsDelivery>> markArrived(int orderId, String localPath) async {
    try {
      final file = File(localPath);
      if (!file.existsSync()) return const LogisticsResult.failed('The photo file could not be found.');
      final bytes = removePhotoLocation(await file.readAsBytes());
      if (bytes.length > 5242880) return const LogisticsResult.failed('The photo must be 5 MB or smaller.');
      final lower = localPath.toLowerCase();
      final contentType = lower.endsWith('.png') ? 'image/png' : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
      final slot = await _send(
        'POST',
        'v3/deliveries/$orderId/photo-slot/',
        body: {'content_type': contentType, 'size': bytes.length},
        what: 'start the photo upload',
      );
      if (!slot.success) {
        return LogisticsResult.failed(slot.message, authExpired: slot.authExpired, unreachable: slot.unreachable);
      }
      final data = slot.data;
      final uploadUrl = data is Map ? data['upload_url']?.toString() : null;
      final token = data is Map ? data['upload_token']?.toString() : null;
      if (uploadUrl == null || token == null) {
        return const LogisticsResult.failed('The server did not give a place to upload the photo.');
      }
      final headers = <String, String>{'Content-Type': contentType};
      if (data['upload_headers'] is Map) {
        (data['upload_headers'] as Map).forEach((k, v) => headers[k.toString()] = v.toString());
      }
      final put = await http.put(Uri.parse(uploadUrl), headers: headers, body: bytes).timeout(_timeout);
      if (put.statusCode != 200 && put.statusCode != 201) {
        return const LogisticsResult.failed('The photo couldn\'t be uploaded. Please try again.');
      }
      final r = await _send('POST', 'v3/deliveries/$orderId/arrived/', body: {'photo': token}, what: 'mark it arrived');
      if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired, unreachable: r.unreachable);
      final d = LogisticsDelivery.tryParse(r.data);
      return d == null ? const LogisticsResult.failed('The server did not send the delivery back.') : LogisticsResult.ok(d);
    } catch (e) {
      debugPrint('[Logistics] arrival photo failed: ${e.runtimeType}');
      return const LogisticsResult.failed('Couldn\'t send the photo. Check your connection and try again.', unreachable: true);
    }
  }

  /// GET v3/deliveries/{id}/photo/: a link (valid 5 minutes) to the photo
  /// taken when the delivery arrived.
  Future<LogisticsResult<String>> arrivalPhotoUrl(int orderId) async {
    final r = await _send('GET', 'v3/deliveries/$orderId/photo/', what: 'load the arrival photo');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    final data = r.data;
    if (data is Map && data['url'] is String) return LogisticsResult.ok(data['url'] as String);
    return const LogisticsResult.failed('The server sent no photo link.');
  }

  /// GET strikes/: the company's own Violations, newest first.
  Future<LogisticsResult<List<MoverStrike>>> fetchStrikes() async {
    final r = await _send('GET', 'strikes/', what: 'load your Violations');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    final data = r.data;
    final rows = data is Map ? data['strikes'] : data;
    return LogisticsResult.ok(_list(rows, MoverStrike.tryParse));
  }

  /// POST strikes/{id}/review/: asks Staff to look at a Violation again (once,
  /// within 30 days of it).
  Future<LogisticsResult<bool>> askStrikeReview(int strikeId, String reason) async {
    final r = await _send('POST', 'strikes/$strikeId/review/', body: {'reason': reason}, what: 'ask for a review');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    return const LogisticsResult.ok(true);
  }

  Future<LogisticsResult<List<LogisticsDriver>>> fetchDrivers() async {
    final r = await _send('GET', 'drivers/', what: 'load your drivers');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    return LogisticsResult.ok(_list(r.data, LogisticsDriver.tryParse));
  }

  /// Adds a Driver ([id] null) or changes one.
  Future<LogisticsResult<LogisticsDriver>> saveDriver({
    int? id,
    required String fullName,
    required String phoneNumber,
    required String licenceNumber,
    DateTime? licenceExpiry,
  }) async {
    final body = {
      'full_name': fullName,
      'phone_number': phoneNumber,
      'licence_number': licenceNumber,
      'licence_expiry': licenceExpiry == null
          ? null
          : '${licenceExpiry.year.toString().padLeft(4, '0')}-${licenceExpiry.month.toString().padLeft(2, '0')}-'
              '${licenceExpiry.day.toString().padLeft(2, '0')}',
    };
    final r = id == null
        ? await _send('POST', 'drivers/', body: body, what: 'add the driver')
        : await _send('PATCH', 'drivers/$id/', body: body, what: 'save the driver');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired, fieldErrors: r.fieldErrors);
    final driver = LogisticsDriver.tryParse(r.data);
    return driver == null ? const LogisticsResult.failed('The server did not send the driver back.') : LogisticsResult.ok(driver);
  }

  Future<LogisticsResult<bool>> deleteDriver(int id) async {
    final r = await _send('DELETE', 'drivers/$id/', what: 'remove the driver');
    if (!r.success) {
      final message = r.message.contains('active trip')
          ? 'This driver is on a planned or ongoing trip. Remove them after the trip is completed.'
          : r.message;
      return LogisticsResult.failed(message, authExpired: r.authExpired);
    }
    return const LogisticsResult.ok(true);
  }

  Future<LogisticsResult<List<LogisticsTrip>>> fetchTrips() async {
    final r = await _send('GET', 'trips/', what: 'load your trips');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    return LogisticsResult.ok(_list(r.data, LogisticsTrip.tryParse));
  }

  Future<LogisticsResult<List<LogisticsVehicle>>> fetchVehicles() async {
    final r = await _send('GET', 'vehicles/', what: 'load your vehicles');
    if (!r.success) return LogisticsResult.failed(r.message, authExpired: r.authExpired);
    return LogisticsResult.ok(_list(r.data, LogisticsVehicle.tryParse));
  }

  /// Puts [orderIds] (in drop-off order) on [vehicleId] with [driverId] as a
  /// planned trip. [v3] trips carry chosen v3 Deliveries (POST v3/trips/);
  /// old orders use POST trips/. The two can't share a trip.
  Future<LogisticsResult<LogisticsTrip>> createTrip({
    required int driverId,
    required int vehicleId,
    required List<int> orderIds,
    required bool v3,
    DateTime? eta,
  }) async {
    final r = await _send(
      'POST',
      v3 ? 'v3/trips/' : 'trips/',
      body: {
        'driver_id': driverId,
        'vehicle_id': vehicleId,
        'order_ids': orderIds,
        if (eta != null) 'eta': eta.toUtc().toIso8601String(),
      },
      what: 'create the trip',
    );
    if (!r.success) {
      return LogisticsResult.failed(_friendlyTripError(r), authExpired: r.authExpired, fieldErrors: r.fieldErrors);
    }
    final trip = LogisticsTrip.tryParse(r.data);
    return trip == null ? const LogisticsResult.failed('The server did not send the new trip back.') : LogisticsResult.ok(trip);
  }

  /// [TripStatus.inTransit] starts a planned trip; [TripStatus.completed]
  /// finishes a trip on the road and marks its orders delivered.
  Future<LogisticsResult<LogisticsTrip>> setTripStatus(int tripId, int status) async {
    final r = await _send(
      'PATCH',
      'trips/$tripId/',
      body: {'trip_status': status},
      what: status == TripStatus.completed ? 'complete the trip' : 'start the trip',
    );
    if (!r.success) {
      final message = r.message.contains('Invalid trip status transition')
          ? 'This trip has already moved on. Pull down to refresh.'
          : r.message;
      return LogisticsResult.failed(message, authExpired: r.authExpired);
    }
    final trip = LogisticsTrip.tryParse(r.data);
    return trip == null ? const LogisticsResult.failed('The server did not send the trip back.') : LogisticsResult.ok(trip);
  }

  /// Adds a vehicle ([id] null) or changes one.
  Future<LogisticsResult<LogisticsVehicle>> saveVehicle({
    int? id,
    required String model,
    required String plateNumber,
    required double maxWeightKg,
    required double maxVolumeM3,
    required bool refrigerated,
    required bool airConditioned,
    int bodyType = 1,
  }) async {
    final body = {
      'truck_model': model,
      'plate_number': plateNumber,
      'max_weight_capacity_kg': maxWeightKg.toStringAsFixed(2),
      'max_volume_capacity_m3': maxVolumeM3.toStringAsFixed(2),
      // The only body type the server has today is "Other" (1).
      'body_type': bodyType,
      'is_refrigerated': refrigerated ? 1 : 0,
      'is_air_conditioned': airConditioned ? 1 : 0,
    };
    final r = id == null
        ? await _send('POST', 'vehicles/', body: body, what: 'add the vehicle')
        : await _send('PATCH', 'vehicles/$id/', body: body, what: 'save the vehicle');
    if (!r.success) {
      final message = r.message.contains('active trip')
          ? 'This vehicle is on a planned or ongoing trip. Change it after the trip is completed.'
          : r.message;
      return LogisticsResult.failed(message, authExpired: r.authExpired, fieldErrors: r.fieldErrors);
    }
    final vehicle = LogisticsVehicle.tryParse(r.data);
    return vehicle == null ? const LogisticsResult.failed('The server did not send the vehicle back.') : LogisticsResult.ok(vehicle);
  }

  Future<LogisticsResult<bool>> deleteVehicle(int id) async {
    final r = await _send('DELETE', 'vehicles/$id/', what: 'remove the vehicle');
    if (!r.success) {
      final message = r.message.contains('active trip')
          ? 'This vehicle is on a planned or ongoing trip. Remove it after the trip is completed.'
          : r.message;
      return LogisticsResult.failed(message, authExpired: r.authExpired);
    }
    return const LogisticsResult.ok(true);
  }

  /// PATCH /api/movers/me/: [changes] may hold first_name, middle_name,
  /// last_name, username and new_password. The saved profile is kept for
  /// the whole app (and on the phone, for the next start).
  Future<LogisticsResult<bool>> updateProfile(Map<String, dynamic> changes) async {
    final r = await _send('PATCH', 'me/', body: changes, what: 'save your profile');
    if (!r.success) {
      return LogisticsResult.failed(r.message, authExpired: r.authExpired, fieldErrors: r.fieldErrors);
    }
    if (r.data is Map) {
      final saved = Map<String, dynamic>.from(r.data as Map)..remove('new_password');
      // A new password comes back with a fresh token pair (the old ones stop working).
      AuthService.keepNewTokens(saved);
      AuthService.currentUserData = {...?AuthService.currentUserData, ...saved};
      unawaited(AuthService.persistSession());
    }
    return const LogisticsResult.ok(true);
  }

  static String _friendlyTripError(LogisticsResult<dynamic> r) {
    // The server's `code` first; the words are for answers without one
    // (`carrier_busy` is the same code for the driver and the vehicle).
    final text = r.message;
    if (text.contains('Driver has an active trip')) {
      return 'This driver is already on a planned or ongoing trip. Choose another driver.';
    }
    if (r.code == 'carrier_busy' || text.contains('active trip')) {
      return 'This vehicle already has a planned or ongoing trip. Choose another vehicle or finish that trip first.';
    }
    if (r.code == 'over_weight' || text.contains('exceed vehicle weight capacity') || text.contains('exceed the vehicle')) {
      return 'These orders are heavier than the vehicle can carry. Choose a bigger vehicle or fewer orders.';
    }
    if (r.code == 'already_on_trip') {
      return 'One of these orders is already on a trip. Pull down to refresh and try again.';
    }
    if (r.code == 'carrier_not_yours') {
      return 'That driver or vehicle was removed. Choose another one.';
    }
    if (r.code == 'not_your_delivery' || text.contains('not available to this company') || text.contains('not picked up or on a Trip')) {
      return 'Some of these orders can\'t go on a trip anymore (cancelled, already on a trip, or delivered). '
          'Pull down to refresh and try again.';
    }
    return text;
  }
}
