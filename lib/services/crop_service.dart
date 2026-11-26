import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'auth_service.dart';
import 'farm_service.dart';

class CropData {
  String id;
  int? cropTypeId;
  int? farmId;
  String name;
  String batchNumber;
  int stockQuantity;
  String unit;
  double price;
  DateTime plantingDate;
  DateTime harvestDate;
  String growthStage;
  double seedsCost;
  double fertilizerCost;
  double laborCost;
  double irrigationMiscCost;
  bool isSynced;

  CropData({
    required this.id,
    this.cropTypeId,
    this.farmId,
    required this.name,
    required this.batchNumber,
    required this.stockQuantity,
    required this.unit,
    required this.price,
    required this.plantingDate,
    required this.harvestDate,
    required this.growthStage,
    required this.seedsCost,
    required this.fertilizerCost,
    required this.laborCost,
    required this.irrigationMiscCost,
    this.isSynced = true,
  });

  double get totalOpex => seedsCost + fertilizerCost + laborCost + irrigationMiscCost;
  double get grossRevenue => stockQuantity * price;
  double get netProfit => grossRevenue - totalOpex;
  double get profitMarginPercentage => grossRevenue > 0 ? (netProfit / grossRevenue) * 100 : 0.0;
}

class CropSubmissionResult {
  final bool success;
  final int statusCode;
  final String message;
  final Map<String, dynamic>? responseData;

  CropSubmissionResult({
    required this.success,
    required this.statusCode,
    required this.message,
    this.responseData,
  });
}

class CropService {
  static final List<CropData> _savedCrops = [];
  static List<String> _cropTypes = [];
  static final Map<String, int> _cropTypeIdByName = {};
  static int? _primaryFarmId;

  static List<CropData> get savedCrops => _savedCrops;
  static List<String> get cropTypes => _cropTypes;
  static int? get primaryFarmId => _primaryFarmId;

  static int? getCropTypeId(String cropName) {
    return _cropTypeIdByName[cropName.trim().toLowerCase()];
  }

  static Future<int?> fetchPrimaryFarmId() async {
    if (FarmService.instance.selectedFarmId != null) {
      _primaryFarmId = FarmService.instance.selectedFarmId;
      return _primaryFarmId;
    }

    final farms = await FarmService.instance.fetchFarms();
    if (farms.isNotEmpty) {
      _primaryFarmId = farms.first.id;
    }
    return _primaryFarmId;
  }

  static Future<List<String>> fetchCropTypes() async {
    const List<String> defaultFallback = [
      'Red Onions',
      'Organic Rice (Palay)',
      'Tomatoes',
      'Corn',
      'Carrots',
      'Cabbage',
      'Eggplant',
      'Garlic',
    ];

    try {
      final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.cropTypesEndpoint}');
      debugPrint('--- [FETCHING CROP TYPES] ---');
      debugPrint('GET URL: $url');

      final response = await http
          .get(
        url,
        headers: AuthService.authenticatedHeaders,
      )
          .timeout(const Duration(seconds: 10));

      debugPrint('Crop Types Response Code: ${response.statusCode}');
      debugPrint('Crop Types Body: ${response.body}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        final List items = decoded is List
            ? decoded
            : (decoded['results'] ?? decoded['crop_types'] ?? []);

        final List<String> parsedNames = [];
        _cropTypeIdByName.clear();

        for (final item in items) {
          if (item is Map) {
            final cleanName = (item['crop_name'] ??
                item['name'] ??
                item['crop_type'] ??
                item['title'] ??
                '')
                .toString()
                .trim();

            final rawId = item['crop_type_id'] ?? item['id'];
            final int? parsedId = int.tryParse(rawId?.toString() ?? '');

            if (cleanName.isNotEmpty) {
              parsedNames.add(cleanName);
              if (parsedId != null) {
                _cropTypeIdByName[cleanName.toLowerCase()] = parsedId;
              }
            }
          } else if (item != null && item.toString().trim().isNotEmpty) {
            parsedNames.add(item.toString().trim());
          }
        }

        if (parsedNames.isNotEmpty) {
          _cropTypes = parsedNames;
          return _cropTypes;
        }
      }
    } catch (e) {
      debugPrint('❌ Crop Types Fetch Exception: $e');
    }

