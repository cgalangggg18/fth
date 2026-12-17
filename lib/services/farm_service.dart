import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'api_errors.dart';
import 'auth_service.dart';

class FarmAddress {
  final String streetAddress;
  final String barangay;
  final String municipalityCity;
  final String province;
  final String postalCode;
  final String country;
  final String gpsCoordinates;

  const FarmAddress({
    this.streetAddress = '',
    this.barangay = '',
    this.municipalityCity = '',
    this.province = '',
    this.postalCode = '',
    this.country = 'Philippines',
    this.gpsCoordinates = '',
  });

  factory FarmAddress.fromJson(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      return FarmAddress(
        streetAddress: (raw['street_address'] ?? raw['street'] ?? '').toString().trim(),
        barangay: (raw['barangay'] ?? raw['baranggay'] ?? '').toString().trim(),
        municipalityCity: (raw['municipality_city'] ?? raw['city_municipality'] ?? raw['city'] ?? raw['municipality'] ?? '').toString().trim(),
        province: (raw['province'] ?? raw['region'] ?? '').toString().trim(),
        postalCode: (raw['postal_code'] ?? raw['zip_code'] ?? raw['postal'] ?? '').toString().trim(),
        country: (raw['country'] ?? 'Philippines').toString().trim(),
        gpsCoordinates: (raw['gps_coordinates'] ?? raw['coordinates'] ?? raw['region_note'] ?? raw['gps_note'] ?? '').toString().trim(),
      );
    }
    if (raw is String) {
      return FarmAddress(streetAddress: raw.trim());
    }
    return const FarmAddress();
  }

  Map<String, dynamic> toJson() {
    return {
      'street_address': streetAddress,
      'barangay': barangay,
      'municipality_city': municipalityCity,
      'province': province,
      'postal_code': postalCode,
      'country': country.isEmpty ? 'Philippines' : country,
      if (gpsCoordinates.isNotEmpty) 'gps_coordinates': gpsCoordinates,
    };
  }

  String get formattedAddress {
    final parts = <String>[];
    if (streetAddress.isNotEmpty) parts.add(streetAddress);
    if (barangay.isNotEmpty) parts.add('Brgy. $barangay');
    if (municipalityCity.isNotEmpty) parts.add(municipalityCity);
    if (province.isNotEmpty) parts.add(province);
    if (postalCode.isNotEmpty) parts.add(postalCode);
    if (country.isNotEmpty) parts.add(country);
    return parts.isEmpty ? 'Address not specified' : parts.join(', ');
  }
}

class FarmModel {
  final int id;
  final String name;
  final double size; // Decimal farm size in hectares
  final FarmAddress address;
  final String status;
  final int activeCropsCount;

  const FarmModel({
    required this.id,
    this.name = '',
    required this.size,
    required this.address,
    this.status = 'Active',
    this.activeCropsCount = 0,
  });

  static double parseDoubleSize(dynamic raw) {
    if (raw == null) return 0.0;
    if (raw is double) return raw;
    if (raw is int) return raw.toDouble();
    if (raw is String) {
      final clean = raw.replaceAll(RegExp(r'[^\d\.]'), '').trim();
      return double.tryParse(clean) ?? 0.0;
    }
    return double.tryParse(raw.toString().replaceAll(RegExp(r'[^\d\.]'), '').trim()) ?? 0.0;
  }

  factory FarmModel.fromJson(Map<String, dynamic> json) {
    final rawId = json['farm_id'] ?? json['id'] ?? json['pk'] ?? 0;
    final parsedId = int.tryParse(rawId.toString()) ?? 0;

    // Enhanced size parsing safely evaluating double, int, or String (e.g. "12.30", "12.30 ha")
    double parsedSize = 0.0;
    final sizeKeys = [
      'size_hectares',
      'size_ha',
      'size',
      'farm_size',
      'farm_size_hectares',
      'area_hectares',
      'hectares',
      'land_area',
      'area',
    ];

    for (final key in sizeKeys) {
      final val = json[key];
      if (val != null && val.toString().trim().isNotEmpty) {
        final p = parseDoubleSize(val);
        if (p > 0) {
          parsedSize = p;
          break;
        }
      }
    }

    final rawCrops = json['active_crops_count'] ?? json['active_crops'] ?? json['crops_count'] ?? 0;
    final parsedCrops = int.tryParse(rawCrops.toString()) ?? 0;

    final rawAddress = json['address'] ?? json['farm_location'] ?? json;

    return FarmModel(
      id: parsedId,
      name: (json['farm_name'] ?? json['name'] ?? 'Farm #$parsedId').toString().trim(),
      size: parsedSize,
      address: FarmAddress.fromJson(rawAddress),
      status: (json['status'] ?? (json['is_active'] == false ? 'Inactive' : 'Active')).toString().trim(),
      activeCropsCount: parsedCrops,
    );
  }

  String get formattedSize => '${size.toStringAsFixed(2)} ha';
}

