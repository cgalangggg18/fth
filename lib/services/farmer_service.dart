import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/buyer_marketplace_models.dart';
import '../models/farmer_chat_model.dart';
import '../models/farmer_listing_model.dart';
import '../models/farmer_order_model.dart';
import '../models/notification_model.dart';
import 'api_constants.dart';
import 'auth_service.dart';

class FarmerService {
  static final FarmerService _instance = FarmerService._internal();
  factory FarmerService() => _instance;
  FarmerService._internal();

  /// GET /api/farmers/listings/?limit=20
  Future<PaginatedResult<FarmerListingModel>> fetchFarmerListings({int limit = 20, int offset = 0}) async {
    final url = Uri.parse('${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}?limit=$limit&offset=$offset');
    debugPrint('GET Farmer Listings: $url');

    try {
      final response = await http.get(url, headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 15));
      debugPrint('GET Farmer Listings Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final count = (decoded['count'] is int) ? decoded['count'] as int : 0;
          final next = decoded['next']?.toString();
          final previous = decoded['previous']?.toString();

          List resultsList = decoded['results'] is List ? decoded['results'] as List : [];
          final items = resultsList
              .map((e) => FarmerListingModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();

          return PaginatedResult(count: count, next: next, previous: previous, results: items);
        } else if (decoded is List) {
          final items = decoded
              .map((e) => FarmerListingModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          return PaginatedResult(count: items.length, results: items);
        }
      }
    } catch (e) {
      debugPrint('GET Farmer Listings Error: $e');
    }

    return PaginatedResult(count: 0, results: []);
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
      payload['farm_id'] = farmId ?? 1;
      payload['crop_type_id'] = cropTypeId ?? 1;
      payload['available_stock_kg'] = double.parse((availableStockKg ?? 0.0).toStringAsFixed(2));
    }

    debugPrint('POST Publish Listing Payload: ${jsonEncode(payload)}');

    try {
      final response = await http.post(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 15));

