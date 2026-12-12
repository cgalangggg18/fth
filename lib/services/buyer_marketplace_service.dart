import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/buyer_marketplace_models.dart';
import 'api_constants.dart';
import 'buyer_api_client.dart';

class OrderReservationResult {
  final int status; // 201, 200, 409, 400, 429, 500
  final String message;
  final BuyerOrder? order;
  final bool isRepeatConfirmationRequired;
  final List<String> existingOrderIds;
  final Map<String, String> fieldErrors;

  OrderReservationResult({
    required this.status,
    required this.message,
    this.order,
    this.isRepeatConfirmationRequired = false,
    this.existingOrderIds = const [],
    this.fieldErrors = const {},
  });
}

class BuyerMarketplaceService {
  /// Global mock flag for testing without backend connection
  static bool useMockService = false;

  final BuyerApiClient _apiClient = BuyerApiClient();

  /// Generates a clean UUID v4 for idempotency keys
  static String generateUuidV4() {
    final rand = Random();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // Version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // Variant 1

    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
  }

  /// GET /api/businesses/listings/?limit=20&offset=N
  Future<PaginatedResult<BuyerListing>> fetchListings({int limit = 20, int offset = 0}) async {
    if (useMockService) {
      await Future.delayed(const Duration(milliseconds: 600));
      return _getMockListings(limit: limit, offset: offset);
    }

    final url = Uri.parse('${ApiConstants.baseUrl}/api/businesses/listings/?limit=$limit&offset=$offset');
    debugPrint('GET Listings Request: $url');

    try {
      final response = await _apiClient.request('GET', url);
      debugPrint('GET Listings Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final count = (decoded['count'] is int) ? decoded['count'] as int : 0;
          final next = decoded['next']?.toString();
          final previous = decoded['previous']?.toString();

          List resultsList = decoded['results'] is List ? decoded['results'] as List : [];
          final items = resultsList
              .map((e) => BuyerListing.fromJson(Map<String, dynamic>.from(e)))
              .toList();

          return PaginatedResult(count: count, next: next, previous: previous, results: items);
        } else if (decoded is List) {
          final items = decoded
              .map((e) => BuyerListing.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          return PaginatedResult(count: items.length, results: items);
        }
      }
    } catch (e) {
      debugPrint('GET Listings Error: $e');
      if (e is RateLimitException || e is AuthExpiredException) rethrow;
    }

    // Fallback to mock if backend API fails or yields empty
    return _getMockListings(limit: limit, offset: offset);
  }

