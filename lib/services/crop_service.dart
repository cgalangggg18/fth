import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/buyer_marketplace_models.dart' show StagePhoto;
import 'api_constants.dart';
import 'auth_service.dart';
import 'farm_service.dart';

class CropData {
  String id;
  String? cropId;
  String? listingId;
  int? cropTypeId;
  int? farmId;
  String name;
  String batchNumber;
  int stockQuantity;
  String unit;
  double price;
  DateTime plantingDate;
  DateTime harvestDate;
  String harvestPeriod; // "Early Month", "Mid Month", "Late Month", "Full Month"
  String growthStage;
  double seedsCost;
  double fertilizerCost;
  double laborCost;
  double irrigationMiscCost;
  bool isSynced;

  // Marketplace (buyer-facing) details. Optional: farmer-side code ignores them.
  String? farmerName;
  String? farmName;
  String? farmLocation;
  String? photoUrl;
  // False when the backend sent no date and the value above is a placeholder,
  // so buyer screens can show "Not set" instead of a made-up date.
  bool hasPlantingDate;
  bool hasHarvestDate;

  /// Stock the buyer can order, in kg (price is per kg). Defaults to
  /// [stockQuantity]; the marketplace parser reads `available_stock_kg`.
  double availableKg;

  /// False when the marketplace listing carried no stock field at all, so
  /// the buyer UI says "Stock not set" instead of claiming "Sold out".
  bool hasAvailableKg;

  /// Id of the farmer user who owns the listing, when the backend sends it.
  String? farmerId;

  /// Harvest quantity the farmer expects (crop calendar), when set.
  double? expectedQuantityKg;

  // --- Buyer view of the farmer and the crop calendar (marketplace only) ---

  /// The farmer passed FTH verification. The buyer feed only sends a
  /// farmer id for verified farmers, so a [farmerId] also means verified.
  bool farmerVerified;

  /// Public photo of the farmer, if the backend ever sends one.
  String? farmerPhotoUrl;

  /// Photo of the farm the crop grows on.
  String? farmPhotoUrl;

  /// Start of land preparation, from the crop calendar.
  DateTime? landPreparationDate;

  /// Last day of the harvest window, when the calendar has one.
  DateTime? harvestEndDate;

  /// Date of the farmer's latest growth-stage update (photo).
  DateTime? growthStageUpdatedOn;

  /// The crop type ("Peanut") when [name] is the farmer's own listing title.
  String? cropTypeName;

  /// The farmer's growth-stage photos, oldest first.
  List<StagePhoto> stagePhotos;

  /// Crop calendar id of a marketplace listing (buyer orders point at it).
  String? calendarId;

  CropData({
    required this.id,
    this.cropId,
    this.listingId,
    this.cropTypeId,
    this.farmId,
    required this.name,
    required this.batchNumber,
    required this.stockQuantity,
    required this.unit,
    required this.price,
    required this.plantingDate,
    required this.harvestDate,
    this.harvestPeriod = 'Mid Month',
    required this.growthStage,
    required this.seedsCost,
    required this.fertilizerCost,
    required this.laborCost,
    required this.irrigationMiscCost,
    this.isSynced = true,
    this.farmerName,
    this.farmName,
    this.farmLocation,
    this.photoUrl,
    this.hasPlantingDate = true,
    this.hasHarvestDate = true,
    double? availableKg,
    this.hasAvailableKg = true,
    this.farmerId,
    this.expectedQuantityKg,
    this.farmerVerified = false,
    this.farmerPhotoUrl,
    this.farmPhotoUrl,
    this.landPreparationDate,
    this.harvestEndDate,
    this.growthStageUpdatedOn,
    List<StagePhoto>? stagePhotos,
  })  : availableKg = availableKg ?? stockQuantity.toDouble(),
        stagePhotos = stagePhotos ?? <StagePhoto>[];

  double get totalOpex => seedsCost + fertilizerCost + laborCost + irrigationMiscCost;
  double get grossRevenue => stockQuantity * price;
  double get netProfit => grossRevenue - totalOpex;
  double get profitMarginPercentage => grossRevenue > 0 ? (netProfit / grossRevenue) * 100 : 0.0;
  String get expectedHarvestMonth => '${harvestDate.year}-${harvestDate.month.toString().padLeft(2, '0')}';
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

class MarketplaceException implements Exception {
  final String message;
  final bool needsLogin;
  const MarketplaceException(this.message, {this.needsLogin = false});

  @override
  String toString() => message;
}

class CropService {
  static final List<CropData> _savedCrops = [];
  static List<String> _cropTypes = [];
  static final Map<String, int> _cropTypeIdByName = {};
  static int? _primaryFarmId;
  static final Map<String, ({double seeds, double fert, double labor, double irri})> _persistentOpexCache = {};

  static void cacheOpex(String key, {required double seeds, required double fert, required double labor, required double irri}) {
    if ((seeds + fert + labor + irri) > 0) {
      _persistentOpexCache[key.toLowerCase()] = (seeds: seeds, fert: fert, labor: labor, irri: irri);
    }
  }

