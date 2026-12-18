import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'auth_service.dart';
import 'buyer_order_service.dart' show BuyerOrderService;

// The logistics manager's work, from the backend's /api/logistics/ routes
// (logistics/operations.py):
//
//   GET    deliveries/          orders whose buyer chose this company
//   GET    trips/               this company's trips
//   POST   trips/               {vehicle_id, order_ids, eta?} -> planned trip
//   PATCH  trips/<id>/          {trip_status: 2} start, {trip_status: 3} complete
//   GET    vehicles/            this company's vehicles
//   POST   vehicles/            add a vehicle
//   PATCH  vehicles/<id>/       change a vehicle (not while on a trip)
//   DELETE vehicles/<id>/       remove a vehicle (not while on a trip)
//
// Completing a trip marks every order on it delivered for the buyer.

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

  const LogisticsAddress({this.street, this.barangay, this.city, this.province, this.postalCode});

  static LogisticsAddress? tryParse(dynamic json) {
    if (json is! Map) return null;
    final address = LogisticsAddress(
      street: _asText(json['street_address']),
      barangay: _asText(json['barangay']),
      city: _asText(json['municipality_city']),
      province: _asText(json['province']),
      postalCode: _asText(json['postal_code']),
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
  });

  bool get isDelivered => status == 'delivered';

  /// Waiting to be put on a trip.
  bool get isWaiting => !isDelivered && tripId == null;

  static LogisticsDelivery? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _asInt(json['order_id']);
    if (id == null) return null;
    final date = _asText(json['delivery_date']);
    return LogisticsDelivery(
      orderId: id,
      tripId: _asInt(json['trip_id']),
      deliveryDate: date == null ? null : DateTime.tryParse(date),
      status: (_asText(json['reservation_status']) ?? 'reserved').toLowerCase(),
      buyerId: _asText(json['buyer_id']),
      farmerId: _asText(json['farmer_id']),
      pickup: LogisticsAddress.tryParse(json['pickup_address']),
      destination: LogisticsAddress.tryParse(json['destination_address']),
      quantityKg: _asDouble(json['quantity_kg']),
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

  const LogisticsTrip({
    required this.tripId,
    required this.status,
    required this.orderIds,
    this.vehicleId,
    this.eta,
    this.weightUtilizationPct,
  });

  bool get isActive => status == TripStatus.planned || status == TripStatus.inTransit;

  static LogisticsTrip? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _asInt(json['trip_id']);
    if (id == null) return null;
    final eta = _asText(json['eta']);
    final orders = json['order_ids'];
    return LogisticsTrip(
      tripId: id,
      vehicleId: _asInt(json['vehicle_id']),
      status: _asInt(json['trip_status']) ?? 0,
      eta: eta == null ? null : DateTime.tryParse(eta)?.toLocal(),
      weightUtilizationPct: _asDouble(json['weight_utilization_pct']),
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

/// The answer of one request: [data] when it worked, else [message].
class LogisticsResult<T> {
  final T? data;
  final String message;

  /// The login is over (the user must log in again).
  final bool authExpired;

  /// Field name -> server message, for forms.
  final Map<String, String> fieldErrors;

  const LogisticsResult.ok(this.data)
      : message = '',
        authExpired = false,
        fieldErrors = const {};

  const LogisticsResult.failed(this.message, {this.authExpired = false, this.fieldErrors = const {}}) : data = null;

  bool get success => message.isEmpty;
}

class LogisticsService {
  LogisticsService._();
  static final LogisticsService instance = LogisticsService._();

  static const String _base = '/api/logistics';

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
          case 'DELETE':
            request = http.delete(url, headers: headers);
          default:
            request = http.get(url, headers: headers);
        }
        return request.timeout(_timeout);
      });
    } on TimeoutException {
      return LogisticsResult.failed('The server took too long to $what. Please try again.');
    } catch (e) {
      debugPrint('[Logistics] $method $path failed: ${e.runtimeType}');
      return LogisticsResult.failed('Couldn\'t reach the server to $what. Check your connection and try again.');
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
        if (text != null && text.trim().isNotEmpty && key != 'detail') fieldErrors[key.toString()] = text.trim();
      });
    }
    return LogisticsResult.failed(
      BuyerOrderService.serverMessage(decoded, code, fallback: 'Couldn\'t $what (HTTP $code).'),
      fieldErrors: fieldErrors,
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

  /// Puts [orderIds] (in drop-off order) on [vehicleId] as a planned trip.
  Future<LogisticsResult<LogisticsTrip>> createTrip({
    required int vehicleId,
    required List<int> orderIds,
    DateTime? eta,
  }) async {
    final r = await _send(
      'POST',
      'trips/',
      body: {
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

  /// PATCH /api/logistics/me/: [changes] may hold first_name, middle_name,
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
    final text = r.message;
    if (text.contains('active trip')) {
      return 'This vehicle already has a planned or ongoing trip. Choose another vehicle or finish that trip first.';
    }
    if (text.contains('exceed vehicle weight capacity')) {
      return 'These orders are heavier than the vehicle can carry. Choose a bigger vehicle or fewer orders.';
    }
    if (text.contains('not available to this company')) {
      return 'Some of these orders can\'t go on a trip anymore (cancelled, already on a trip, or delivered). '
          'Pull down to refresh and try again.';
    }
    return text;
  }
}
