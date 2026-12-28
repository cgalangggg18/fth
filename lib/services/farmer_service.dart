import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/buyer_marketplace_models.dart';
import '../models/farmer_listing_model.dart';
import '../models/farmer_order_model.dart';
import '../utils/custom_crop.dart';
import '../utils/photo_privacy.dart';
import 'api_constants.dart';
import 'api_errors.dart';
import 'auth_service.dart';

class FarmerService {
  static final FarmerService _instance = FarmerService._internal();
  factory FarmerService() => _instance;
  FarmerService._internal();

  static const Duration _timeout = Duration(seconds: 15);

  /// Why the last [fetchFarmerListings] call failed, or null if it succeeded.
  /// Lets callers tell "no listings yet" apart from "couldn't load listings".
  String? lastListingsError;

  /// Why the last [fetchFarmerOrders] call failed, or null if it succeeded.
  String? lastOrdersError;

  /// How many order rows the last [fetchFarmerOrders] call could not read.
  int lastOrdersSkipped = 0;

  /// The server's message for the last failed [updateListing], or null.
  String? lastUpdateListingError;

  /// Longer wait for requests that add something: the free server needs up
  /// to a minute to wake, and giving up early invites a duplicate.
  static const Duration _createTimeout = Duration(seconds: 45);

  /// Ids of every listing seen in a listings answer. A publish that timed
  /// out is looked up among the listings that are NOT in here.
  static final Set<String> _seenListingIds = <String>{};

  /// Sends with the current token and retries once after a token refresh.
  static Future<http.Response> _send(Future<http.Response> Function() send, {Duration timeout = _timeout}) =>
      AuthService.sendAuthorized(send).timeout(timeout);

  static String _loadError(http.Response r, String what) {
    // 401 survives a token refresh only when the session is really gone. A 403
    // can carry a real reason (e.g. account not allowed), so show the server's
    // text; ApiErrors falls back to the session message when there is none.
    return ApiErrors.fromResponse(r, 'Couldn\'t load $what');
  }

  /// True when the server's error body has a message for [field].
  static bool _hasFieldError(http.Response r, String field) {
    try {
      final decoded = jsonDecode(r.body);
      return decoded is Map && decoded[field] != null;
    } catch (_) {
      return false;
    }
  }

  static String _connectionError(Object e) => ApiErrors.fromException(e);

  /// Splits a plain list or a `{count, next, previous, results}` envelope
  /// into rows and paging info.
  static ({List rows, int? count, String? next, String? previous}) _page(dynamic decoded) {
    if (decoded is List) return (rows: decoded, count: decoded.length, next: null, previous: null);
    if (decoded is Map) {
      final rows = decoded['results'] ?? decoded['data'] ?? decoded['orders'] ?? decoded['listings'];
      final next = decoded['next']?.toString();
      final previous = decoded['previous']?.toString();
      return (
        rows: rows is List ? rows : const [],
        count: decoded['count'] is int ? decoded['count'] as int : null,
        next: (next == null || next.isEmpty || next == 'null') ? null : next,
        previous: (previous == null || previous.isEmpty || previous == 'null') ? null : previous,
      );
    }
    return (rows: const [], count: null, next: null, previous: null);
  }

  // --- LISTINGS ---

  /// GET /api/farmers/listings/ (the server currently answers with a plain
  /// list). Sets [lastListingsError] on failure.
  Future<PaginatedResult<FarmerListingModel>> fetchFarmerListings({int limit = 20, int offset = 0}) async {
    final result = await fetchFarmerListingsResult(limit: limit, offset: offset);
    lastListingsError = result.error;
    return result.page;
  }