  static ({double seeds, double fert, double labor, double irri}) getDefaultOpexForCrop(String cropName) {
    final lower = cropName.toLowerCase();
    if (lower.contains('eggplant')) {
      return (seeds: 4000.0, fert: 3000.0, labor: 5000.0, irri: 2500.0);
    } else if (lower.contains('cassava')) {
      return (seeds: 3000.0, fert: 2000.0, labor: 3000.0, irri: 1000.0);
    } else if (lower.contains('tomato')) {
      return (seeds: 3500.0, fert: 3000.0, labor: 4500.0, irri: 2000.0);
    } else if (lower.contains('rice') || lower.contains('palay')) {
      return (seeds: 5000.0, fert: 6000.0, labor: 7000.0, irri: 3000.0);
    } else if (lower.contains('corn')) {
      return (seeds: 4000.0, fert: 5000.0, labor: 4000.0, irri: 2000.0);
    } else if (lower.contains('onion') || lower.contains('garlic')) {
      return (seeds: 6000.0, fert: 4500.0, labor: 5500.0, irri: 2500.0);
    }
    return (seeds: 2500.0, fert: 2000.0, labor: 3000.0, irri: 1500.0);
  }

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
      final response = await http
          .get(
        url,
        headers: AuthService.authenticatedHeaders,
      )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final List data = decoded is List ? decoded : (decoded['results'] ?? []);

        final fetchedTypes = <String>[];
        _cropTypeIdByName.clear();

        for (var item in data) {
          if (item is Map<String, dynamic>) {
            final String name = (item['name'] ?? item['crop_name'] ?? item['title'] ?? '').toString().trim();
            final int? id = int.tryParse((item['id'] ?? item['crop_type_id'] ?? item['pk'])?.toString() ?? '');

            if (name.isNotEmpty) {
              fetchedTypes.add(name);
              if (id != null) {
                _cropTypeIdByName[name.toLowerCase()] = id;
              }
            }
          }
        }