      debugPrint('POST Publish Listing Status: ${response.statusCode}');
      debugPrint('POST Publish Listing Body: ${response.body}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        String? newId;
        try {
          final decoded = jsonDecode(response.body);
          newId = (decoded['listing_id'] ?? decoded['id'])?.toString();
        } catch (_) {}

        return (success: true, message: 'Crop listing published to buyer marketplace!', listingId: newId);
      } else {
        String errMessage = 'Failed to publish listing.';
        try {
          final Map<String, dynamic> decoded = jsonDecode(response.body);
          errMessage = (decoded['detail'] ?? decoded['message'] ?? decoded['error'] ?? response.body).toString();
        } catch (_) {}
        return (success: false, message: errMessage, listingId: null);
      }
    } catch (e) {
      debugPrint('Publish Listing Error: $e');
      return (success: false, message: 'Connection error while publishing listing.', listingId: null);
    }
  }

  /// PATCH /api/farmers/listings/{listing_id}/
  Future<bool> updateListing(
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
      if (isActive != null) 'is_active': isActive,
    };

    debugPrint('PATCH Listing $listingId: ${jsonEncode(payload)}');

    try {
      final response = await http.patch(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 15));

      debugPrint('PATCH Listing Status: ${response.statusCode}');
      if (response.statusCode == 200 || response.statusCode == 201 || response.statusCode == 204) {
        return true;
      }
    } catch (e) {
      debugPrint('PATCH Listing Error: $e');
    }
    return false;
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
      final response = await http.post(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 15));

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
      final attachResp = await http.put(
        attachUrl,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode({'upload_token': slot.uploadToken}),
      ).timeout(const Duration(seconds: 15));

      if (attachResp.statusCode == 200 || attachResp.statusCode == 201) {
        return (success: true, message: 'Crop photo updated successfully!');
      } else {
        return (success: false, message: 'Failed to link crop photo to crop record.');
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
      final attachResp = await http.post(
        attachUrl,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode({
          'upload_token': slot.uploadToken,
          'stage': stage,
          'taken_on': takenOn,
          'caption': caption.trim(),
        }),
      ).timeout(const Duration(seconds: 15));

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
      final response = await http.delete(url, headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200 || response.statusCode == 204) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  // --- FARMER ORDERS ---

  /// GET /api/farmers/orders/?limit=20
  Future<PaginatedResult<FarmerOrderModel>> fetchFarmerOrders({int limit = 20, int offset = 0}) async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/orders/?limit=$limit&offset=$offset');
    debugPrint('GET Farmer Orders: $url');

    try {
      final response = await http.get(url, headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 15));
      debugPrint('GET Farmer Orders Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final count = (decoded['count'] is int) ? decoded['count'] as int : 0;
          final next = decoded['next']?.toString();
          final previous = decoded['previous']?.toString();

          List resultsList = decoded['results'] is List ? decoded['results'] as List : [];
          final items = resultsList
              .map((e) => FarmerOrderModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();

          return PaginatedResult(count: count, next: next, previous: previous, results: items);
        } else if (decoded is List) {
          final items = decoded
              .map((e) => FarmerOrderModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          return PaginatedResult(count: items.length, results: items);
        }
      }
    } catch (e) {
      debugPrint('GET Farmer Orders Error: $e');
    }

    return PaginatedResult(count: 0, results: []);
  }

  // --- IN-APP CHAT ---

  /// GET /api/farmers/conversations/
  Future<List<ConversationModel>> fetchConversations() async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/conversations/');
    try {
      final response = await http.get(url, headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        List list = decoded is List ? decoded : (decoded['results'] ?? []);
        return list.map((e) => ConversationModel.fromJson(Map<String, dynamic>.from(e))).toList();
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
      final response = await http.post(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode({'recipient_id': recipientId}),
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 403) {
        return (conversationId: null, isMessagingAvailable: false, message: 'Messaging is unavailable.');
      }

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        final String? id = (decoded['id'] ?? decoded['conversation_id'])?.toString();
        return (conversationId: id, isMessagingAvailable: true, message: 'Conversation ready.');
      }
    } catch (e) {
      debugPrint('Start Conversation Error: $e');
    }
    return (conversationId: null, isMessagingAvailable: true, message: 'Unable to start conversation.');
  }

  /// GET /api/farmers/conversations/{id}/messages/?after=<id>
  Future<({List<ChatMessageModel> messages, bool isMessagingAvailable})> fetchMessages(String conversationId, {String? afterId}) async {
    var uriStr = '${ApiConstants.baseUrl}/api/farmers/conversations/$conversationId/messages/';
    if (afterId != null && afterId.isNotEmpty) {
      uriStr += '?after=$afterId';
    }

    try {
      final response = await http.get(Uri.parse(uriStr), headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 10));

      if (response.statusCode == 403) {
        return (messages: <ChatMessageModel>[], isMessagingAvailable: false);
      }

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        List list = decoded is List ? decoded : (decoded['results'] ?? []);
        final currentUserId = (AuthService.currentUserData?['id'] ?? '').toString();

        final items = list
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
      final response = await http.post(
        url,
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200 || response.statusCode == 201) {
        return true;
      }
    } catch (e) {
      debugPrint('Send Message Error: $e');
    }
    return false;
  }

  // --- FARMER NOTIFICATIONS ---

  /// GET /api/farmers/notifications/unread-count/
  Future<int> fetchUnreadNotificationCount() async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/notifications/unread-count/');
    try {
      final response = await http.get(url, headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          return (decoded['unread_count'] ?? decoded['count'] ?? 0) as int;
        }
      }
    } catch (_) {}
    return 0;
  }

  /// GET /api/farmers/notifications/?limit=20
  Future<List<NotificationModel>> fetchNotifications({bool unreadOnly = false}) async {
    var urlStr = '${ApiConstants.baseUrl}/api/farmers/notifications/?limit=20';
    if (unreadOnly) urlStr += '&unread=1';

    try {
      final response = await http.get(Uri.parse(urlStr), headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        List list = decoded is List ? decoded : (decoded['results'] ?? []);
        return list.map((e) => NotificationModel.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    } catch (e) {
      debugPrint('Fetch Notifications Error: $e');
    }
    return [];
  }

  /// POST /api/farmers/notifications/{id}/read/
  Future<bool> markNotificationAsRead(String id) async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/notifications/$id/read/');
    try {
      final response = await http.post(url, headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200 || response.statusCode == 201) return true;
    } catch (_) {}
    return false;
  }

  /// POST /api/farmers/notifications/mark-all-read/
  Future<bool> markAllNotificationsAsRead() async {
    final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/notifications/mark-all-read/');
    try {
      final response = await http.post(url, headers: AuthService.authenticatedHeaders).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200 || response.statusCode == 201) return true;
    } catch (_) {}
    return false;
  }
}
