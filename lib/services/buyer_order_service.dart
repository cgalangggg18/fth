import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/buyer_order.dart';
import 'api_constants.dart';
import 'auth_service.dart';

/// What happened to an order create request.
enum OrderCreateOutcome {
  /// 201: a new order was created.
  created,

  /// 200: the server replayed an order already created with this key.
  replayed,

  /// 409: a similar order exists; resend with confirm_repeat and the SAME key.
  repeatConfirmationRequired,

  /// 400: the server rejected the input (see fieldErrors).
  validation,

  /// 401/403: the business session is no longer valid.
  authExpired,

  /// 404: the listing (or route) was not found.
  notFound,

  /// The request did not complete (offline, timeout). The order may or may
  /// not exist: retry with the same idempotency key.
  network,

  /// Any other server answer.
  other,
}

class OrderCreateResult {
  final OrderCreateOutcome outcome;
  final int statusCode;
  final String message;
  final BuyerOrder? order;
  final List<String> existingOrderIds;
  final Map<String, List<String>> fieldErrors;

  const OrderCreateResult({
    required this.outcome,
    required this.statusCode,
    required this.message,
    this.order,
    this.existingOrderIds = const [],
    this.fieldErrors = const {},
  });

  bool get isSuccess => outcome == OrderCreateOutcome.created || outcome == OrderCreateOutcome.replayed;

  /// True when the server definitely did not create the order, so a fresh
  /// idempotency key is safe for the next attempt. A 409 is excluded: it can
  /// mean a request with this key is still running or already succeeded, so
  /// a new key could create a second order.
  bool get isDefiniteRejection =>
      outcome == OrderCreateOutcome.validation ||
      outcome == OrderCreateOutcome.notFound ||
      (outcome == OrderCreateOutcome.other && statusCode >= 400 && statusCode < 500 && statusCode != 409);
}

/// Result of the other buyer order calls.
class BuyerResult<T> {
  final bool success;
  final String message;
  final T? data;
  final int statusCode;
  final bool authExpired;

  const BuyerResult({
    required this.success,
    required this.message,
    this.data,
    this.statusCode = 0,
    this.authExpired = false,
  });
}

/// Bulk buyer (business) order API. Every call goes through
/// [AuthService.sendAuthorized]; there are no mock or fallback records.
class BuyerOrderService {
  BuyerOrderService._();
  static final BuyerOrderService instance = BuyerOrderService._();

  static const String _v2OrdersPath = '/api/businesses/v2/orders/';
  static const String _ordersPath = '/api/businesses/orders/';
  static const String _deliveryCompaniesPath = '/api/businesses/delivery-companies/';

  static const Duration _timeout = Duration(seconds: 45);

  static const String _networkMessage =
      'Could not reach the server. Check your connection and try again.';
  static const String _sessionMessage = 'Your session has expired. Please log in again.';

  static final Random _random = Random.secure();

  /// Random UUID v4 for order idempotency keys.
  static String newIdempotencyKey() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // RFC 4122 variant
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Uri _url(String path) => Uri.parse('${ApiConstants.baseUrl}$path');

