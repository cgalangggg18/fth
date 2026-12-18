import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import 'api_constants.dart';

/// A province, city/municipality or barangay from the backend's Region III
/// list. Buyer registration only accepts these exact names.
class Region3Place {
  final String code;
  final String name;

  const Region3Place(this.code, this.name);
}

class Region3City extends Region3Place {
  final List<Region3Place> barangays;

  const Region3City(super.code, super.name, this.barangays);
}

class Region3Province extends Region3Place {
  final List<Region3City> cities;

  const Region3Province(super.code, super.name, this.cities);
}

class Region3Catalogue {
  final List<Region3Province> provinces;

  /// City code -> postal code. Cities with no ZIP, or with several, are left
  /// out by the backend; the buyer types those themselves.
  final Map<String, String> postalCodes;

  /// Barangay code -> "lat, lng" inside that barangay, checked against the
  /// backend's own boundaries (assets/data/region3_pins.json). The backend
  /// still asks for a map pin, and the app has no map, so it sends this.
  final Map<String, String> pins;

  const Region3Catalogue(this.provinces, this.postalCodes, this.pins);

  String? postalCodeFor(Region3City city) => postalCodes[city.code];

  String? pinFor(Region3Place barangay) => pins[barangay.code];

  /// The pin of the barangay named [barangay] in [city] and [province], as
  /// a person typed them: case, punctuation, "Brgy.", "City of" and the
  /// like are ignored. A blank [province] searches every province. Null
  /// when no single barangay matches.
  String? pinForNames({required String province, required String city, required String barangay}) {
    final b = _plain(barangay), c = _plain(city), p = _plain(province);
    if (b.isEmpty || c.isEmpty) return null;
    final found = <String>{};
    for (final prov in provinces) {
      if (p.isNotEmpty && _plain(prov.name) != p) continue;
      for (final town in prov.cities) {
        if (_plain(town.name) != c) continue;
        for (final brgy in town.barangays) {
          if (_plain(brgy.name) != b) continue;
          final pin = pins[brgy.code];
          if (pin != null) found.add(pin);
        }
      }
    }
    return found.length == 1 ? found.first : null;
  }

  static final RegExp _noise = RegExp(r'\b(brgy|bgy|barangay|city of|city|municipality of|municipality|province of)\b');

  /// "Brgy. Sto. Niño (Pob.)" -> "sto nino pob".
  static String _plain(String s) {
    var t = s.toLowerCase().replaceAll('ñ', 'n').replaceAll(RegExp(r'[^a-z0-9 ]'), ' ');
    t = t.replaceAll(_noise, ' ');
    return t.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
  }
}

/// True when [text] is a "lat,lng" map pin the server can use.
bool looksLikeMapPin(String text) =>
    RegExp(r'^\s*-?\d{1,2}(\.\d+)?\s*,\s*-?\d{1,3}(\.\d+)?\s*$').hasMatch(text);

/// Loads the Region III address list from the backend, once per app run.
class Region3AddressService {
  static const String _pinsAsset = 'assets/data/region3_pins.json';
  static Region3Catalogue? _cached;
  static Future<Region3Catalogue>? _inFlight;

  /// Throws when the address list or the postal codes cannot be downloaded,
  /// so the screen shows "Try again" (both come from the same server, and
  /// without the ZIPs a wrong postal code would only be caught after the
  /// documents are uploaded).
  static Future<Region3Catalogue> load() {
    final cached = _cached;
    if (cached != null) return Future.value(cached);
    // Screens opened while a load is running share it.
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  static Future<Region3Catalogue> _load() async {
    final responses = await Future.wait([
      _get(ApiConstants.region3LocationsPath),
      _get(ApiConstants.region3PostalCodesPath),
      rootBundle.loadString(_pinsAsset).catchError((Object e) {
        debugPrint('Region III pins not loaded: $e');
        return '';
      }),
    ]);
    final catalogue = await compute(_parse, responses);
    // Keep it only when complete, so the next registration attempt retries
    // whatever failed to load this time.
    if (catalogue.postalCodes.isNotEmpty && catalogue.pins.isNotEmpty) {
      _cached = catalogue;
    }
    return catalogue;
  }

  static Future<String> _get(String path) async {
    // Long timeout: the free Render server can take a while to wake up.
    final response = await http
        .get(Uri.parse('${ApiConstants.baseUrl}$path'))
        .timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) {
      throw Exception('GET $path failed (${response.statusCode})');
    }
    return utf8.decode(response.bodyBytes);
  }
}

int _byName(Region3Place a, Region3Place b) => a.name.compareTo(b.name);

Region3Catalogue _parse(List<String> bodies) {
  final locations = jsonDecode(bodies[0]) as Map<String, dynamic>;
  final provinces = <Region3Province>[
    for (final p in locations['provinces'] as List)
      Region3Province(
        p['code'] as String,
        p['name'] as String,
        <Region3City>[
          for (final c in p['cities'] as List)
            Region3City(
              c['code'] as String,
              c['name'] as String,
              <Region3Place>[
                for (final b in c['barangays'] as List)
                  Region3Place(b['code'] as String, b['name'] as String),
              ]..sort(_byName),
            ),
        ]..sort(_byName),
      ),
  ]..sort(_byName);

  final postalCodes = <String, String>{};
  if (bodies[1].isNotEmpty) {
    final zips = (jsonDecode(bodies[1]) as Map<String, dynamic>)['zips'];
    if (zips is Map) {
      zips.forEach((code, zip) => postalCodes['$code'] = '$zip');
    }
  }

  // A broken pins file must not stop the whole form: barangays without a
  // pin are then blocked at step 3 with their own message.
  final pins = <String, String>{};
  if (bodies[2].isNotEmpty) {
    try {
      final table = (jsonDecode(bodies[2]) as Map<String, dynamic>)['pins'];
      if (table is Map) {
        table.forEach((code, gps) => pins['$code'] = '$gps');
      }
    } catch (e) {
      debugPrint('Region III pins file is unreadable: $e');
    }
  }
  return Region3Catalogue(provinces, postalCodes, pins);
}
