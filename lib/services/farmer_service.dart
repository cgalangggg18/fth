import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/buyer_marketplace_models.dart';
import '../models/farmer_chat_model.dart';
import '../models/farmer_listing_model.dart';
import '../models/farmer_order_model.dart';
import 'api_constants.dart';
import 'auth_service.dart';
import 'listing_management_service.dart';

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

  /// Sends with the current token and retries once after a token refresh.
  static Future<http.Response> _send(Future<http.Response> Function() send) =>
      AuthService.sendAuthorized(send).timeout(_timeout);

  static String _loadError(http.Response r, String what) {
    // 401 survives a token refresh only when the session is really gone. A 403
    // can carry a real reason (e.g. account not allowed), so show the server's
    // text; errorFrom falls back to the session message when there is none.
    if (r.statusCode == 401) return 'Your session has expired. Please log in again.';
    return ListingManagementService.errorFrom(r, 'Couldn\'t load $what');
  }

  static String _connectionError(Object e) => e is TimeoutException
      ? 'The server took too long to answer. Please try again.'
      : 'Couldn\'t reach the server. Check your internet connection.';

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
  Future<({bool success, String message, String? listingId})> publishListing({
    required String title,
    required double pricePerKg,
    required bool isActive,
    String? batchNumber,
    String? cropId,
    int? farmId,
    int? cropTypeId,
    double? availableStockKg,
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}');

    final Map<String, dynamic> payload = {
      'title': title.trim(),
      'price_per_kg': double.parse(pricePerKg.toStringAsFixed(2)),
      'is_active': isActive,
      if (batchNumber != null && batchNumber.trim().isNotEmpty) 'batch_number': batchNumber.trim(),
    };

    if (cropId != null && cropId.isNotEmpty) {
      payload['crop_id'] = cropId;
      // Do NOT send available_stock_kg for existing crop, set stock afterwards with PATCH
    } else {
      // Never guess these: a default id would attach the listing to someone
      // else's farm or the wrong crop. Callers must pass the farmer's own ids.
      if (farmId == null || cropTypeId == null) {
        return (success: false, message: 'Choose a farm and crop type before publishing.', listingId: null);
      }
      payload['farm_id'] = farmId;
      payload['crop_type_id'] = cropTypeId;
      payload['available_stock_kg'] = double.parse((availableStockKg ?? 0.0).toStringAsFixed(2));
    }

    debugPrint('POST Publish Listing Payload: ${jsonEncode(payload)}');

    try {
      final response = await _send(
        () => http.post(url, headers: AuthService.authenticatedHeaders, body: jsonEncode(payload)),
      );
      debugPrint('POST Publish Listing Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        String? newId;
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map) newId = (decoded['listing_id'] ?? decoded['id'])?.toString();
        } catch (_) {}
        return (success: true, message: 'Crop listing published to buyer marketplace!', listingId: newId);
      }
      return (
        success: false,
        message: ListingManagementService.errorFrom(response, 'Failed to publish listing.'),
        listingId: null,
      );
    } catch (e) {
      debugPrint('Publish Listing Error: $e');
      return (success: false, message: _connectionError(e), listingId: null);
    }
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
  }) async {
    final result = await updateListingWithMessage(
      listingId,
      title: title,
      batchNumber: batchNumber,
      availableStockKg: availableStockKg,
      pricePerKg: pricePerKg,
      isActive: isActive,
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
  }) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}$listingId/');

    final Map<String, dynamic> payload = {
      if (title != null) 'title': title.trim(),
      if (batchNumber != null) 'batch_number': batchNumber.trim(),
      if (availableStockKg != null) 'available_stock_kg': double.parse(availableStockKg.toStringAsFixed(2)),
      if (pricePerKg != null) 'price_per_kg': double.parse(pricePerKg.toStringAsFixed(2)),
      'is_active': ?isActive,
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
      return (success: false, message: ListingManagementService.errorFrom(response, 'Couldn\'t update the listing.'));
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
        String msg = 'Failed to get upload slot (HTTP ${response.statusCode}).';
        try {
          final Map<String, dynamic> err = jsonDecode(response.body);
          msg = (err['detail'] ?? err['error'] ?? err['message'] ?? msg).toString();
        } catch (_) {}
        return (uploadUrl: null, uploadHeaders: null, uploadToken: null, message: msg);
      }
    } catch (e) {
      return (uploadUrl: null, uploadHeaders: null, uploadToken: null, message: 'Upload slot error: $e');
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
      final bytes = await file.readAsBytes();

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
        return (success: false, message: 'Direct photo upload failed (HTTP ${putResp.statusCode}).');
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
          message: ListingManagementService.errorFrom(attachResp, 'Failed to link crop photo to crop record.'),
        );
      }
    } catch (e) {
      return (success: false, message: 'Error uploading crop photo: $e');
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
      final bytes = await file.readAsBytes();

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
        return (success: false, message: 'Direct stage photo upload failed.');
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
        String msg = 'Failed to upload stage photo (Max 10 photos per stage).';
        try {
          final Map<String, dynamic> err = jsonDecode(attachResp.body);
          msg = (err['detail'] ?? err['error'] ?? err['message'] ?? msg).toString();
        } catch (_) {}
        return (success: false, message: msg);
      }
    } catch (e) {
      return (success: false, message: 'Error uploading stage photo: $e');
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

  // --- IN-APP CHAT ---

  /// GET /api/farmers/conversations/
  Future<List<ConversationModel>> fetchConversations() async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/conversations/');
    try {
      final response = await _send(() => http.get(url, headers: AuthService.authenticatedHeaders));
      if (response.statusCode == 200 || response.statusCode == 201) {
        final rows = _page(jsonDecode(response.body)).rows;
        return rows.whereType<Map>().map((e) => ConversationModel.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    } catch (e) {
      debugPrint('Fetch Conversations Error: $e');
    }
    return [];
  }

  /// Start or get conversation: POST /api/farmers/conversations/
  Future<({String? conversationId, bool isMessagingAvailable, String message})> startConversation(String recipientId) async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/conversations/');
    try {
      final response = await _send(
        () => http.post(
          url,
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode({'recipient_id': int.tryParse(recipientId) ?? recipientId}),
        ),
      );

      if (response.statusCode == 403) {
        return (conversationId: null, isMessagingAvailable: false, message: 'Messaging is unavailable.');
      }

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        final String? id = decoded is Map ? (decoded['id'] ?? decoded['conversation_id'])?.toString() : null;
        return (conversationId: id, isMessagingAvailable: true, message: 'Conversation ready.');
      }
      return (
        conversationId: null,
        isMessagingAvailable: true,
        message: ListingManagementService.errorFrom(response, 'Unable to start conversation.'),
      );
    } catch (e) {
      debugPrint('Start Conversation Error: $e');
    }
    return (conversationId: null, isMessagingAvailable: true, message: 'Unable to start conversation.');
  }

  /// GET `/api/farmers/conversations/{id}/messages/?after=<id>`
  Future<({List<ChatMessageModel> messages, bool isMessagingAvailable})> fetchMessages(String conversationId, {String? afterId}) async {
    var uriStr = '${ApiConstants.baseUrl}/api/farmers/conversations/$conversationId/messages/';
    if (afterId != null && afterId.isNotEmpty) {
      uriStr += '?after=$afterId';
    }

    try {
      final response = await _send(
        () => http.get(Uri.parse(uriStr), headers: AuthService.authenticatedHeaders),
      );

      if (response.statusCode == 403) {
        return (messages: <ChatMessageModel>[], isMessagingAvailable: false);
      }

      if (response.statusCode == 200 || response.statusCode == 201) {
        final rows = _page(jsonDecode(response.body)).rows;
        final me = AuthService.currentUserData;
        final currentUserId = (me?['user_id'] ?? me?['id'] ?? '').toString();

        final items = rows
            .whereType<Map>()
            .map((e) => ChatMessageModel.fromJson(Map<String, dynamic>.from(e), currentUserId))
            .toList();

        return (messages: items, isMessagingAvailable: true);
      }
    } catch (e) {
      debugPrint('Fetch Messages Error: $e');
    }

    return (messages: <ChatMessageModel>[], isMessagingAvailable: true);
  }

  /// Send Message with optional image attachments (max 5)
  Future<bool> sendMessage(String conversationId, String bodyText, List<String> imagePaths) async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/conversations/$conversationId/messages/');

    List<String> uploadedUrls = [];
    if (imagePaths.isNotEmpty) {
      for (int i = 0; i < imagePaths.length && i < 5; i++) {
        final path = imagePaths[i];
        if (File(path).existsSync()) {
          final slot = await uploadCropPhoto(cropId: 'chat_temp', localPath: path);
          if (slot.success) uploadedUrls.add(path);
        }
      }
    }

    final payload = {
      'body': bodyText.trim(),
      if (uploadedUrls.isNotEmpty) 'image_urls': uploadedUrls,
    };

    try {
      final response = await _send(
        () => http.post(url, headers: AuthService.authenticatedHeaders, body: jsonEncode(payload)),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        return true;
      }
    } catch (e) {
      debugPrint('Send Message Error: $e');
    }
    return false;
  }
}