  static dynamic _decode(String body) {
    if (body.trim().isEmpty) return null;
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  /// Best human-readable message from an error body.
  static String serverMessage(dynamic decoded, int statusCode, {String? fallback}) {
    String? fromValue(dynamic v) {
      if (v == null) return null;
      if (v is List) {
        final parts = v.map(fromValue).whereType<String>().toList();
        return parts.isEmpty ? null : parts.join(' ');
      }
      if (v is Map) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    if (decoded is Map) {
      for (final key in const ['detail', 'message', 'error', 'non_field_errors']) {
        final m = fromValue(decoded[key]);
        if (m != null) return m;
      }
      final fieldParts = <String>[];
      decoded.forEach((key, value) {
        if (key == 'code' || key == 'status') return;
        final m = fromValue(value);
        if (m != null) fieldParts.add('${_fieldLabel(key.toString())}: $m');
      });
      if (fieldParts.isNotEmpty) return fieldParts.join('\n');
    } else {
      final m = fromValue(decoded);
      if (m != null) return m;
    }
    return fallback ?? 'The server could not complete the request (HTTP $statusCode).';
  }

  /// What the buyer can do about the order errors the server is known to
  /// send (businesses/commerce.py), or null to show the server's own text.
  static String? _friendlyOrderError(Map<String, List<String>> errors) {
    bool says(String field, String text) =>
        (errors[field] ?? const <String>[]).any((m) => m.toLowerCase().contains(text));

    if (says('delivery_company_id', 'pickup and business addresses')) {
      return 'Delivery can\'t be arranged for this crop yet: the farm has no pickup address, '
          'or your business has no address on file. Message the farmer to add their farm address, '
          'and check your business address.';
    }
    if (says('delivery_company_id', 'company is not available')) {
      return 'That delivery company is no longer available. Choose another delivery company and try again.';
    }
    if (says('listing_id', 'not available')) {
      return 'This crop can\'t be ordered anymore: it sold out, was hidden or removed by the farmer, '
          'or its harvest window closed. Pull down on Browse to see what is available now.';
    }
    if (says('quantity_kg', 'stock is unavailable')) {
      return 'The farmer no longer has that much in stock. Lower the kg or pull down on Browse to see the stock left.';
    }
    if (says('quantity_kg', 'too large')) {
      return 'This order total is too large. Split it into smaller orders.';
    }
    if (says('delivery_date', 'past')) {
      return 'The delivery date has already passed. Pick a new date.';
    }
    return null;
  }

  static String _fieldLabel(String key) {
    final s = key.replaceAll('_', ' ').trim();
    return s.isEmpty ? key : s[0].toUpperCase() + s.substring(1);
  }

  static Map<String, List<String>> _fieldErrors(dynamic decoded) {
    final errors = <String, List<String>>{};
    if (decoded is! Map) return errors;
    decoded.forEach((key, value) {
      if (value is List) {
        final list = value.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList();
        if (list.isNotEmpty) errors[key.toString()] = list;
      } else if (value is String && value.trim().isNotEmpty) {
        errors[key.toString()] = [value];
      }
    });
    return errors;
  }

  // ---------------------------------------------------------------------------
  // Orders
  // ---------------------------------------------------------------------------

  /// POST /api/businesses/v2/orders/
  Future<OrderCreateResult> createOrder({
    required int listingId,
    required double quantityKg,
    String? deliveryDate,
    int? deliveryCompanyId,
    required String idempotencyKey,
    bool confirmRepeat = false,
  }) async {
    final url = _url(_v2OrdersPath);
    final payload = <String, dynamic>{
      'listing_id': listingId,
      'quantity_kg': double.parse(quantityKg.toStringAsFixed(2)),
      if (deliveryDate != null && deliveryDate.isNotEmpty) 'delivery_date': deliveryDate,
      'delivery_company_id': ?deliveryCompanyId,
      'idempotency_key': idempotencyKey,
      if (confirmRepeat) 'confirm_repeat': true,
    };
    final body = jsonEncode(payload);
    debugPrint('POST $_v2OrdersPath payload: $body');

    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.post(url, headers: AuthService.authenticatedHeaders, body: body).timeout(_timeout),
      );
    } catch (e) {
      debugPrint('POST $_v2OrdersPath failed: $e');
      return OrderCreateResult(
        outcome: OrderCreateOutcome.network,
        statusCode: 0,
        message: e is TimeoutException
            ? 'The server took too long to answer. Your order may or may not have been placed; '
                'retrying is safe and will not create a duplicate.'
            : _networkMessage,
      );
    }

    debugPrint('POST $_v2OrdersPath status: ${response.statusCode}');
    debugPrint('POST $_v2OrdersPath body: ${response.body}');

    final decoded = _decode(response.body);
    final code = response.statusCode;

    if (code == 200 || code == 201) {
      BuyerOrder? order;
      if (decoded is Map<String, dynamic>) {
        final nested = decoded['order'];
        order = BuyerOrder.fromJson(nested is Map<String, dynamic> ? nested : decoded);
      }
      return OrderCreateResult(
        outcome: code == 201 ? OrderCreateOutcome.created : OrderCreateOutcome.replayed,
        statusCode: code,
        message: code == 201 ? 'Order placed.' : 'This order was already placed.',
        order: order,
      );
    }

    if (code == 409) {
      final ids = <String>[];
      if (decoded is Map) {
        final rawIds = decoded['existing_order_ids'] ?? decoded['order_ids'] ?? decoded['existing_orders'];
        if (rawIds is List) {
          for (final e in rawIds) {
            final v = e is Map ? (e['order_id'] ?? e['id']) : e;
            if (v != null) ids.add(v.toString());
          }
        }
      }
      final codeText = decoded is Map ? decoded['code']?.toString() : null;
      final isRepeat = codeText == 'repeat_order_confirmation_required' ||
          (decoded is Map && (decoded['confirm_repeat_required'] == true || decoded['requires_confirmation'] == true)) ||
          ids.isNotEmpty;
      return OrderCreateResult(
        outcome: isRepeat ? OrderCreateOutcome.repeatConfirmationRequired : OrderCreateOutcome.other,
        statusCode: code,
        message: serverMessage(decoded, code,
            fallback: isRepeat ? 'You already have a similar order for this listing.' : null),
        existingOrderIds: ids,
      );
    }

    if (code == 400) {
      final fieldErrors = _fieldErrors(decoded);
      return OrderCreateResult(
        outcome: OrderCreateOutcome.validation,
        statusCode: code,
        message: _friendlyOrderError(fieldErrors) ?? serverMessage(decoded, code),
        fieldErrors: fieldErrors,
      );
    }

    if (code == 401 || code == 403) {
      return OrderCreateResult(
        outcome: OrderCreateOutcome.authExpired,
        statusCode: code,
        message: serverMessage(decoded, code, fallback: _sessionMessage),
      );
    }

    if (code == 404) {
      return OrderCreateResult(
        outcome: OrderCreateOutcome.notFound,
        statusCode: code,
        message: serverMessage(decoded, code, fallback: 'This listing is no longer available.'),
      );
    }

    return OrderCreateResult(
      outcome: OrderCreateOutcome.other,
      statusCode: code,
      message: serverMessage(decoded, code),
    );
  }

