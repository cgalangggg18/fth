import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'api_errors.dart';
import 'auth_service.dart';

// Map pins (capstone ticket 48), the same routes under every role:
//
//   GET  {role}/map-pins/   {"addresses": [...], "needed": [...]}
//   POST {role}/map-pins/   {"address_id", "gps_coordinates"} -> same body
//
// An address registered without a pin waits for one: a Farm can't be
// listed, a Business gets no Delivery quote, a Mover can't filter by the
// distance from its company address. Everything else works.

class PinAddress {
  final int addressId;

  /// `home`, `farm`, `business` or `company`.
  final String kind;
  final String label;
  final int? farmId;

  /// "Barangay I, Baler, Aurora".
  final String place;
  final bool hasPin;
  final bool needed;

  /// What waits for the pin, e.g. "listing this Farm" (needed items only).
  final String? neededFor;

  const PinAddress({
    required this.addressId,
    required this.kind,
    required this.label,
    required this.place,
    this.farmId,
    this.hasPin = false,
    this.needed = false,
    this.neededFor,
  });

  static PinAddress? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = json['address_id'] is int ? json['address_id'] as int : int.tryParse('${json['address_id']}');
    if (id == null) return null;
    String text(dynamic v) => v is String ? v.trim() : '';
    return PinAddress(
      addressId: id,
      kind: text(json['kind']),
      label: text(json['label']),
      farmId: json['farm_id'] is int ? json['farm_id'] as int : null,
      place: text(json['place']),
      hasPin: json['has_pin'] == true,
      needed: json['needed'] == true,
      neededFor: text(json['needed_for']).isEmpty ? null : text(json['needed_for']),
    );
  }

  /// The barangay, town and province of [place], for the Region III list.
  ({String barangay, String city, String province})? get placeParts {
    final parts = place.split(',').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    if (parts.length < 3) return null;
    return (
      barangay: parts.sublist(0, parts.length - 2).join(', '),
      city: parts[parts.length - 2],
      province: parts.last,
    );
  }
}

class MapPins {
  final List<PinAddress> addresses;

  /// The addresses a distance waits for, each with [PinAddress.neededFor].
  final List<PinAddress> needed;

  const MapPins({this.addresses = const [], this.needed = const []});

  static MapPins fromJson(dynamic json) {
    if (json is! Map) return const MapPins();
    final all = json['addresses'];
    final addresses = all is List ? all.map(PinAddress.tryParse).whereType<PinAddress>().toList() : <PinAddress>[];
    final rows = json['needed'];
    final needed = <PinAddress>[];
    if (rows is List) {
      for (final row in rows) {
        final item = PinAddress.tryParse(row);
        if (item == null) continue;
        // `needed` items carry no place: take it from `addresses`.
        final full = addresses.where((a) => a.addressId == item.addressId).firstOrNull;
        needed.add(PinAddress(
          addressId: item.addressId,
          kind: item.kind,
          label: item.label.isNotEmpty ? item.label : (full?.label ?? ''),
          farmId: item.farmId ?? full?.farmId,
          place: item.place.isNotEmpty ? item.place : (full?.place ?? ''),
          needed: true,
          neededFor: item.neededFor,
        ));
      }
    }
    return MapPins(addresses: addresses, needed: needed);
  }
}

class MapPinsResult {
  final bool success;
  final MapPins? data;
  final String message;

  const MapPinsResult({required this.success, this.data, this.message = ''});
}

class MapPinsService {
  MapPinsService._();

  static const Duration _timeout = Duration(seconds: 25);

  static Uri get _url => Uri.parse('${ApiConstants.baseUrl}${AuthService.rolePrefix}/map-pins/');

  /// The addresses that still wait for a pin. Shared by every screen that
  /// shows the banner; [refresh] asks the server again.
  static final ValueNotifier<MapPins?> current = ValueNotifier<MapPins?>(null);

  static Future<MapPinsResult> refresh() async {
    final http.Response r;
    try {
      r = await AuthService.sendAuthorized(
        () => http.get(_url, headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
    } catch (e) {
      debugPrint('GET map-pins failed: ${e.runtimeType}');
      return MapPinsResult(success: false, message: ApiErrors.fromException(e));
    }
    if (r.statusCode != 200) {
      return MapPinsResult(success: false, message: ApiErrors.fromResponse(r, 'Couldn\'t load your map pins.'));
    }
    try {
      final pins = MapPins.fromJson(jsonDecode(r.body));
      current.value = pins;
      return MapPinsResult(success: true, data: pins);
    } catch (_) {
      return const MapPinsResult(success: false, message: ApiErrors.unexpectedAnswer);
    }
  }

  /// Adds the pin `"lat, lng"` to one of my addresses that has none.
  static Future<MapPinsResult> add(int addressId, String gps) async {
    final http.Response r;
    try {
      r = await AuthService.sendAuthorized(
        () => http
            .post(
              _url,
              headers: AuthService.authenticatedHeaders,
              body: jsonEncode({'address_id': addressId, 'gps_coordinates': gps}),
            )
            .timeout(_timeout),
      );
    } catch (e) {
      debugPrint('POST map-pins failed: ${e.runtimeType}');
      return MapPinsResult(success: false, message: ApiErrors.fromException(e));
    }
    if (r.statusCode != 200) {
      return MapPinsResult(success: false, message: ApiErrors.fromResponse(r, 'Couldn\'t add the map pin.'));
    }
    try {
      final pins = MapPins.fromJson(jsonDecode(r.body));
      current.value = pins;
      return MapPinsResult(success: true, data: pins);
    } catch (_) {
      return const MapPinsResult(success: false, message: ApiErrors.unexpectedAnswer);
    }
  }

  static void reset() => current.value = null;
}