  /// Like [fetchFarmerListings] but returns the error with the page, so
  /// parallel callers never read each other's error.
  Future<({PaginatedResult<FarmerListingModel> page, String? error})> fetchFarmerListingsResult({
    int limit = 20,
    int offset = 0,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}?limit=$limit&offset=$offset');
    final empty = PaginatedResult<FarmerListingModel>(count: 0, results: []);
    try {
      final response = await _send(() => http.get(url, headers: AuthService.authenticatedHeaders));
      debugPrint('GET Farmer Listings Status: ${response.statusCode}');
      if (response.statusCode != 200) {
        return (page: empty, error: _loadError(response, 'your listings.'));
      }

      final page = _page(jsonDecode(response.body));
      final items = <FarmerListingModel>[];
      for (final row in page.rows) {
        if (row is! Map) continue;
        try {
          items.add(FarmerListingModel.fromJson(Map<String, dynamic>.from(row)));
        } catch (e) {
          debugPrint('Skipped unreadable listing row: $e');
        }
      }
      _seenListingIds.addAll(items.map((l) => l.listingId));
      return (
        page: PaginatedResult(
          count: page.count ?? items.length,
          next: page.next,
          previous: page.previous,
          results: items,
        ),
        error: null,
      );
    } catch (e) {
      debugPrint('GET Farmer Listings Error: $e');
      return (page: empty, error: _connectionError(e));
    }
  }