  /// GET /api/businesses/v2/orders/ (falls back to /api/businesses/orders/
  /// when the v2 route does not allow GET). Follows pagination.
  Future<BuyerResult<List<BuyerOrder>>> fetchOrders() async {
    var result = await _fetchOrderPages(_v2OrdersPath);
    if (!result.success && (result.statusCode == 404 || result.statusCode == 405)) {
      debugPrint('GET $_v2OrdersPath -> ${result.statusCode}; trying $_ordersPath');
      result = await _fetchOrderPages(_ordersPath);
    }
    return result;
  }

  Future<BuyerResult<List<BuyerOrder>>> _fetchOrderPages(String path) async {
    final orders = <BuyerOrder>[];
    final seen = <String>{};
    Uri? next = _url(path);
    var page = 0;

    while (next != null && page < 10) {
      page++;
      final Uri pageUrl = next;
      final http.Response response;
      try {
        response = await AuthService.sendAuthorized(
          () => http.get(pageUrl, headers: AuthService.authenticatedHeaders).timeout(_timeout),
        );
      } catch (e) {
        debugPrint('GET $pageUrl failed: $e');
        return const BuyerResult(success: false, message: _networkMessage);
      }

      debugPrint('GET $pageUrl status: ${response.statusCode}');
      debugPrint('GET $pageUrl body: ${response.body}');

      final code = response.statusCode;
      final decoded = _decode(response.body);
      if (code == 401 || code == 403) {
        return BuyerResult(
          success: false,
          statusCode: code,
          authExpired: true,
          message: serverMessage(decoded, code, fallback: _sessionMessage),
        );
      }
      if (code != 200) {
        return BuyerResult(
          success: false,
          statusCode: code,
          message: serverMessage(decoded, code, fallback: 'Could not load your orders (HTTP $code).'),
        );
      }

      final dynamic rawList = decoded is List
          ? decoded
          : (decoded is Map ? (decoded['results'] ?? decoded['orders'] ?? decoded['data']) : null);
      if (rawList is! List) {
        return BuyerResult(
          success: false,
          statusCode: code,
          message: 'The server sent an order list this app could not read.',
        );
      }
      for (final item in rawList) {
        if (item is! Map<String, dynamic>) continue;
        final order = BuyerOrder.fromJson(item);
        final key = order.id?.toString() ?? jsonEncode(item);
        if (seen.add(key)) orders.add(order);
      }

      final nextUrl = decoded is Map ? decoded['next']?.toString().trim() : null;
      next = (nextUrl == null || nextUrl.isEmpty || nextUrl == 'null') ? null : Uri.parse(ApiConstants.baseUrl).resolve(nextUrl);
    }

    orders.sort((a, b) {
      final ad = a.createdAt, bd = b.createdAt;
      if (ad != null && bd != null) return bd.compareTo(ad);
      if (ad != null) return -1;
      if (bd != null) return 1;
      return (b.id ?? 0).compareTo(a.id ?? 0);
    });
    return BuyerResult(success: true, message: '', data: orders, statusCode: 200);
  }