class FarmOperationResult {
  final bool success;
  final int statusCode;
  final String message;
  final FarmModel? farm;

  const FarmOperationResult({
    required this.success,
    required this.statusCode,
    required this.message,
    this.farm,
  });
}

class FarmService extends ChangeNotifier {
  static final FarmService instance = FarmService._internal();
  FarmService._internal();

  List<FarmModel> _farms = [];
  FarmModel? _selectedFarm; // null => "All Farms"
  bool _isLoading = false;
  String? _lastError;

  List<FarmModel> get farms => List.unmodifiable(_farms);
  FarmModel? get selectedFarm => _selectedFarm;
  int? get selectedFarmId => _selectedFarm?.id;
  bool get isLoading => _isLoading;
  String? get lastError => _lastError;

  static String get _farmsBaseUrl => '${ApiConstants.baseUrl}/api/farmers/farms/';

  static String _farmDetailUrl(int farmId) => '${ApiConstants.baseUrl}/api/farmers/farms/$farmId/';

  /// Longer wait for adding a farm: the free server needs up to a minute to
  /// wake, and giving up early invites a second, duplicate farm.
  static const Duration _createTimeout = Duration(seconds: 45);

  void selectFarm(FarmModel? farm) {
    _selectedFarm = farm;
    notifyListeners();
  }

  /// Forgets the logged-out account's farms and dashboard selection.
  void resetSession() {
    _farms = [];
    _selectedFarm = null;
    _isLoading = false;
    _lastError = null;
    notifyListeners();
  }

  Future<List<FarmModel>> fetchFarms({bool keepSelectionIfPossible = true}) async {
    _isLoading = true;
    _lastError = null;
    notifyListeners();

    try {
      // sendAuthorized renews the 15-minute login token when it has run out.
      final response = await AuthService.sendAuthorized(
        () => http.get(Uri.parse(_farmsBaseUrl), headers: AuthService.authenticatedHeaders),
      ).timeout(const Duration(seconds: 12));

      debugPrint('GET /api/farmers/farms/ -> ${response.statusCode}: ${response.body}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        final List rawList = decoded is List
            ? decoded
            : (decoded['results'] ?? decoded['farms'] ?? decoded['data'] ?? []);

        final parsedFarms = <FarmModel>[];
        for (final item in rawList) {
          if (item is Map<String, dynamic>) {
            parsedFarms.add(FarmModel.fromJson(item));
          } else if (item is Map) {
            parsedFarms.add(FarmModel.fromJson(Map<String, dynamic>.from(item)));
          }
        }

        _farms = parsedFarms;

        if (keepSelectionIfPossible && _selectedFarm != null) {
          FarmModel? match;
          for (final f in _farms) {
            if (f.id == _selectedFarm!.id) {
              match = f;
              break;
            }
          }
          _selectedFarm = match;
        }
      } else {
        // Only the reason: the screen adds "Couldn't load your farms." itself.
        _lastError = ApiErrors.fromResponse(response, '').trim();
      }
    } catch (e) {
      debugPrint('❌ fetchFarms error: $e');
      _lastError = ApiErrors.fromException(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    return _farms;
  }

  Future<FarmOperationResult> createFarm({
    required String farmName,
    required double size,
    required FarmAddress address,
    String status = 'Active',
  }) async {
    final payload = _buildFarmPayload(
      farmName: farmName,
      size: size,
      address: address,
      status: status,
    );

    debugPrint('POST /api/farmers/farms/ payload: ${jsonEncode(payload)}');

    // Remembered so a request that timed out can be checked against a fresh
    // list (see the TimeoutException branch below).
    final idsBefore = _farms.map((f) => f.id).toSet();

    try {
      final response = await AuthService.sendAuthorized(
        () => http.post(
          Uri.parse(_farmsBaseUrl),
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode(payload),
        ),
      ).timeout(_createTimeout);

      debugPrint('POST /api/farmers/farms/ -> ${response.statusCode}: ${response.body}');

      Map<String, dynamic>? bodyMap;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) bodyMap = decoded;
      } catch (_) {}

      if (response.statusCode == 200 || response.statusCode == 201 || response.statusCode == 204) {
        await fetchFarms(keepSelectionIfPossible: true);
        FarmModel? created;
        if (bodyMap != null) {
          final rawFarm = bodyMap['farm'] is Map<String, dynamic> ? bodyMap['farm'] : bodyMap;
          created = FarmModel.fromJson(rawFarm);
          _selectedFarm = created;
          notifyListeners();
        }
        return FarmOperationResult(
          success: true,
          statusCode: response.statusCode,
          message: 'Farm added successfully.',
          farm: created,
        );
      }

      return FarmOperationResult(
        success: false,
        statusCode: response.statusCode,
        message: ApiErrors.fromResponse(response, 'Couldn\'t save the farm.'),
      );
    } on TimeoutException {
      // The server may have saved the farm and only the answer was slow.
      // Saving again would then add the same farm twice, so look for it first.
      debugPrint('createFarm timed out; checking whether the farm was saved.');
      await fetchFarms(keepSelectionIfPossible: true);
      if (_lastError == null) {
        for (final farm in _farms) {
          final isNew = !idsBefore.contains(farm.id);
          final sameName =
              farmName.trim().isEmpty || farm.name.trim().toLowerCase() == farmName.trim().toLowerCase();
          final sameSize = (farm.size - size).abs() < 0.005;
          if (isNew && sameName && sameSize) {
            _selectedFarm = farm;
            notifyListeners();
            return FarmOperationResult(
              success: true,
              statusCode: 201,
              message: 'Farm added successfully.',
              farm: farm,
            );
          }
        }
      }
      return const FarmOperationResult(success: false, statusCode: 0, message: ApiErrors.maybeNotSaved);
    } catch (e) {
      debugPrint('❌ createFarm error: $e');
      return FarmOperationResult(success: false, statusCode: 0, message: ApiErrors.fromException(e));
    }
  }