    if (_cropTypes.isEmpty) {
      _cropTypes = List<String>.from(defaultFallback);
    }
    return _cropTypes;
  }

  static Future<List<CropData>> loadCrops() async {
    await fetchPrimaryFarmId();
    final List<CropData> fetched = [];

    for (final endpoint in [ApiConstants.cropsEndpoint, ApiConstants.listingsEndpoint]) {
      try {
        final url = Uri.parse('${ApiConstants.baseUrl}$endpoint');
        debugPrint('--- [LOADING FROM $endpoint] ---');

        final response = await http
            .get(
          url,
          headers: AuthService.authenticatedHeaders,
        )
            .timeout(const Duration(seconds: 10));

        debugPrint('GET $endpoint Code: ${response.statusCode}');
        debugPrint('GET $endpoint Body: ${response.body}');

        if (response.statusCode == 200 || response.statusCode == 201) {
          final decoded = jsonDecode(response.body);
          final List data = decoded is List
              ? decoded
              : (decoded['results'] ?? decoded['crops'] ?? decoded['listings'] ?? []);

          for (var item in data) {
            if (item is Map<String, dynamic>) {
              final parsed = _fromJson(item);
              if (!fetched.any((existing) => existing.id == parsed.id)) {
                fetched.add(parsed);
              }
            }
          }
        }
      } catch (e) {
        debugPrint('❌ Load $endpoint Exception: $e');
      }
    }

    _savedCrops
      ..clear()
      ..addAll(fetched);
    return _savedCrops;
  }

  static Future<CropSubmissionResult> addCrop(CropData crop) async {
    final farmId = crop.farmId ??
        FarmService.instance.selectedFarmId ??
        _primaryFarmId ??
        await fetchPrimaryFarmId();
    final cropTypeId = crop.cropTypeId ?? getCropTypeId(crop.name);

    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}');
    final payload = _toListingJson(crop, farmId: farmId, cropTypeId: cropTypeId);

    debugPrint('--- [SUBMITTING CROP LISTING TO BACKEND] ---');
    debugPrint('POST URL: $url');
    debugPrint('Payload: ${jsonEncode(payload)}');

    try {
      final response = await http
          .post(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode(payload),
      )
          .timeout(const Duration(seconds: 15));

      debugPrint('POST Listings Status Code: ${response.statusCode}');
      debugPrint('POST Listings Response Body: ${response.body}');

      Map<String, dynamic>? resData;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) resData = decoded;
      } catch (_) {}

      if (response.statusCode == 200 || response.statusCode == 201) {
        await loadCrops();
        await FarmService.instance.fetchFarms();
        return CropSubmissionResult(
          success: true,
          statusCode: response.statusCode,
          message: '${crop.name} saved to database.',
          responseData: resData,
        );
      } else {
        crop.isSynced = false;
        _savedCrops.add(crop);

        String detail = response.body;
        if (resData != null) {
          detail = resData['detail']?.toString() ??
              resData['error']?.toString() ??
              resData['message']?.toString() ??
              resData.entries.map((e) => '${e.key}: ${e.value}').join(' | ');
        }

        return CropSubmissionResult(
          success: false,
          statusCode: response.statusCode,
          message: 'HTTP ${response.statusCode}: $detail',
          responseData: resData,
        );
      }
    } catch (e) {
      debugPrint('❌ POST Listings Exception: $e');
      crop.isSynced = false;
      _savedCrops.add(crop);
      return CropSubmissionResult(
        success: false,
        statusCode: 0,
        message: 'Could not reach server. Please check your connection and try again.',
      );
    }
  }

  static Future<({bool success, String message})> deleteCrop(String id) async {
    _savedCrops.removeWhere((crop) => crop.id == id);

    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}$id/');
    debugPrint('--- [DELETING CROP LISTING FROM BACKEND] ---');
    debugPrint('DELETE URL: $url');

    try {
      final response = await http
          .delete(
        url,
        headers: AuthService.authenticatedHeaders,
      )
          .timeout(const Duration(seconds: 10));

      debugPrint('DELETE Listing Status Code: ${response.statusCode}');
      debugPrint('DELETE Listing Response Body: ${response.body}');

      if (response.statusCode == 200 || response.statusCode == 204 || response.statusCode == 404) {
        return (success: true, message: 'Crop listing deleted successfully.');
      } else {
        Map<String, dynamic>? bodyMap;
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) bodyMap = decoded;
        } catch (_) {}

        String errMsg = response.body;
        if (bodyMap != null) {
          errMsg = bodyMap['detail']?.toString() ??
              bodyMap['error']?.toString() ??
              bodyMap['message']?.toString() ??
              bodyMap.entries.map((e) => '${e.key}: ${e.value}').join(' | ');
        }
        return (success: false, message: 'HTTP ${response.statusCode}: $errMsg');
      }
    } catch (e) {
      debugPrint('❌ DELETE Listing Exception: $e');
      return (
        success: false,
        message: 'Could not reach server to delete crop listing.',
      );
    }
  }

  static CropData _fromJson(Map<String, dynamic> json) {
    final nestedCropType = json['crop_type'];
    final String resolvedName = (json['title'] ??
        json['crop_name'] ??
        json['name'] ??
        (nestedCropType is Map
            ? (nestedCropType['crop_name'] ?? nestedCropType['name'] ?? nestedCropType['title'])
            : nestedCropType) ??
        'Crop')
        .toString()
        .trim();

    int? parsedCropTypeId;
    if (json['crop_type_id'] != null) {
      parsedCropTypeId = int.tryParse(json['crop_type_id'].toString());
    } else if (nestedCropType is Map) {
      parsedCropTypeId = int.tryParse((nestedCropType['crop_type_id'] ?? nestedCropType['id'] ?? nestedCropType['pk'])?.toString() ?? '');
    } else if (nestedCropType != null) {
      parsedCropTypeId = int.tryParse(nestedCropType.toString());
    }

    int? parsedFarmId;
    final rawFarm = json['farm_id'] ?? json['farm'] ?? json['farm_obj'];
    if (rawFarm is Map) {
      parsedFarmId = int.tryParse((rawFarm['farm_id'] ?? rawFarm['id'] ?? rawFarm['pk'])?.toString() ?? '');
    } else if (rawFarm != null) {
      parsedFarmId = int.tryParse(rawFarm.toString());
    }

    // Parse Batch across all matching Django field names
    final rawBatch = (json['batch_number'] ??
        json['batch'] ??
        json['batch_code'] ??
        json['batch_id'] ??
        '')
        .toString()
        .trim();
    final String resolvedBatch = rawBatch.isNotEmpty
        ? rawBatch
        : 'Batch #${json['listing_id'] ?? json['id'] ?? '101'}';

    // Parse Stock (kg) across all matching Django field names
    final rawStock = json['available_stock_kg'] ??
        json['available_stock'] ??
        json['stock_kg'] ??
        json['quantity_kg'] ??
        json['estimated_yield_kg'] ??
        json['available_quantity'] ??
        json['stock_quantity'] ??
        json['quantity'] ??
        json['stock'] ??
        '0';
    final int parsedStock = int.tryParse(rawStock.toString()) ?? (double.tryParse(rawStock.toString())?.toInt() ?? 0);

    final rawPrice = json['price_per_kg'] ??
        json['price_per_unit'] ??
        json['price'] ??
        '0';
    final double parsedPrice = double.tryParse(rawPrice.toString()) ?? 0.0;

    String pDateStr = (json['planting_date'] ?? json['created_at'])?.toString() ?? '';
    String hDateStr = (json['expected_harvest_date'] ?? json['harvest_date'])?.toString() ?? '';

    return CropData(
      id: (json['listing_id'] ?? json['crop_id'] ?? json['id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
      cropTypeId: parsedCropTypeId,
      farmId: parsedFarmId,
      name: resolvedName.isNotEmpty ? resolvedName : 'Crop',
      batchNumber: resolvedBatch,
      stockQuantity: parsedStock,
      unit: json['unit']?.toString() ?? 'kg',
      price: parsedPrice,
      plantingDate: pDateStr.isNotEmpty ? (DateTime.tryParse(pDateStr) ?? DateTime.now().subtract(const Duration(days: 30))) : DateTime.now().subtract(const Duration(days: 30)),
      harvestDate: hDateStr.isNotEmpty ? (DateTime.tryParse(hDateStr) ?? DateTime.now().add(const Duration(days: 60))) : DateTime.now().add(const Duration(days: 60)),
      growthStage: json['growth_stage']?.toString() ?? json['status']?.toString() ?? 'Vegetative Growth',
      seedsCost: double.tryParse(json['seeds_cost']?.toString() ?? '0') ?? 0.0,
      fertilizerCost: double.tryParse(json['fertilizer_cost']?.toString() ?? '0') ?? 0.0,
      laborCost: double.tryParse(json['labor_cost']?.toString() ?? '0') ?? 0.0,
      irrigationMiscCost: double.tryParse((json['irrigation_cost'] ?? json['irrigation_misc_cost'])?.toString() ?? '0') ?? 0.0,
      isSynced: true,
    );
  }

  static Map<String, dynamic> _toListingJson(
      CropData crop, {
        int? farmId,
        int? cropTypeId,
      }) {
    final plantDateStr = crop.plantingDate.toIso8601String().split('T').first;
    final harvestDateStr = crop.harvestDate.toIso8601String().split('T').first;

    final map = <String, dynamic>{
      'title': crop.name,
      'is_active': true,
      'crop_name': crop.name,
      'name': crop.name,
      // Batch fields
      'batch': crop.batchNumber,
      'batch_number': crop.batchNumber,
      'batch_code': crop.batchNumber,
      'batch_id': crop.batchNumber,
      // Stock (kg) fields
      'quantity': crop.stockQuantity,
      'available_quantity': crop.stockQuantity,
      'available_stock': crop.stockQuantity,
      'available_stock_kg': crop.stockQuantity,
      'stock_kg': crop.stockQuantity,
      'stock_quantity': crop.stockQuantity,
      'quantity_kg': crop.stockQuantity,
      'estimated_yield_kg': crop.stockQuantity,
      'stock': crop.stockQuantity,
      // Pricing
      'unit': crop.unit,
      'price': crop.price,
      'price_per_kg': crop.price,
      'price_per_unit': crop.price,
      // Calendar & OPEX
      'planting_date': plantDateStr,
      'harvest_date': harvestDateStr,
      'expected_harvest_date': harvestDateStr,
      'growth_stage': crop.growthStage,
      'seeds_cost': crop.seedsCost,
      'fertilizer_cost': crop.fertilizerCost,
      'labor_cost': crop.laborCost,
      'irrigation_cost': crop.irrigationMiscCost,
    };

    if (farmId != null) {
      map['farm_id'] = farmId;
      map['farm'] = farmId;
    }
    if (cropTypeId != null) {
      map['crop_type_id'] = cropTypeId;
      map['crop_type'] = cropTypeId;
    }

    return map;
  }
}