  /// POST /api/farmers/listings/
  ///
  /// A new crop needs [farmId] and an existing [cropTypeId]. For a crop that
  /// is not in the crop type list, pass its [cropName] instead: servers with
  /// custom crop support add it; today's server refuses it, and the message
  /// says so.
  Future<({bool success, String message, String? listingId})> publishListing({
    required String title,
    required double pricePerKg,
    required bool isActive,
    String? batchNumber,
    String? cropId,
    int? farmId,
    int? cropTypeId,
    String? cropName,
    double? availableStockKg,
    bool farmerDelivers = false,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}');

    final Map<String, dynamic> payload = {
      'title': title.trim(),
      'price_per_kg': double.parse(pricePerKg.toStringAsFixed(2)),
      'is_active': isActive,
      'farmer_delivers': farmerDelivers,
      if (batchNumber != null && batchNumber.trim().isNotEmpty) 'batch_number': batchNumber.trim(),
    };

    final existingCrop = cropId != null && cropId.isNotEmpty;
    // The typed crop name, used only for a new crop without a crop type id.
    final newCropName = (existingCrop || cropTypeId != null) ? '' : CustomCrop.tidyName(cropName);

    if (existingCrop) {
      payload['crop_id'] = cropId;
      // Do NOT send available_stock_kg for existing crop, set stock afterwards with PATCH
    } else {
      // Never guess these: a default id would attach the listing to someone
      // else's farm or the wrong crop. Callers must pass the farmer's own ids.
      if (farmId == null || (cropTypeId == null && newCropName.isEmpty)) {
        return (success: false, message: 'Choose a farm and crop type before publishing.', listingId: null);
      }
      payload['farm_id'] = farmId;
      if (cropTypeId != null) {
        payload['crop_type_id'] = cropTypeId;
      } else {
        payload['crop_name'] = newCropName;
      }
      payload['available_stock_kg'] = double.parse((availableStockKg ?? 0.0).toStringAsFixed(2));
    }

    debugPrint('POST Publish Listing Payload: ${jsonEncode(payload)}');

    try {
      final response = await _send(
        () => http.post(url, headers: AuthService.authenticatedHeaders, body: jsonEncode(payload)),
        timeout: _createTimeout,
      );
      debugPrint('POST Publish Listing Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        String? newId;
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map) newId = (decoded['listing_id'] ?? decoded['id'])?.toString();
        } catch (_) {}
        if (newId != null) _seenListingIds.add(newId);
        return (success: true, message: 'Crop listing published to buyer marketplace!', listingId: newId);
      }
      // Today's server only takes crop types from its list, so it refuses a
      // typed crop name. Explain that plainly (a server that does support
      // crop names explains its own "crop_name" errors).
      if (newCropName.isNotEmpty && response.statusCode == 400 && !_hasFieldError(response, 'crop_name')) {
        return (
          success: false,
          message: '"$newCropName" isn\'t in the crop list yet, so it can\'t be published. '
              'Pick the closest crop type, or ask the FTH admin to add this crop.',
          listingId: null,
        );
      }
      return (
        success: false,
        message: ApiErrors.fromResponse(response, 'Couldn\'t publish the listing.'),
        listingId: null,
      );
    } on TimeoutException {
      // The server may have saved the listing and only the answer was slow.
      // Publishing again would then show buyers the same crop twice, so look
      // for it first.
      debugPrint('Publish Listing timed out; checking whether it was saved.');
      final savedId = await _findNewListing(
        title: title.trim(),
        pricePerKg: pricePerKg,
        cropId: existingCrop ? cropId : null,
        farmId: existingCrop ? null : farmId,
      );
      if (savedId != null) {
        return (success: true, message: 'Crop listing published to buyer marketplace!', listingId: savedId);
      }
      return (success: false, message: ApiErrors.maybeNotSaved, listingId: null);
    } catch (e) {
      debugPrint('Publish Listing Error: $e');
      return (success: false, message: _connectionError(e), listingId: null);
    }
  }

  /// After a publish that timed out: reloads the listings and returns the id
  /// of a listing that was not there before and matches what was sent, or
  /// null when there is none (or the list couldn't be loaded).
  Future<String?> _findNewListing({
    required String title,
    required double pricePerKg,
    String? cropId,
    int? farmId,
  }) async {
    final idsBefore = Set<String>.of(_seenListingIds);
    final reloaded = await fetchFarmerListingsResult(limit: 100);
    if (reloaded.error != null) return null;
    for (final listing in reloaded.page.results) {
      if (idsBefore.contains(listing.listingId)) continue;
      final sameTitle = listing.title.trim().toLowerCase() == title.toLowerCase();
      final samePrice = (listing.pricePerKg - pricePerKg).abs() < 0.005;
      final sameCrop = cropId == null || listing.cropId == cropId;
      final sameFarm = farmId == null || listing.farmId == null || listing.farmId == farmId;
      if (sameTitle && samePrice && sameCrop && sameFarm) return listing.listingId;
    }
    return null;
  }

  /// PATCH /api/farmers/listings/{listing_id}/. Returns true on success; on
  /// failure the server's message is in [lastUpdateListingError].
  Future<bool> updateListing(
    String listingId, {
    String? title,
    String? batchNumber,
    double? availableStockKg,
    double? pricePerKg,
    bool? isActive,
    bool? farmerDelivers,
  }) async {
    final result = await updateListingWithMessage(
      listingId,
      title: title,
      batchNumber: batchNumber,
      availableStockKg: availableStockKg,
      pricePerKg: pricePerKg,
      isActive: isActive,
      farmerDelivers: farmerDelivers,
    );
    lastUpdateListingError = result.success ? null : result.message;
    return result.success;
  }

  /// Same PATCH as [updateListing], returning a message safe to show.
  Future<({bool success, String message})> updateListingWithMessage(
    String listingId, {
    String? title,
    String? batchNumber,
    double? availableStockKg,
    double? pricePerKg,
    bool? isActive,
    bool? farmerDelivers,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}$listingId/');

    final Map<String, dynamic> payload = {
      if (title != null) 'title': title.trim(),
      if (batchNumber != null) 'batch_number': batchNumber.trim(),
      if (availableStockKg != null) 'available_stock_kg': double.parse(availableStockKg.toStringAsFixed(2)),
      if (pricePerKg != null) 'price_per_kg': double.parse(pricePerKg.toStringAsFixed(2)),
      'is_active': ?isActive,
      'farmer_delivers': ?farmerDelivers,
    };

    debugPrint('PATCH Listing $listingId: ${jsonEncode(payload)}');

    try {
      final response = await _send(
        () => http.patch(url, headers: AuthService.authenticatedHeaders, body: jsonEncode(payload)),
      );
      debugPrint('PATCH Listing Status: ${response.statusCode}');
      if (response.statusCode == 200 || response.statusCode == 201 || response.statusCode == 204) {
        return (success: true, message: 'Listing updated.');
      }
      return (success: false, message: ApiErrors.fromResponse(response, 'Couldn\'t update the listing.'));
    } catch (e) {
      debugPrint('PATCH Listing Error: $e');
      return (success: false, message: _connectionError(e));
    }
  }

  // --- V2 PRESIGNED PHOTO UPLOADS PIPELINE ---

  /// Request presigned URL slot: POST /api/farmers/v2/uploads/
  Future<({String? uploadUrl, Map<String, String>? uploadHeaders, String? uploadToken, String? message})> _requestPresignedUploadSlot({
    required String purpose, // crop_photo or stage_photo
    required int bytesSize,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/v2/uploads/');
    final payload = {
      'purpose': purpose,
      'content_type': 'image/jpeg',
      'size': bytesSize,
    };

    try {
      final response = await _send(
        () => http.post(url, headers: AuthService.authenticatedHeaders, body: jsonEncode(payload)),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final Map<String, dynamic> decoded = jsonDecode(response.body);
        final String? uploadUrl = (decoded['upload_url'] ?? decoded['url'])?.toString();
        final String? token = (decoded['upload_token'] ?? decoded['token'] ?? decoded['id'])?.toString();

        Map<String, String> headers = {'Content-Type': 'image/jpeg'};
        if (decoded['upload_headers'] is Map) {
          (decoded['upload_headers'] as Map).forEach((k, v) => headers[k.toString()] = v.toString());
        }

        return (uploadUrl: uploadUrl, uploadHeaders: headers, uploadToken: token, message: null);
      } else {
        final msg = ApiErrors.fromResponse(response, 'Couldn\'t start the photo upload.');
        return (uploadUrl: null, uploadHeaders: null, uploadToken: null, message: msg);
      }
    } catch (e) {
      debugPrint('Upload slot error: $e');
      return (uploadUrl: null, uploadHeaders: null, uploadToken: null, message: _connectionError(e));
    }
  }

  /// Upload Crop Photo: Presigned slot -> Direct PUT raw bytes -> PUT /api/farmers/v2/crops/{crop_id}/photo/
  Future<({bool success, String message})> uploadCropPhoto({
    required String cropId,
    required String localPath,
  }) async {
    try {
      final File file = File(localPath);
      if (!file.existsSync()) {
        return (success: false, message: 'Photo file not found on local storage.');
      }
      // Buyers get this file, so the camera's GPS position is removed first.
      // Done before the size check: the upload slot is tied to the exact size.
      final bytes = removePhotoLocation(await file.readAsBytes());

      if (bytes.length > 5242880) {
        return (success: false, message: 'Photo file size exceeds maximum limit of 5 MB.');
      }

      final slot = await _requestPresignedUploadSlot(purpose: 'crop_photo', bytesSize: bytes.length);
      if (slot.uploadUrl == null || slot.uploadToken == null) {
        return (success: false, message: slot.message ?? 'Unable to acquire upload URL.');
      }

      // Direct PUT raw bytes to upload_url (no Auth header)
      final putResp = await http.put(
        Uri.parse(slot.uploadUrl!),
        headers: slot.uploadHeaders ?? {'Content-Type': 'image/jpeg'},
        body: bytes,
      ).timeout(const Duration(seconds: 25));

      if (putResp.statusCode != 200 && putResp.statusCode != 201) {
        debugPrint('Crop photo PUT failed: HTTP ${putResp.statusCode}');
        return (success: false, message: 'The photo couldn\'t be uploaded. Please try again.');
      }

      // Attach token to crop
      final attachUrl = Uri.parse('${ApiConstants.baseUrl}/api/farmers/v2/crops/$cropId/photo/');
      final attachResp = await _send(
        () => http.put(
          attachUrl,
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode({'upload_token': slot.uploadToken}),
        ),
      );

      if (attachResp.statusCode == 200 || attachResp.statusCode == 201) {
        return (success: true, message: 'Crop photo updated successfully!');
      } else {
        return (
          success: false,
          message: ApiErrors.fromResponse(attachResp, 'The photo was uploaded but couldn\'t be added to the crop.'),
        );
      }
    } catch (e) {
      debugPrint('Error uploading crop photo: $e');
      return (success: false, message: _connectionError(e));
    }
  }

  /// Upload Growth Stage Photo: Presigned slot -> Direct PUT -> POST /api/farmers/v2/crops/{crop_id}/stage-photos/
  Future<({bool success, String message})> uploadStagePhoto({
    required String cropId,
    required String localPath,
    required String stage, // land_preparation, planting, growing, harvesting, packing
    required String takenOn, // YYYY-MM-DD
    required String caption,
  }) async {
    try {
      final File file = File(localPath);
      if (!file.existsSync()) {
        return (success: false, message: 'Photo file not found.');
      }
      // Buyers get this file, so the camera's GPS position is removed first.
      final bytes = removePhotoLocation(await file.readAsBytes());

      if (bytes.length > 5242880) {
        return (success: false, message: 'Photo file size exceeds maximum limit of 5 MB.');
      }

      final slot = await _requestPresignedUploadSlot(purpose: 'stage_photo', bytesSize: bytes.length);
      if (slot.uploadUrl == null || slot.uploadToken == null) {
        return (success: false, message: slot.message ?? 'Unable to acquire stage upload URL.');
      }

      // Direct PUT raw bytes
      final putResp = await http.put(
        Uri.parse(slot.uploadUrl!),
        headers: slot.uploadHeaders ?? {'Content-Type': 'image/jpeg'},
        body: bytes,
      ).timeout(const Duration(seconds: 25));

      if (putResp.statusCode != 200 && putResp.statusCode != 201) {
        debugPrint('Stage photo PUT failed: HTTP ${putResp.statusCode}');
        return (success: false, message: 'The photo couldn\'t be uploaded. Please try again.');
      }

      // Attach stage photo token
      final attachUrl = Uri.parse('${ApiConstants.baseUrl}/api/farmers/v2/crops/$cropId/stage-photos/');
      final attachResp = await _send(
        () => http.post(
          attachUrl,
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode({
            'upload_token': slot.uploadToken,
            'stage': stage,
            'taken_on': takenOn,
            'caption': caption.trim(),
          }),
        ),
      );

      if (attachResp.statusCode == 200 || attachResp.statusCode == 201) {
        return (success: true, message: 'Stage photo uploaded successfully!');
      } else {
        return (
          success: false,
          message: ApiErrors.fromResponse(
            attachResp,
            'Couldn\'t save the stage photo. A stage can hold up to 10 photos.',
          ),
        );
      }
    } catch (e) {
      debugPrint('Error uploading stage photo: $e');
      return (success: false, message: _connectionError(e));
    }
  }

  /// Delete Stage Photo: DELETE /api/farmers/v2/crops/{crop_id}/stage-photos/{photo_id}/
  Future<bool> deleteStagePhoto(String cropId, String photoId) async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/v2/crops/$cropId/stage-photos/$photoId/');
    try {
      final response = await _send(() => http.delete(url, headers: AuthService.authenticatedHeaders));
      if (response.statusCode == 200 || response.statusCode == 204) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  // --- FARMER ORDERS ---
  // GET only: farmers can't accept/reject/fulfil orders through the API and
  // there is no farmer order detail route. The server currently answers with
  // a plain list; a paginated envelope is handled too.

  /// GET /api/farmers/orders/. Sets [lastOrdersError] and [lastOrdersSkipped].
  Future<PaginatedResult<FarmerOrderModel>> fetchFarmerOrders({int limit = 20, int offset = 0}) async {
    final result = await fetchFarmerOrdersResult(limit: limit, offset: offset);
    lastOrdersError = result.error;
    lastOrdersSkipped = result.skipped;
    return result.page;
  }

  /// Like [fetchFarmerOrders] but returns the error with the page. Pass
  /// [pageUrl] (a `next` link from the previous page) to follow pagination.
  Future<({PaginatedResult<FarmerOrderModel> page, String? error, int skipped})> fetchFarmerOrdersResult({
    int limit = 20,
    int offset = 0,
    String? pageUrl,
  }) async {
    final url = pageUrl != null && pageUrl.startsWith('http')
        ? Uri.parse(pageUrl)
        : Uri.parse('${ApiConstants.baseUrl}/api/farmers/orders/?limit=$limit&offset=$offset');
    final empty = PaginatedResult<FarmerOrderModel>(count: 0, results: []);
    try {
      final response = await _send(() => http.get(url, headers: AuthService.authenticatedHeaders));
      debugPrint('GET Farmer Orders Status: ${response.statusCode}');
      if (response.statusCode != 200) {
        return (page: empty, error: _loadError(response, 'your orders.'), skipped: 0);
      }

      final page = _page(jsonDecode(response.body));
      final items = <FarmerOrderModel>[];
      var skipped = 0;
      for (final row in page.rows) {
        // One unreadable row must not drop the whole page.
        try {
          items.add(FarmerOrderModel.fromJson(Map<String, dynamic>.from(row as Map)));
        } catch (e) {
          skipped++;
          debugPrint('Skipped unreadable order row: $e');
        }
      }
      return (
        page: PaginatedResult(
          count: page.count ?? items.length,
          next: page.next,
          previous: page.previous,
          results: items,
        ),
        error: null,
        skipped: skipped,
      );
    } catch (e) {
      debugPrint('GET Farmer Orders Error: $e');
      return (page: empty, error: _connectionError(e), skipped: 0);
    }
  }

  // --- v3 ORDERS (/api/farmers/v3/orders/) ---
  // Buyers propose v3 Orders at an Agreed Price; the Farmer accepts (with a
  // Pickup Date) or declines. Old v1/v2 orders above stay read-only.

  /// Every v3 Order on the farmer's Listings, newest first. Follows the
  /// server's pages up to [maxOrders].
  Future<({List<FarmerOrderModel> orders, String? error})> fetchV3Orders({int maxOrders = 300}) async {
    final orders = <FarmerOrderModel>[];
    String? next = '${ApiConstants.baseUrl}/api/farmers/v3/orders/?limit=100';
    try {
      while (next != null && orders.length < maxOrders) {
        final url = Uri.parse(next);
        final response = await _send(() => http.get(url, headers: AuthService.authenticatedHeaders));
        if (response.statusCode != 200) {
          return (orders: orders, error: _loadError(response, 'your new orders.'));
        }
        final page = _page(jsonDecode(utf8.decode(response.bodyBytes)));
        for (final row in page.rows) {
          if (row is! Map) continue;
          try {
            orders.add(FarmerOrderModel.fromJson(Map<String, dynamic>.from(row)));
          } catch (e) {
            debugPrint('Skipped unreadable v3 order row: $e');
          }
        }
        next = page.next != null && page.next!.startsWith('http') ? page.next : null;
      }
      return (orders: orders, error: null);
    } catch (e) {
      debugPrint('GET v3 orders failed: ${e.runtimeType}');
      return (orders: orders, error: _connectionError(e));
    }
  }

  /// GET v3/orders/{id}/photo/: a link (valid 5 minutes) to the photo taken
  /// when the order arrived, whoever carried it.
  Future<({String? url, String? error})> arrivalPhotoUrl(String orderId) async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/v3/orders/$orderId/photo/');
    try {
      final response = await _send(() => http.get(url, headers: AuthService.authenticatedHeaders));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map && decoded['url'] is String) return (url: decoded['url'] as String, error: null);
      }
      return (url: null, error: ApiErrors.fromResponse(response, 'Couldn\'t load the arrival photo.'));
    } catch (e) {
      debugPrint('GET arrival photo failed: ${e.runtimeType}');
      return (url: null, error: _connectionError(e));
    }
  }

  /// POST v3/orders/{id}/{action}/. Returns the updated Order, or the
  /// server's reason it was refused.
  Future<({FarmerOrderModel? order, String? error})> _v3Action(
    String orderId,
    String action, {
    Map<String, dynamic>? body,
    required String failed,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/v3/orders/$orderId/$action/');
    try {
      final response = await _send(
        () => http.post(url, headers: AuthService.authenticatedHeaders, body: body == null ? null : jsonEncode(body)),
      );
      debugPrint('POST v3 order $action: ${response.statusCode}');
      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map) {
          return (order: FarmerOrderModel.fromJson(Map<String, dynamic>.from(decoded)), error: null);
        }
        return (order: null, error: null);
      }
      return (order: null, error: ApiErrors.fromResponse(response, failed));
    } catch (e) {
      debugPrint('POST v3 order $action failed: ${e.runtimeType}');
      return (order: null, error: _connectionError(e));
    }
  }

  /// Accepts a Proposed Order with its Pickup Date (today or later; for a
  /// Preorder, inside the harvesting window). Stock is held from now on.
  Future<({FarmerOrderModel? order, String? error})> acceptV3Order(String orderId, DateTime pickupDate) {
    final day = '${pickupDate.year.toString().padLeft(4, '0')}-'
        '${pickupDate.month.toString().padLeft(2, '0')}-${pickupDate.day.toString().padLeft(2, '0')}';
    return _v3Action(orderId, 'accept', body: {'pickup_date': day}, failed: 'Couldn\'t accept the order.');
  }

  /// Shared pickup (capstone ticket 12): the Farmer is open to sharing a
  /// pickup with nearby Farms. Only an Accepted Order a Mover carries.
  Future<({FarmerOrderModel? order, String? error})> setSharedPickup(String orderId, bool open) async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/v3/orders/$orderId/shared-pickup/');
    try {
      final response = await _send(
        () => http.put(url, headers: AuthService.authenticatedHeaders, body: jsonEncode({'open_to_shared_pickup': open})),
      );
      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map) return (order: FarmerOrderModel.fromJson(Map<String, dynamic>.from(decoded)), error: null);
        return (order: null, error: null);
      }
      return (order: null, error: ApiErrors.fromResponse(response, 'Couldn\'t change shared pickup.'));
    } catch (e) {
      debugPrint('PUT shared-pickup failed: ${e.runtimeType}');
      return (order: null, error: _connectionError(e));
    }
  }

  /// Declines a Proposed Order. The Buyer sees [reason].
  Future<({FarmerOrderModel? order, String? error})> declineV3Order(String orderId, {String reason = ''}) {
    return _v3Action(orderId, 'decline', body: {'reason': reason.trim()}, failed: 'Couldn\'t decline the order.');
  }

  /// Farmer delivers: the Farmer set off with the produce. Buyer Pickup: the
  /// Buyer collected it, and is now asked to pay.
  Future<({FarmerOrderModel? order, String? error})> markV3PickedUp(String orderId) {
    return _v3Action(orderId, 'picked-up', failed: 'Couldn\'t mark the order as picked up.');
  }

  /// Farmer delivers: the produce reached the Buyer. A photo is required:
  /// asks for an upload slot, uploads [localPath], then marks it Arrived.
  /// The Buyer is then asked to pay.
  Future<({FarmerOrderModel? order, String? error})> markV3Arrived(String orderId, String localPath) async {
    try {
      final file = File(localPath);
      if (!file.existsSync()) return (order: null, error: 'The photo file could not be found.');
      // The Buyer sees this photo, so the camera's GPS position is removed.
      final bytes = removePhotoLocation(await file.readAsBytes());
      if (bytes.length > 5242880) return (order: null, error: 'The photo must be 5 MB or smaller.');
      final lower = localPath.toLowerCase();
      final contentType = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';

      final slotUrl = Uri.parse('${ApiConstants.baseUrl}/api/farmers/v3/orders/$orderId/photo-slot/');
      final slotResponse = await _send(
        () => http.post(
          slotUrl,
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode({'content_type': contentType, 'size': bytes.length}),
        ),
      );
      if (slotResponse.statusCode != 200) {
        return (order: null, error: ApiErrors.fromResponse(slotResponse, 'Couldn\'t start the photo upload.'));
      }
      final slot = jsonDecode(slotResponse.body);
      final uploadUrl = slot is Map ? slot['upload_url']?.toString() : null;
      final token = slot is Map ? slot['upload_token']?.toString() : null;
      if (uploadUrl == null || token == null) {
        return (order: null, error: 'The server did not give a place to upload the photo.');
      }
      final headers = <String, String>{'Content-Type': contentType};
      if (slot['upload_headers'] is Map) {
        (slot['upload_headers'] as Map).forEach((k, v) => headers[k.toString()] = v.toString());
      }
      final put = await http.put(Uri.parse(uploadUrl), headers: headers, body: bytes).timeout(const Duration(seconds: 60));
      if (put.statusCode != 200 && put.statusCode != 201) {
        debugPrint('Arrival photo PUT failed: HTTP ${put.statusCode}');
        return (order: null, error: 'The photo couldn\'t be uploaded. Please try again.');
      }
      return _v3Action(orderId, 'arrived', body: {'photo': token}, failed: 'Couldn\'t mark the order as arrived.');
    } catch (e) {
      debugPrint('Arrival photo failed: ${e.runtimeType}');
      return (order: null, error: _connectionError(e));
    }
  }

  // --- IN-APP CHAT ---
  // Chat with buyers lives in ConversationService.farmer
  // (lib/services/conversation_service.dart), shared with bulk buyers. The
  // inbox and unread count are FarmerMessagesController
  // (lib/screens/farmer_dashboard/farmer_messages_screen.dart).
}