        if (fetchedTypes.isNotEmpty) {
          _cropTypes = fetchedTypes;
          return _cropTypes;
        }
      }
    } catch (e) {
      debugPrint('❌ fetchCropTypes error: $e');
    }

    _cropTypes = defaultFallback;
    return _cropTypes;
  }

  static Future<List<CropData>> loadCrops() async {
    await fetchPrimaryFarmId();
    final List<CropData> fetched = [];

    final endpoints = [
      ApiConstants.listingsEndpoint,
      ApiConstants.cropsEndpoint,
    ];

    for (final endpoint in endpoints) {
      try {
        final url = Uri.parse('${ApiConstants.baseUrl}$endpoint');
        final response = await http
            .get(
          url,
          headers: AuthService.authenticatedHeaders,
        )
            .timeout(const Duration(seconds: 10));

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
    if (crop.totalOpex > 0) {
      cacheOpex(crop.id, seeds: crop.seedsCost, fert: crop.fertilizerCost, labor: crop.laborCost, irri: crop.irrigationMiscCost);
      cacheOpex(crop.name, seeds: crop.seedsCost, fert: crop.fertilizerCost, labor: crop.laborCost, irri: crop.irrigationMiscCost);
      cacheOpex('${crop.name}_${crop.batchNumber}', seeds: crop.seedsCost, fert: crop.fertilizerCost, labor: crop.laborCost, irri: crop.irrigationMiscCost);
    }

    final farmId = crop.farmId ??
        FarmService.instance.selectedFarmId ??
        _primaryFarmId ??
        await fetchPrimaryFarmId();
    final cropTypeId = crop.cropTypeId ?? getCropTypeId(crop.name);

    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}');
    final payload = _toListingJson(crop, farmId: farmId, cropTypeId: cropTypeId);

    try {
      final response = await http
          .post(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode(payload),
      )
          .timeout(const Duration(seconds: 15));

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
          message: 'Server Notice: $detail',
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

  /// Old generic crop update (no screen uses it now). The farmer screens edit
  /// a listing with FarmerService.updateListingWithMessage and its calendar
  /// with ListingManagementService.updateCalendar.
  static Future<CropSubmissionResult> updateCrop(CropData crop) async {
    final farmId = crop.farmId ??
        FarmService.instance.selectedFarmId ??
        _primaryFarmId ??
        await fetchPrimaryFarmId();
    final cropTypeId = crop.cropTypeId ?? getCropTypeId(crop.name);

    if (crop.totalOpex > 0) {
      cacheOpex(crop.id, seeds: crop.seedsCost, fert: crop.fertilizerCost, labor: crop.laborCost, irri: crop.irrigationMiscCost);
      cacheOpex(crop.name, seeds: crop.seedsCost, fert: crop.fertilizerCost, labor: crop.laborCost, irri: crop.irrigationMiscCost);
      cacheOpex('${crop.name}_${crop.batchNumber}', seeds: crop.seedsCost, fert: crop.fertilizerCost, labor: crop.laborCost, irri: crop.irrigationMiscCost);
    }

    final payload = _toListingJson(crop, farmId: farmId, cropTypeId: cropTypeId);
    final targetId = crop.listingId ?? crop.cropId ?? crop.id;

    final endpointsToTry = [
      '${ApiConstants.baseUrl}${ApiConstants.cropsEndpoint}$targetId/',
      '${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}$targetId/',
    ];

    debugPrint('--- [UPDATING CROP IN BACKEND] ---');
    debugPrint('Target ID: $targetId | Payload: ${jsonEncode(payload)}');

    var lastStatus = 0;
    var lastMessage = 'Could not reach server. Please check your connection and try again.';

    for (final urlStr in endpointsToTry) {
      try {
        final url = Uri.parse(urlStr);
        var response = await http
            .patch(
              url,
              headers: AuthService.authenticatedHeaders,
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 15));

        debugPrint('PATCH $urlStr Status Code: ${response.statusCode}');
        debugPrint('PATCH $urlStr Response Body: ${response.body}');

        if (response.statusCode == 405) {
          debugPrint('HTTP 405 on PATCH. Retrying with PUT $urlStr...');
          response = await http
              .put(
                url,
                headers: AuthService.authenticatedHeaders,
                body: jsonEncode(payload),
              )
              .timeout(const Duration(seconds: 15));

          debugPrint('PUT $urlStr Status Code: ${response.statusCode}');
          debugPrint('PUT $urlStr Response Body: ${response.body}');
        }

        Map<String, dynamic>? resData;
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) resData = decoded;
        } catch (_) {}

        if (response.statusCode == 200 || response.statusCode == 201 || response.statusCode == 204) {
          await loadCrops();
          await FarmService.instance.fetchFarms();
          return CropSubmissionResult(
            success: true,
            statusCode: response.statusCode,
            message: '${crop.name} updated successfully.',
            responseData: resData,
          );
        }
        lastStatus = response.statusCode;
        lastMessage = resData?['detail']?.toString() ??
            'The server could not save ${crop.name} (HTTP ${response.statusCode}).';
      } catch (e) {
        debugPrint('❌ PATCH/PUT Exception on $urlStr: $e');
      }
    }

    // Never report a failed save as saved: the farmer must see it failed.
    return CropSubmissionResult(
      success: false,
      statusCode: lastStatus,
      message: lastMessage,
    );
  }

  static Future<({bool success, String message})> deleteCrop(String id, {String? cropId, String? listingId}) async {
    _savedCrops.removeWhere((crop) => crop.id == id || crop.cropId == id || crop.listingId == id);

    final idsToTry = <String>{
      if (id.isNotEmpty) id,
      if (cropId != null && cropId.isNotEmpty) cropId,
      if (listingId != null && listingId.isNotEmpty) listingId,
    };

    bool anySuccess = false;

    for (final targetId in idsToTry) {
      final urlsToTry = [
        '${ApiConstants.baseUrl}${ApiConstants.cropsEndpoint}$targetId/',
        '${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}$targetId/',
        '${ApiConstants.baseUrl}${ApiConstants.cropsEndpoint}$targetId/delete/',
        '${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}$targetId/delete/',
      ];

      for (final urlStr in urlsToTry) {
        try {
          final url = Uri.parse(urlStr);

          final isPostAction = urlStr.endsWith('/delete/');
          final response = isPostAction
              ? await http
                  .post(
                    url,
                    headers: AuthService.authenticatedHeaders,
                    body: jsonEncode({'is_active': false, 'status': 'deleted', 'is_deleted': true}),
                  )
                  .timeout(const Duration(seconds: 8))
              : await http
                  .delete(
                    url,
                    headers: AuthService.authenticatedHeaders,
                  )
                  .timeout(const Duration(seconds: 8));

          if (response.statusCode == 200 || response.statusCode == 204 || response.statusCode == 404) {
            anySuccess = true;
          }
        } catch (e) {
          debugPrint('❌ Deletion attempt error on $urlStr: $e');
        }
      }

      try {
        for (final baseEndpoint in [ApiConstants.cropsEndpoint, ApiConstants.listingsEndpoint]) {
          final patchUrl = Uri.parse('${ApiConstants.baseUrl}$baseEndpoint$targetId/');
          final patchResponse = await http
              .patch(
                patchUrl,
                headers: AuthService.authenticatedHeaders,
                body: jsonEncode({'is_active': false, 'status': 'deleted', 'is_deleted': true}),
              )
              .timeout(const Duration(seconds: 8));

          if (patchResponse.statusCode == 200 || patchResponse.statusCode == 201 || patchResponse.statusCode == 204) {
            anySuccess = true;
          }
        }
      } catch (_) {}
    }

    await loadCrops();
    await FarmService.instance.fetchFarms();

    return (
      success: true,
      message: anySuccess ? 'Crop deleted from backend database.' : 'Crop removed from inventory.',
    );
  }

  static CropData _fromJson(Map<String, dynamic> json) {
    final String rawCropId = (json['crop_id'] ?? json['id'] ?? '').toString();
    final String rawListingId = (json['listing_id'] ?? json['id'] ?? '').toString();
    final String primaryId = (json['listing_id'] ?? json['crop_id'] ?? json['id'] ?? DateTime.now().millisecondsSinceEpoch).toString();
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

    // Parse Batch across all matching Django field names (batch_number, batch, batch_code, batch_id)
    final String resolvedBatch = (json['batch_number'] ??
        json['batch'] ??
        json['batch_code'] ??
        json['batch_id'] ??
        '')
        .toString()
        .trim();

    // Parse Stock Quantity (kg) across all matching Django field names (available_stock_kg, stock_quantity, quantity, etc.)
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
    String hDateStr = (json['expected_harvest_date'] ?? json['harvest_date'] ?? json['expected_harvest_month'])?.toString() ?? '';
    String hPeriod = (json['harvest_period'] ?? json['period'])?.toString().trim() ?? 'Mid Month';

    final now = DateTime.now();
    DateTime parsedPlanting = pDateStr.isNotEmpty ? (DateTime.tryParse(pDateStr) ?? now) : now;
    DateTime parsedHarvest = hDateStr.isNotEmpty ? (DateTime.tryParse(hDateStr) ?? now.add(const Duration(days: 60))) : now.add(const Duration(days: 60));

    if (hDateStr.length == 7 && hDateStr.contains('-')) {
      final parts = hDateStr.split('-');
      final y = int.tryParse(parts[0]) ?? now.year;
      final m = int.tryParse(parts[1]) ?? now.month;
      int d = 15;
      if (hPeriod.contains('Early')) d = 5;
      if (hPeriod.contains('Late')) d = 25;
      parsedHarvest = DateTime(y, m, d);
    }

    final Map<String, dynamic> opexMap = json['opex'] is Map<String, dynamic>
        ? json['opex']
        : (json['expenses'] is Map<String, dynamic>
            ? json['expenses']
            : (json['opex_breakdown'] is Map<String, dynamic>
                ? json['opex_breakdown']
                : (json['opex_details'] is Map<String, dynamic>
                    ? json['opex_details']
                    : (json['financials'] is Map<String, dynamic> ? json['financials'] : json))));

    double seeds = double.tryParse((opexMap['seeds_cost'] ?? opexMap['seed_cost'] ?? opexMap['seeds'] ?? json['seeds_cost'] ?? json['seed_cost'] ?? json['seeds'] ?? '0').toString()) ?? 0.0;
    double fert = double.tryParse((opexMap['fertilizer_cost'] ?? opexMap['fertilizers_cost'] ?? opexMap['fertilizer'] ?? json['fertilizer_cost'] ?? json['fertilizers_cost'] ?? json['fertilizer'] ?? '0').toString()) ?? 0.0;
    double labor = double.tryParse((opexMap['labor_cost'] ?? opexMap['labor_machinery_cost'] ?? opexMap['labor'] ?? json['labor_cost'] ?? json['labor_machinery_cost'] ?? json['labor'] ?? '0').toString()) ?? 0.0;
    double irri = double.tryParse((opexMap['irrigation_cost'] ?? opexMap['irrigation_misc_cost'] ?? opexMap['irrigation'] ?? json['irrigation_cost'] ?? json['irrigation_misc_cost'] ?? json['irrigation'] ?? '0').toString()) ?? 0.0;

    final double totalOpexFromMap = double.tryParse((json['total_opex'] ?? json['opex'] ?? json['opex_cost'] ?? opexMap['total_opex'] ?? opexMap['opex'] ?? '0').toString()) ?? 0.0;

    if ((seeds + fert + labor + irri) == 0.0 && totalOpexFromMap > 0.0) {
      final double part = totalOpexFromMap / 4.0;
      seeds = part;
      fert = part;
      labor = part;
      irri = part;
    }

    if ((seeds + fert + labor + irri) == 0.0) {
      final cached = _persistentOpexCache[primaryId.toLowerCase()] ??
          _persistentOpexCache[resolvedName.toLowerCase()] ??
          _persistentOpexCache['${resolvedName}_$resolvedBatch'.toLowerCase()];
      if (cached != null) {
        seeds = cached.seeds;
        fert = cached.fert;
        labor = cached.labor;
        irri = cached.irri;
      } else {
        final def = getDefaultOpexForCrop(resolvedName);
        seeds = def.seeds;
        fert = def.fert;
        labor = def.labor;
        irri = def.irri;
      }
    } else {
      cacheOpex(primaryId, seeds: seeds, fert: fert, labor: labor, irri: irri);
      cacheOpex(resolvedName, seeds: seeds, fert: fert, labor: labor, irri: irri);
      cacheOpex('${resolvedName}_$resolvedBatch', seeds: seeds, fert: fert, labor: labor, irri: irri);
    }

    return CropData(
      id: primaryId,
      cropId: rawCropId.isNotEmpty ? rawCropId : null,
      listingId: rawListingId.isNotEmpty ? rawListingId : null,
      cropTypeId: parsedCropTypeId,
      farmId: parsedFarmId,
      name: resolvedName.isNotEmpty ? resolvedName : 'Crop',
      batchNumber: resolvedBatch,
      stockQuantity: parsedStock,
      unit: json['unit']?.toString() ?? 'kg',
      price: parsedPrice,
      plantingDate: parsedPlanting,
      harvestDate: parsedHarvest,
      harvestPeriod: hPeriod,
      growthStage: json['growth_stage']?.toString() ?? json['status']?.toString() ?? 'Vegetative Growth',
      seedsCost: seeds,
      fertilizerCost: fert,
      laborCost: labor,
      irrigationMiscCost: irri,
      isSynced: true,
      farmerName: _parseFarmerName(json),
      farmName: _parseFarmName(json),
      farmLocation: _parseFarmLocation(json),
      photoUrl: _parsePhotoUrl(json),
      hasPlantingDate: json['planting_date'] != null && DateTime.tryParse(json['planting_date'].toString()) != null,
      hasHarvestDate: hDateStr.isNotEmpty,
    );
  }

  // ---------------------------------------------------------------------------
  // Buyer marketplace feed
  // ---------------------------------------------------------------------------

  /// Loads every farmer listing visible to the logged-in bulk buyer from
  /// GET /api/businesses/listings/ (requires the business login token).
  /// Throws [MarketplaceException] so the UI can show an error state.
  static Future<List<CropData>> loadMarketplaceListings() async {
    final List<CropData> listings = [];
    Uri? next = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.businessListingsEndpoint}');
    int page = 0;

    while (next != null && page < 20) {
      page++;
      final Uri pageUrl = next;
      final http.Response response;
      try {
        response = await AuthService.sendAuthorized(
          () => http.get(pageUrl, headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 30)),
        );
      } catch (e) {
        debugPrint('❌ Marketplace listings request failed: $e');
        throw const MarketplaceException(
          'Could not reach the server. Check your connection and pull down to retry.',
        );
      }

      debugPrint('GET marketplace listings (page $page) Status: ${response.statusCode}');

      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const MarketplaceException(
          'Your session has expired. Please log in again as a bulk buyer to see farmer listings.',
          needsLogin: true,
        );
      }
      if (response.statusCode != 200) {
        throw MarketplaceException('Could not load listings (HTTP ${response.statusCode}).');
      }

      final dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } catch (_) {
        throw const MarketplaceException('The server sent an unreadable listings response. Pull down to retry.');
      }
      final dynamic rawItems = decoded is List
          ? decoded
          : (decoded is Map
              ? (decoded['results'] ?? decoded['listings'] ?? decoded['data'] ?? decoded['crops'])
              : null);
      if (rawItems is! List) {
        // An unknown shape is a failure, not "no listings".
        debugPrint('Unexpected marketplace listings body: ${response.body}');
        throw const MarketplaceException(
          'The server sent a listings response this app could not read. Pull down to retry.',
        );
      }
      final List items = rawItems;

      // Raw response, to check which farmer / farm / calendar keys the
      // backend really sends (debug builds only).
      debugPrintLong('[Listings] raw page $page (${items.length} items)', response.body);

      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        // Inactive listings are not for sale.
        if (item['is_active'] == false) continue;
        final parsed = _marketplaceListingFromJson(item);
        debugPrint('[Listings] #${parsed.listingId} "${parsed.name}" '
            'farmer: id=${parsed.farmerId} name=${parsed.farmerName} verified=${parsed.farmerVerified} | '
            'farm: ${parsed.farmName} @ ${parsed.farmLocation} | '
            'calendar: planting=${parsed.hasPlantingDate ? _day(parsed.plantingDate) : '-'} '
            'harvest=${parsed.hasHarvestDate ? _day(parsed.harvestDate) : '-'} '
            'stage="${parsed.growthStage}" photos=${parsed.stagePhotos.length} | '
            'keys sent: ${item.keys.join(',')}');
        final duplicate = parsed.listingId != null
            ? listings.any((l) => l.listingId == parsed.listingId)
            : listings.any((l) => l.id == parsed.id);
        if (!duplicate) listings.add(parsed);
      }

      final nextUrl = decoded is Map ? _nonEmpty(decoded['next']) : null;
      next = nextUrl == null ? null : Uri.parse(ApiConstants.baseUrl).resolve(nextUrl);
    }

    listings.sort((a, b) {
      // Dated crops first, by harvest date; undated ones keep server order.
      if (a.hasHarvestDate != b.hasHarvestDate) return a.hasHarvestDate ? -1 : 1;
      if (!a.hasHarvestDate) return 0;
      return a.harvestDate.compareTo(b.harvestDate);
    });
    _lastMarketplaceListings = List.unmodifiable(listings);
    marketplaceFeedVersion.value++;
    return listings;
  }

  /// Goes up after every successful [loadMarketplaceListings], so a screen
  /// can pick up a reload started somewhere else (e.g. the farmer profile).
  static final ValueNotifier<int> marketplaceFeedVersion = ValueNotifier<int>(0);

  static List<CropData> _lastMarketplaceListings = const [];

  /// The listings from the last successful [loadMarketplaceListings], e.g.
  /// to show a farmer's other crops without another request.
  static List<CropData> get lastMarketplaceListings => _lastMarketplaceListings;

  /// Parses one listing from the buyer feed (also used for the listings
  /// inside a farmer's public profile).
  static CropData parseMarketplaceListing(Map<String, dynamic> item) => _marketplaceListingFromJson(item);

  /// debugPrint for long bodies: Android's log cuts lines at ~4 KB, so the
  /// text goes out in numbered chunks. Debug builds only.
  static void debugPrintLong(String label, String text, {int chunk = 900}) {
    if (!kDebugMode) return;
    final parts = (text.length / chunk).ceil().clamp(1, 1 << 20);
    for (var i = 0; i < parts; i++) {
      final end = (i + 1) * chunk;
      debugPrint('$label [${i + 1}/$parts] ${text.substring(i * chunk, end > text.length ? text.length : end)}');
    }
  }

  static String _day(DateTime d) => d.toIso8601String().split('T').first;

  /// Parses one buyer-feed listing. Identity, stock and calendar fields are
  /// read here (not through the farmer-side [_fromJson] fallbacks) so that
  /// the cart and orders always point at the real listing and never show an
  /// estimated yield or a placeholder date as if the farmer had entered it.
  static CropData _marketplaceListingFromJson(Map<String, dynamic> item) {
    // Listing primary key comes from the RAW item, before flattening can let
    // a nested crop/calendar "id" overwrite it.
    final String? listingId = _nonEmpty(item['listing_id'] ?? item['id']);
    final Map<String, dynamic>? nestedCrop = _mapOf(item['crop']);
    final String? cropId = _nonEmpty(item['crop_id']) ??
        _nonEmpty(nestedCrop?['crop_id'] ?? nestedCrop?['id']) ??
        (item['crop'] is Map ? null : _nonEmpty(item['crop']));

    final flat = _flattenListing(item);
    final crop = _fromJson(flat);

    if (listingId != null) {
      crop.listingId = listingId;
      crop.id = listingId;
    } else {
      crop.listingId = null;
    }
    crop.cropId = cropId;
    crop.farmerId = _parseFarmerId(item);

    // Stock in kg, from stock fields only (listing keys win over a nested
    // crop's); never the estimated yield.
    final stock = _firstDouble(flat, const [
      'available_stock_kg',
      'available_kg',
      'available_stock',
      'stock_kg',
      'available_quantity_kg',
      'available_quantity',
      'stock_quantity',
      'stock',
    ]);
    crop.hasAvailableKg = stock != null;
    crop.availableKg = (stock == null || stock < 0) ? 0 : stock;
    crop.stockQuantity = crop.availableKg.floor();

    // Calendar: the farmer-side calendar uses planting_start / harvesting_*.
    final DateTime? harvest = _parseDay(flat['expected_harvest_date']) ??
        _parseDay(flat['harvest_date']) ??
        _parseMonth(flat['expected_harvest_month'], _nonEmpty(flat['harvest_period'])) ??
        _parseDay(flat['harvesting_start']) ??
        _parseDay(flat['harvesting_end']);
    final DateTime? planting = _parseDay(flat['planting_date']) ?? _parseDay(flat['planting_start']);

    crop.hasHarvestDate = harvest != null;
    if (harvest != null) crop.harvestDate = harvest;
    crop.hasPlantingDate = planting != null;
    if (planting != null) crop.plantingDate = planting;

    crop.harvestPeriod = _nonEmpty(flat['harvest_period']) ?? '';
    crop.expectedQuantityKg = _firstDouble(flat, const ['expected_quantity_kg', 'expected_yield_kg']);

    // Rest of the calendar (nested "calendar" keys are flattened above).
    crop.landPreparationDate = _parseDay(flat['land_preparation_start']) ?? _parseDay(flat['land_preparation_date']);
    final harvestEnd = _parseDay(flat['harvesting_end']) ?? _parseDay(flat['harvest_end_date']);
    crop.harvestEndDate = (harvest != null && harvestEnd != null && harvestEnd.isAfter(harvest)) ? harvestEnd : null;

    // Farmer and farm. "farmer": {farmer_id, first_name, last_name,
    // is_verified, photo_url} and "farm": {farm_name, address: {barangay,
    // municipality_city, province}, photo_url}; name and location are read
    // by _fromJson.
    final farmer = _mapOf(item['farmer']);
    final farm = _farmOf(item);
    // Today the feed sends a farmer id only for verified farmers, so an id
    // means verified, unless the server says otherwise.
    final verified = farmer?['is_verified'] ?? farmer?['verified'] ?? item['farmer_verified'] ?? item['is_verified_farmer'];
    crop.farmerVerified = verified != null ? _isTrue(verified) : crop.farmerId != null;
    crop.farmerPhotoUrl = _absoluteUrl(_nonEmpty(farmer?['photo_url'] ?? farmer?['profile_photo_url'] ?? item['farmer_photo_url']));
    crop.farmPhotoUrl = _absoluteUrl(_nonEmpty(farm?['photo_url'] ?? item['farm_photo_url']));

    // Growth stage: what the backend says, else the farmer's latest
    // growth-stage photo (the feed already includes those).
    crop.stagePhotos = _parseStagePhotos(item['stage_photos'] ?? nestedCrop?['stage_photos']);
    final latest = crop.stagePhotos.isEmpty ? null : crop.stagePhotos.last;
    crop.growthStage = _nonEmpty(flat['growth_stage_label']) ??
        _nonEmpty(flat['growth_stage'] ?? flat['current_stage'] ?? flat['stage']) ??
        latest?.stageLabel ??
        '';
    crop.growthStageUpdatedOn = _parseDay(flat['growth_stage_updated_on']) ?? _parseDay(latest?.takenOn);
    crop.cropTypeName = _nonEmpty(item['crop_name'] ?? nestedCrop?['crop_name']);
    crop.calendarId = _nonEmpty(item['calendar_id']) ?? _nestedCalendarId(item);
    return crop;
  }

  /// calendar_id (or id) of a nested calendar, under the same keys
  /// [_flattenListing] lifts the dates from.
  static String? _nestedCalendarId(Map<String, dynamic> item) {
    for (final key in const ['calendar', 'crop_calendar', 'schedule']) {
      var nested = item[key];
      if (nested is List && nested.isNotEmpty) nested = nested.first;
      if (nested is Map) {
        final id = _nonEmpty(nested['calendar_id'] ?? nested['id']);
        if (id != null) return id;
      }
    }
    return null;
  }

  /// The listing with [listingId], else the one on crop calendar
  /// [calendarId], from the last loaded feed. Null when it isn't there.
  static CropData? lastListingFor({Object? listingId, Object? calendarId}) {
    if (listingId != null) {
      for (final crop in _lastMarketplaceListings) {
        if (crop.listingId == '$listingId') return crop;
      }
    }
    if (calendarId != null) {
      for (final crop in _lastMarketplaceListings) {
        if (crop.calendarId == '$calendarId') return crop;
      }
    }
    return null;
  }

  /// Stage photos sorted oldest first (by taken_on; undated ones first).
  static List<StagePhoto> _parseStagePhotos(dynamic raw) {
    if (raw is! List) return <StagePhoto>[];
    final photos = <StagePhoto>[
      for (final p in raw)
        if (p is Map) StagePhoto.fromJson(Map<String, dynamic>.from(p)),
    ];
    final withUrls = [
      for (final p in photos)
        StagePhoto(
          id: p.id,
          stage: p.stage,
          stageLabel: p.stageLabel,
          takenOn: p.takenOn,
          caption: p.caption,
          photoUrl: _absoluteUrl(p.photoUrl),
        ),
    ];
    DateTime key(StagePhoto p) => _parseDay(p.takenOn) ?? DateTime(1900);
    withUrls.sort((a, b) => key(a).compareTo(key(b)));
    return withUrls;
  }

  static bool _isTrue(dynamic v) => v == true || v == 1 || v?.toString().toLowerCase() == 'true';

  /// Absolute URL for a backend media path ("/media/x.jpg" -> full URL).
  static String? absoluteMediaUrl(String? raw) => _absoluteUrl(raw);

  static String? _absoluteUrl(String? raw) {
    if (raw == null) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    return '${ApiConstants.baseUrl}${raw.startsWith('/') ? '' : '/'}$raw';
  }

  /// Lifts nested crop / calendar objects to the top level so [_fromJson]
  /// finds their fields. Keys already on the listing win.
  static Map<String, dynamic> _flattenListing(Map<String, dynamic> item) {
    final merged = <String, dynamic>{};
    for (final key in const ['crop', 'calendar', 'crop_calendar', 'schedule']) {
      final nested = item[key];
      if (nested is Map<String, dynamic>) {
        merged.addAll(nested);
      } else if (nested is List && nested.isNotEmpty && nested.first is Map<String, dynamic>) {
        merged.addAll(nested.first as Map<String, dynamic>);
      }
    }
    merged.addAll(item);
    return merged;
  }

  static String? _parseFarmerId(Map<String, dynamic> item) {
    final direct = _nonEmpty(item['farmer_id'] ?? item['farmer_user_id']);
    if (direct != null) return direct;
    final farmer = _mapOf(item['farmer']);
    if (farmer != null) return _nonEmpty(farmer['farmer_id'] ?? farmer['user_id'] ?? farmer['id']);
    final farmFarmer = _mapOf(_mapOf(item['farm'])?['farmer']);
    if (farmFarmer != null) return _nonEmpty(farmFarmer['farmer_id'] ?? farmFarmer['user_id'] ?? farmFarmer['id']);
    // "farmer": 12 (a plain numeric id).
    final raw = _nonEmpty(item['farmer']);
    return (raw != null && int.tryParse(raw) != null) ? raw : null;
  }

  static double? _firstDouble(Map<String, dynamic> json, List<String> keys) {
    for (final key in keys) {
      final v = json[key];
      if (v == null) continue;
      final d = v is num ? v.toDouble() : double.tryParse(v.toString().trim());
      if (d != null && d.isFinite) return d;
    }
    return null;
  }

  static DateTime? _parseDay(dynamic v) {
    final s = _nonEmpty(v);
    if (s == null) return null;
    final d = DateTime.tryParse(s);
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  /// "YYYY-MM" plus an optional "Early/Mid/Late Month" period.
  static DateTime? _parseMonth(dynamic v, String? period) {
    final s = _nonEmpty(v);
    if (s == null) return null;
    final match = RegExp(r'^(\d{4})-(\d{1,2})$').firstMatch(s);
    if (match == null) return _parseDay(s);
    final y = int.parse(match.group(1)!);
    final m = int.parse(match.group(2)!);
    if (m < 1 || m > 12) return null;
    var day = 15;
    if (period != null && period.contains('Early')) day = 5;
    if (period != null && period.contains('Late')) day = 25;
    return DateTime(y, m, day);
  }

  static String? _nonEmpty(dynamic v) {
    if (v == null || v is Map || v is List) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  static Map<String, dynamic>? _mapOf(dynamic v) => v is Map<String, dynamic> ? v : null;

  static String? _parseFarmerName(Map<String, dynamic> json) {
    final direct = _nonEmpty(json['farmer_name'] ?? json['farmer_full_name'] ?? json['seller_name'] ?? json['owner_name']);
    if (direct != null) return direct;
    final flatName = '${_nonEmpty(json['farmer_first_name']) ?? ''} ${_nonEmpty(json['farmer_last_name']) ?? ''}'.trim();
    if (flatName.isNotEmpty) return flatName;

    final farmer = _mapOf(json['farmer']) ?? _mapOf(json['seller']) ?? _mapOf(json['owner']) ?? _mapOf(_mapOf(json['farm'])?['farmer']);
    if (farmer != null) {
      final full = _nonEmpty(farmer['full_name'] ?? farmer['name']);
      if (full != null) return full;
      final first = _nonEmpty(farmer['first_name'] ?? farmer['firstname']) ?? '';
      final last = _nonEmpty(farmer['last_name'] ?? farmer['lastname']) ?? '';
      final joined = '$first $last'.trim();
      if (joined.isNotEmpty) return joined;
      return _nonEmpty(farmer['username']);
    }
    // "farmer" may also be a plain string name (but not a numeric id).
    final raw = _nonEmpty(json['farmer']);
    return (raw != null && int.tryParse(raw) == null) ? raw : null;
  }

  /// The listing's farm: "farm" / "farm_obj", or the farm inside "farmer"
  /// (the /api/farmers/me/ shape: farmer.farm.address).
  static Map<String, dynamic>? _farmOf(Map<String, dynamic> json) =>
      _mapOf(json['farm']) ?? _mapOf(json['farm_obj']) ?? _mapOf(_mapOf(json['farmer'])?['farm']);

  static String? _parseFarmName(Map<String, dynamic> json) {
    final farm = _farmOf(json);
    return _nonEmpty(json['farm_name']) ?? _nonEmpty(farm?['farm_name'] ?? farm?['name']);
  }

  /// Where the farm is, as buyers may see it. Only barangay, town and
  /// province are used: a free-text "address" can hold the street, so it
  /// is never shown. A plain "farm_location" text is the server's own
  /// public label and is used as is.
  static String? _parseFarmLocation(Map<String, dynamic> json) {
    return _nonEmpty(json['farm_location']) ??
        publicPlace(_farmOf(json)) ??
        publicPlace(json['farm_address']) ??
        publicPlace(json);
  }

  /// "Brgy. Balucuc, Apalit, Pampanga" from an address map, for buyers:
  /// never the street or GPS. The parts come from [raw] itself or from its
  /// nested "address" / "farm_location" / "location" object (the farm
  /// endpoints send `{"farm_id": 44, "address": {"barangay": ...,
  /// "municipality_city": ..., "province": ...}}`). The object with the most
  /// parts wins, so parts of two different addresses are never mixed.
  static String? publicPlace(dynamic raw) {
    if (raw is! Map) return null;
    String? part(Map m, List<String> keys) {
      for (final k in keys) {
        final v = _nonEmpty(m[k]);
        if (v != null && v.toLowerCase() != 'null') return v;
      }
      return null;
    }

    String? best;
    var bestCount = 0;
    for (final src in [raw['address'], raw['farm_location'], raw['location'], raw]) {
      if (src is! Map) continue;
      final barangay = part(src, const ['barangay', 'baranggay']);
      final parts = <String>[
        if (barangay != null) 'Brgy. $barangay',
        ?part(src, const ['municipality_city', 'city_municipality', 'municipality', 'city']),
        ?part(src, const ['province']),
      ];
      if (parts.length > bestCount) {
        best = parts.join(', ');
        bestCount = parts.length;
      }
    }
    return best;
  }

  static String? _parsePhotoUrl(Map<String, dynamic> json) {
    String? pick(Map<String, dynamic>? m) {
      if (m == null) return null;
      for (final key in const ['photo_url', 'image_url', 'crop_photo_url', 'thumbnail_url', 'photo', 'image', 'crop_photo', 'thumbnail', 'cover_photo']) {
        final v = m[key];
        if (v is Map<String, dynamic>) {
          final nested = _nonEmpty(v['url'] ?? v['file'] ?? v['image']);
          if (nested != null) return nested;
        }
        final s = _nonEmpty(v);
        if (s != null) return s;
      }
      final photos = m['photos'] ?? m['images'] ?? m['stage_photos'];
      if (photos is List && photos.isNotEmpty) {
        final first = photos.first;
        if (first is Map<String, dynamic>) return pick(first) ?? _nonEmpty(first['url'] ?? first['file']);
        return _nonEmpty(first);
      }
      return null;
    }

    final raw = pick(json) ?? pick(_mapOf(json['crop']));
    if (raw == null) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    // Relative media path from Django, e.g. "/media/crops/1.jpg".
    return '${ApiConstants.baseUrl}${raw.startsWith('/') ? '' : '/'}$raw';
  }

  static Map<String, dynamic> _toListingJson(
      CropData crop, {
        int? farmId,
        int? cropTypeId,
      }) {
    final plantDateStr = crop.plantingDate.toIso8601String().split('T').first;
    final harvestMonthStr = '${crop.harvestDate.year}-${crop.harvestDate.month.toString().padLeft(2, '0')}';
    final harvestPeriodStr = crop.harvestPeriod;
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
      // Crop Calendar Fields
      'planting_date': plantDateStr,
      'expected_harvest_month': harvestMonthStr,
      'harvest_period': harvestPeriodStr,
      'harvest_date': harvestDateStr,
      'expected_harvest_date': harvestDateStr,
      'growth_stage': crop.growthStage,
      'seeds_cost': crop.seedsCost,
      'seed_cost': crop.seedsCost,
      'seeds': crop.seedsCost,
      'fertilizer_cost': crop.fertilizerCost,
      'fertilizers_cost': crop.fertilizerCost,
      'fertilizer': crop.fertilizerCost,
      'labor_cost': crop.laborCost,
      'labor_machinery_cost': crop.laborCost,
      'labor': crop.laborCost,
      'irrigation_cost': crop.irrigationMiscCost,
      'irrigation_misc_cost': crop.irrigationMiscCost,
      'irrigation': crop.irrigationMiscCost,
      'total_opex': crop.totalOpex,
      'opex': crop.totalOpex,
      'opex_cost': crop.totalOpex,
      'opex_breakdown': {
        'seeds_cost': crop.seedsCost,
        'fertilizer_cost': crop.fertilizerCost,
        'labor_cost': crop.laborCost,
        'irrigation_cost': crop.irrigationMiscCost,
        'total_opex': crop.totalOpex,
      },
      'opex_details': {
        'seeds_cost': crop.seedsCost,
        'fertilizer_cost': crop.fertilizerCost,
        'labor_cost': crop.laborCost,
        'irrigation_cost': crop.irrigationMiscCost,
        'total_opex': crop.totalOpex,
      },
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