  /// POST /api/businesses/orders/{orderId}/cancel/
  Future<BuyerResult<BuyerOrder>> cancelOrder(int orderId) async {
    final path = '$_ordersPath$orderId/cancel/';
    final url = _url(path);
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.post(url, headers: AuthService.authenticatedHeaders, body: jsonEncode(const {})).timeout(_timeout),
      );
    } catch (e) {
      debugPrint('POST $path failed: $e');
      return const BuyerResult(success: false, message: _networkMessage);
    }

    debugPrint('POST $path status: ${response.statusCode}');
    debugPrint('POST $path body: ${response.body}');

    final code = response.statusCode;
    final decoded = _decode(response.body);
    if (code == 200 || code == 201 || code == 202 || code == 204) {
      BuyerOrder? updated;
      if (decoded is Map<String, dynamic>) {
        final nested = decoded['order'];
        final map = nested is Map<String, dynamic> ? nested : decoded;
        if (map.containsKey('id') || map.containsKey('order_id')) updated = BuyerOrder.fromJson(map);
      }
      final serverText = decoded is Map ? (decoded['detail'] ?? decoded['message'])?.toString() : null;
      return BuyerResult(
        success: true,
        statusCode: code,
        data: updated,
        message: (serverText != null && serverText.trim().isNotEmpty) ? serverText : 'Order cancelled.',
      );
    }
    if (code == 401 || code == 403) {
      return BuyerResult(
        success: false,
        statusCode: code,
        authExpired: code == 401,
        message: serverMessage(decoded, code, fallback: code == 401 ? _sessionMessage : 'This order cannot be cancelled.'),
      );
    }
    return BuyerResult(
      success: false,
      statusCode: code,
      message: serverMessage(decoded, code, fallback: 'Could not cancel the order (HTTP $code).'),
    );
  }

  // ---------------------------------------------------------------------------
  // Delivery companies
  // ---------------------------------------------------------------------------

  /// GET /api/businesses/delivery-companies/. On failure returns an error;
  /// it never invents companies.
  Future<BuyerResult<List<BuyerDeliveryCompany>>> fetchDeliveryCompanies() async {
    final url = _url(_deliveryCompaniesPath);
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.get(url, headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
    } catch (e) {
      debugPrint('GET $_deliveryCompaniesPath failed: $e');
      return const BuyerResult(success: false, message: _networkMessage);
    }
    debugPrint('GET $_deliveryCompaniesPath status: ${response.statusCode}');

    final code = response.statusCode;
    final decoded = _decode(response.body);
    if (code != 200) {
      return BuyerResult(
        success: false,
        statusCode: code,
        authExpired: code == 401,
        message: serverMessage(decoded, code, fallback: 'Could not load delivery companies (HTTP $code).'),
      );
    }
    final dynamic rawList = decoded is List ? decoded : (decoded is Map ? (decoded['results'] ?? decoded['data']) : null);
    if (rawList is! List) {
      debugPrint('GET $_deliveryCompaniesPath unexpected body: ${response.body}');
      return BuyerResult(success: false, statusCode: code, message: 'The delivery company list could not be read.');
    }
    final companies = rawList.map(BuyerDeliveryCompany.tryParse).whereType<BuyerDeliveryCompany>().toList();
    if (companies.length != rawList.length) {
      debugPrint('GET $_deliveryCompaniesPath skipped ${rawList.length - companies.length} entries without id/name: '
          '${response.body}');
    }
    return BuyerResult(success: true, statusCode: code, message: '', data: companies);
  }
}