  Future<FarmOperationResult> updateFarm({
    required int farmId,
    required String farmName,
    required double size,
    required FarmAddress address,
    String status = 'Active',
  }) async {
    final payload = _buildFarmPayload(
      farmName: farmName,
      size: size,
      address: address,
      status: status,
    );

    final String url = _farmDetailUrl(farmId);
    debugPrint('PATCH $url payload: ${jsonEncode(payload)}');

    try {
      var response = await AuthService.sendAuthorized(
        () => http.patch(
          Uri.parse(url),
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode(payload),
        ),
      ).timeout(const Duration(seconds: 20));

      debugPrint('PATCH $url -> ${response.statusCode}: ${response.body}');

      if (response.statusCode == 405) {
        debugPrint('HTTP 405 received on PATCH. Retrying with PUT $url...');
        response = await AuthService.sendAuthorized(
          () => http.put(
            Uri.parse(url),
            headers: AuthService.authenticatedHeaders,
            body: jsonEncode(payload),
          ),
        ).timeout(const Duration(seconds: 20));

        debugPrint('PUT $url -> ${response.statusCode}: ${response.body}');
      }

      if (response.statusCode == 200 || response.statusCode == 201 || response.statusCode == 204) {
        await fetchFarms(keepSelectionIfPossible: true);
        FarmModel? updated;
        for (final f in _farms) {
          if (f.id == farmId) {
            updated = f;
            break;
          }
        }
        if (updated != null && _selectedFarm?.id == farmId) {
          _selectedFarm = updated;
        }
        notifyListeners();
        return FarmOperationResult(
          success: true,
          statusCode: response.statusCode,
          message: 'Farm updated successfully.',
          farm: updated,
        );
      }

      return FarmOperationResult(
        success: false,
        statusCode: response.statusCode,
        message: ApiErrors.fromResponse(response, 'Couldn\'t save the farm.'),
      );
    } catch (e) {
      // Saving the same edit again is harmless, so a plain "try again" is fine.
      debugPrint('❌ updateFarm error: $e');
      return FarmOperationResult(success: false, statusCode: 0, message: ApiErrors.fromException(e));
    }
  }

  static Map<String, dynamic> _buildFarmPayload({
    required String farmName,
    required double size,
    required FarmAddress address,
    required String status,
  }) {
    final addrMap = address.toJson();
    final String cleanName = farmName.trim();
    final String cleanGps = address.gpsCoordinates.trim();
    final double decimalSize = double.parse(size.toStringAsFixed(2));
    final String formattedSizeStr = size.toStringAsFixed(2);

    final Map<String, dynamic> payload = {
      if (cleanName.isNotEmpty) 'name': cleanName,
      if (cleanName.isNotEmpty) 'farm_name': cleanName,
      'size': decimalSize,
      'farm_size': decimalSize,
      'size_hectares': decimalSize,
      'size_ha': formattedSizeStr,
      'farm_size_hectares': decimalSize,
      'area_hectares': decimalSize,
      'hectares': decimalSize,
      'area': decimalSize,
      'land_area': decimalSize,
      'status': status,
      'is_active': status.toLowerCase() == 'active',
      'address': addrMap,
      'farm_location': addrMap,
      'street': address.streetAddress,
      'street_address': address.streetAddress,
      'barangay': address.barangay,
      'baranggay': address.barangay,
      'city': address.municipalityCity,
      'municipality': address.municipalityCity,
      'municipality_city': address.municipalityCity,
      'province': address.province,
      'postal_code': address.postalCode,
      'zip_code': address.postalCode,
      'country': address.country.isEmpty ? 'Philippines' : address.country,
    };

    if (cleanGps.isNotEmpty) {
      payload['region_note'] = cleanGps;
      payload['gps_note'] = cleanGps;
      payload['gps_coordinates'] = cleanGps;
    }

    return payload;
  }
}