  /// GET /api/businesses/delivery-companies/
  Future<List<DeliveryCompany>> fetchDeliveryCompanies() async {
    if (useMockService) {
      await Future.delayed(const Duration(milliseconds: 300));
      return _getMockDeliveryCompanies();
    }

    final url = Uri.parse('${ApiConstants.baseUrl}/api/businesses/delivery-companies/');
    debugPrint('GET Delivery Companies Request: $url');

    try {
      final response = await _apiClient.request('GET', url);
      debugPrint('GET Delivery Companies Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        List list = [];
        if (decoded is List) {
          list = decoded;
        } else if (decoded is Map && decoded['results'] is List) {
          list = decoded['results'];
        }

        return list.map((e) => DeliveryCompany.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    } catch (e) {
      debugPrint('GET Delivery Companies Error: $e');
      if (e is RateLimitException || e is AuthExpiredException) rethrow;
    }

    return _getMockDeliveryCompanies();
  }

  /// POST /api/businesses/v2/orders/
  Future<OrderReservationResult> reserveOrder({
    required String listingId,
    required double quantityKg,
    String? deliveryDate,
    int? deliveryCompanyId,
    required String idempotencyKey,
    bool confirmRepeat = false,
  }) async {
    if (useMockService) {
      await Future.delayed(const Duration(milliseconds: 700));
      if (!confirmRepeat && quantityKg == 999.0) {
        return OrderReservationResult(
          status: 409,
          message: 'Repeat order confirmation required.',
          isRepeatConfirmationRequired: true,
          existingOrderIds: ['ORD-MOCK-9901', 'ORD-MOCK-9902'],
        );
      }
      final newMockOrder = BuyerOrder(
        orderId: 'ORD-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}',
        listingId: listingId,
        listingTitle: 'Bulk Produce Order',
        cropName: 'Yellow Corn',
        quantityKg: quantityKg,
        totalPrice: quantityKg * 25.0,
        reservationStatus: 'reserved',
        deliveryDate: deliveryDate,
        createdAt: DateTime.now().toIso8601String().split('T').first,
      );
      return OrderReservationResult(
        status: confirmRepeat ? 200 : 201,
        message: confirmRepeat ? 'Order replayed successfully!' : 'New order reserved successfully!',
        order: newMockOrder,
      );
    }

    final url = Uri.parse('${ApiConstants.baseUrl}/api/businesses/v2/orders/');
    final payload = {
      'listing_id': listingId,
      'quantity_kg': double.parse(quantityKg.toStringAsFixed(2)),
      if (deliveryDate != null && deliveryDate.isNotEmpty) 'delivery_date': deliveryDate,
      if (deliveryCompanyId != null) 'delivery_company_id': deliveryCompanyId,
      'idempotency_key': idempotencyKey,
      'confirm_repeat': confirmRepeat,
    };

    debugPrint('POST Reserve Order Request to $url: ${jsonEncode(payload)}');

    try {
      final response = await _apiClient.request(
        'POST',
        url,
        body: jsonEncode(payload),
      );

      debugPrint('POST Reserve Order Status: ${response.statusCode}');
      debugPrint('POST Reserve Order Response: ${response.body}');

      if (response.statusCode == 201 || response.statusCode == 200) {
        BuyerOrder? createdOrder;
        try {
          final Map<String, dynamic> data = jsonDecode(response.body);
          final orderMap = (data['order'] is Map) 
              ? Map<String, dynamic>.from(data['order']) 
              : Map<String, dynamic>.from(data);
          createdOrder = BuyerOrder.fromJson(orderMap);
        } catch (_) {}

        return OrderReservationResult(
          status: response.statusCode,
          message: response.statusCode == 201 
              ? 'New order reserved successfully!' 
              : 'Order replayed successfully!',
          order: createdOrder,
        );
      }

      if (response.statusCode == 409) {
        try {
          final Map<String, dynamic> decoded = jsonDecode(response.body);
          final String? code = decoded['code']?.toString();
          if (code == 'repeat_order_confirmation_required' || decoded['confirm_repeat_required'] == true) {
            List existingIds = [];
            if (decoded['existing_order_ids'] is List) {
              existingIds = decoded['existing_order_ids'];
            } else if (decoded['order_ids'] is List) {
              existingIds = decoded['order_ids'];
            }

            return OrderReservationResult(
              status: 409,
              message: (decoded['detail'] ?? decoded['message'] ?? 'You have a previous order with identical details.').toString(),
              isRepeatConfirmationRequired: true,
              existingOrderIds: existingIds.map((e) => e.toString()).toList(),
            );
          } else {
            return OrderReservationResult(
              status: 409,
              message: (decoded['detail'] ?? decoded['message'] ?? 'Conflict occurred while reserving order.').toString(),
            );
          }
        } catch (_) {
          return OrderReservationResult(
            status: 409,
            message: 'Order reservation conflict (HTTP 409).',
          );
        }
      }

      if (response.statusCode == 400) {
        Map<String, String> fieldErrors = {};
        try {
          final Map<String, dynamic> decoded = jsonDecode(response.body);
          decoded.forEach((key, val) {
            if (val is List && val.isNotEmpty) {
              fieldErrors[key] = val.first.toString();
            } else if (val != null) {
              fieldErrors[key] = val.toString();
            }
          });
        } catch (_) {}

        return OrderReservationResult(
          status: 400,
          message: 'Please fix the errors in your order reservation.',
          fieldErrors: fieldErrors,
        );
      }
    } catch (e) {
      debugPrint('POST Reserve Order Error: $e');
      if (e is RateLimitException || e is AuthExpiredException) rethrow;
    }

    return OrderReservationResult(
      status: 500,
      message: 'Unable to process order reservation. Please check your network connection.',
    );
  }

  /// GET /api/businesses/v2/orders/?limit=20
  Future<PaginatedResult<BuyerOrder>> fetchOrders({int limit = 20, int offset = 0}) async {
    if (useMockService) {
      await Future.delayed(const Duration(milliseconds: 500));
      return _getMockOrders(limit: limit, offset: offset);
    }

    final url = Uri.parse('${ApiConstants.baseUrl}/api/businesses/v2/orders/?limit=$limit&offset=$offset');
    debugPrint('GET Orders Request: $url');

    try {
      final response = await _apiClient.request('GET', url);
      debugPrint('GET Orders Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final count = (decoded['count'] is int) ? decoded['count'] as int : 0;
          final next = decoded['next']?.toString();
          final previous = decoded['previous']?.toString();

          List resultsList = decoded['results'] is List ? decoded['results'] as List : [];
          final items = resultsList
              .map((e) => BuyerOrder.fromJson(Map<String, dynamic>.from(e)))
              .toList();

          return PaginatedResult(count: count, next: next, previous: previous, results: items);
        } else if (decoded is List) {
          final items = decoded
              .map((e) => BuyerOrder.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          return PaginatedResult(count: items.length, results: items);
        }
      }
    } catch (e) {
      debugPrint('GET Orders Error: $e');
      if (e is RateLimitException || e is AuthExpiredException) rethrow;
    }

    return _getMockOrders(limit: limit, offset: offset);
  }

  /// POST /api/businesses/orders/{id}/cancel/
  Future<bool> cancelOrder(String orderId) async {
    if (useMockService) {
      await Future.delayed(const Duration(milliseconds: 400));
      return true;
    }

    final url = Uri.parse('${ApiConstants.baseUrl}/api/businesses/orders/$orderId/cancel/');
    debugPrint('POST Cancel Order Request: $url');

    try {
      final response = await _apiClient.request('POST', url);
      debugPrint('POST Cancel Order Status: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201 || response.statusCode == 204) {
        return true;
      }
    } catch (e) {
      debugPrint('POST Cancel Order Error: $e');
      if (e is RateLimitException || e is AuthExpiredException) rethrow;
    }

    return false;
  }

  // --- MOCK DATA DATASETS ---
  PaginatedResult<BuyerListing> _getMockListings({required int limit, required int offset}) {
    final allMock = [
      BuyerListing(
        listingId: 'lst_101',
        title: 'Premium Yellow Corn (Mais)',
        cropName: 'Yellow Corn',
        farmName: 'Green Horizons Farm',
        farmerId: 'f_1',
        pricePerKg: 24.50,
        availableStockKg: 10000.00,
        imageUrl: 'https://images.unsplash.com/photo-1551754655-cd27e38d2076?w=600&auto=format&fit=crop',
        stagePhotos: [
          StagePhoto(stage: 'land_preparation', stageLabel: 'Land Preparation', takenOn: '2026-01-10', caption: 'Soil tilling and organic bed shaping', photoUrl: 'https://images.unsplash.com/photo-1500937386664-56d1dfef3854?w=500'),
          StagePhoto(stage: 'planting', stageLabel: 'Planting', takenOn: '2026-01-25', caption: 'High-yield hybrid corn seed planting', photoUrl: 'https://images.unsplash.com/photo-1595974482597-4b8da8879bc5?w=500'),
          StagePhoto(stage: 'growing', stageLabel: 'Growing', takenOn: '2026-03-01', caption: 'Tasseling stage under optimal irrigation', photoUrl: 'https://images.unsplash.com/photo-1551754655-cd27e38d2076?w=500'),
          StagePhoto(stage: 'harvesting', stageLabel: 'Harvesting', takenOn: '2026-04-10', caption: 'Mechanical ear picker harvest scheduled', photoUrl: null),
          StagePhoto(stage: 'packing', stageLabel: 'Packing', takenOn: '2026-04-12', caption: '50kg mesh sack grading and ventilation', photoUrl: null),
        ],
      ),
      BuyerListing(
        listingId: 'lst_102',
        title: 'Fresh Red Onions (Sibuyas)',
        cropName: 'Red Onion',
        farmName: 'AgriGrow Central Farm',
        farmerId: 'f_2',
        pricePerKg: 88.00,
        availableStockKg: 4500.00,
        imageUrl: 'https://images.unsplash.com/photo-1618512496248-a07fe83aa8cb?w=600&auto=format&fit=crop',
        stagePhotos: [
          StagePhoto(stage: 'land_preparation', stageLabel: 'Land Preparation', takenOn: '2025-12-01', caption: 'Deep plowing and weed solarization', photoUrl: null),
          StagePhoto(stage: 'planting', stageLabel: 'Planting', takenOn: '2025-12-20', caption: 'Transplanting healthy onion seedlings', photoUrl: null),
          StagePhoto(stage: 'growing', stageLabel: 'Growing', takenOn: '2026-02-15', caption: 'Bulb enlargement stage', photoUrl: null),
          StagePhoto(stage: 'harvesting', stageLabel: 'Harvesting', takenOn: '2026-03-30', caption: 'Curing and field drying', photoUrl: null),
          StagePhoto(stage: 'packing', stageLabel: 'Packing', takenOn: '2026-04-02', caption: 'Sort Class A bulbs in 25kg net sacks', photoUrl: null),
        ],
      ),
      BuyerListing(
        listingId: 'lst_103',
        title: 'Native Tomatoes (Kamatis)',
        cropName: 'Tomato',
        farmName: 'Pampanga Eco Produce',
        farmerId: 'f_3',
        pricePerKg: 42.00,
        availableStockKg: 2800.00,
        imageUrl: 'https://images.unsplash.com/photo-1592924357228-91a4daadcfea?w=600&auto=format&fit=crop',
        stagePhotos: [
          StagePhoto(stage: 'planting', stageLabel: 'Planting', takenOn: '2026-01-15', caption: 'Trellis installation and staking', photoUrl: null),
          StagePhoto(stage: 'growing', stageLabel: 'Growing', takenOn: '2026-03-05', caption: 'First fruit set cluster formation', photoUrl: null),
          StagePhoto(stage: 'harvesting', stageLabel: 'Harvesting', takenOn: '2026-04-05', caption: 'Handpicking breaker stage tomatoes', photoUrl: null),
        ],
      ),
      BuyerListing(
        listingId: 'lst_104',
        title: 'Cavendish Bananas (Saging)',
        cropName: 'Banana',
        farmName: 'Sun Valley Plantation',
        farmerId: 'f_4',
        pricePerKg: 36.00,
        availableStockKg: 8500.00,
        imageUrl: 'https://images.unsplash.com/photo-1571771894821-ce9b6c11b08e?w=600&auto=format&fit=crop',
        stagePhotos: [
          StagePhoto(stage: 'growing', stageLabel: 'Growing', takenOn: '2026-02-01', caption: 'Fruit bunch bagging and de-budding', photoUrl: null),
          StagePhoto(stage: 'harvesting', stageLabel: 'Harvesting', takenOn: '2026-04-18', caption: 'Bunch cut and cable transport', photoUrl: null),
        ],
      ),
    ];

    return PaginatedResult(
      count: allMock.length,
      next: null,
      previous: null,
      results: allMock,
    );
  }

  List<DeliveryCompany> _getMockDeliveryCompanies() {
    return [
      DeliveryCompany(id: 1, name: 'AgriExpress Transport', code: 'AEX', contactNumber: '+63 917 111 2222', estimatedDays: '1-2 days'),
      DeliveryCompany(id: 2, name: 'Central Luzon ColdChain Logistics', code: 'CLC', contactNumber: '+63 918 333 4444', estimatedDays: 'Same day / 1 day'),
      DeliveryCompany(id: 3, name: 'FastCargo Agri Haulers', code: 'FCA', contactNumber: '+63 920 555 6666', estimatedDays: '2-3 days'),
    ];
  }

  PaginatedResult<BuyerOrder> _getMockOrders({required int limit, required int offset}) {
    final mockOrders = [
      BuyerOrder(
        orderId: 'ORD-2026-901',
        listingId: 'lst_101',
        listingTitle: 'Premium Yellow Corn (Mais)',
        cropName: 'Yellow Corn',
        quantityKg: 2500.00,
        totalPrice: 61250.00,
        reservationStatus: 'reserved',
        deliveryDate: '2026-04-15',
        deliveryCompanyName: 'AgriExpress Transport',
        tripId: null,
        createdAt: '2026-03-28',
      ),
      BuyerOrder(
        orderId: 'ORD-2026-902',
        listingId: 'lst_102',
        listingTitle: 'Fresh Red Onions (Sibuyas)',
        cropName: 'Red Onion',
        quantityKg: 1000.00,
        totalPrice: 88000.00,
        reservationStatus: 'delivered',
        deliveryDate: '2026-03-25',
        deliveryCompanyName: 'Central Luzon ColdChain Logistics',
        tripId: 'TRIP-771',
        createdAt: '2026-03-20',
      ),
    ];

    return PaginatedResult(count: mockOrders.length, results: mockOrders);
  }
}
