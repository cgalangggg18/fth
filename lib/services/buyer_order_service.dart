import 'dart:async';
import '../utils/server_words.dart';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/account_strike.dart';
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

  /// 409: this idempotency key was already used for different values (the
  /// buyer changed the kg or price after a failed try). A new key is safe.
  keyConflict,

  /// Any other server answer.
  other,
}

/// The answer to [BuyerOrderService.proposeBatch].
class BatchOrderResult {
  final bool success;

  /// 200: every item was an earlier proposal (nothing new).
  final bool replayed;
  final List<BuyerOrder> orders;
  final String message;

  /// Per item, in the order sent: its own error, or null.
  final List<String?> itemErrors;

  /// Per item: the server's short name for its error, or null.
  final List<String?> itemCodes;
  final bool authExpired;
  final bool network;

  const BatchOrderResult({
    required this.success,
    this.replayed = false,
    this.orders = const [],
    this.message = '',
    this.itemErrors = const [],
    this.itemCodes = const [],
    this.authExpired = false,
    this.network = false,
  });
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
      outcome == OrderCreateOutcome.keyConflict ||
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
  static const String _v3OrdersPath = '/api/businesses/v3/orders/';
  static const String _v3ListingsPath = '/api/businesses/v3/listings/';
  static const String _strikesPath = '/api/businesses/strikes/';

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

  /// The server's short name for an error ("payment_overdue"), or null.
  static String? serverCode(dynamic decoded) {
    final code = decoded is Map ? decoded['code'] : null;
    return code is String && code.isNotEmpty ? code : null;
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
      return s.isEmpty ? null : inAppWords(s);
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
      if (key == 'code') return;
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

    // Ratings Due (capstone ticket 40): the rating screen opens by itself;
    // the cart is kept so the order can be sent again after rating.
    if (code == 403 && decoded is Map && decoded['code'] == 'ratings_pending') {
      return OrderCreateResult(
        outcome: OrderCreateOutcome.validation,
        statusCode: code,
        message: 'Rate or skip the people on your Completed Orders first, then send your order again.',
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
    // Old (v1/v2) and v3 Orders come from different lists; order ids are
    // shared, so one id is one order.
    final (oldResult, v3Result) = await (_fetchOldOrders(), _fetchOrderPages('$_v3OrdersPath?limit=100')).wait;
    if (!oldResult.success && !v3Result.success) return v3Result.authExpired ? v3Result : oldResult;
    if (!oldResult.success && oldResult.authExpired) return oldResult;
    if (!v3Result.success && v3Result.authExpired) return v3Result;
    final v3 = v3Result.data ?? const <BuyerOrder>[];
    final v3Ids = {for (final o in v3) if (o.id != null) o.id};
    final all = <BuyerOrder>[
      ...v3,
      ...(oldResult.data ?? const <BuyerOrder>[]).where((o) => o.id == null || !v3Ids.contains(o.id)),
    ]..sort(_newestFirst);
    // One half failed: show what loaded, and say so.
    final failed = !oldResult.success ? oldResult : (!v3Result.success ? v3Result : null);
    return BuyerResult(
      success: failed == null,
      message: failed?.message ?? '',
      data: all,
      statusCode: failed?.statusCode ?? 200,
    );
  }

  Future<BuyerResult<List<BuyerOrder>>> _fetchOldOrders() async {
    var result = await _fetchOrderPages(_v2OrdersPath);
    if (!result.success && (result.statusCode == 404 || result.statusCode == 405)) {
      debugPrint('GET $_v2OrdersPath -> ${result.statusCode}; trying $_ordersPath');
      result = await _fetchOrderPages(_ordersPath);
    }
    return result;
  }

  static int _newestFirst(BuyerOrder a, BuyerOrder b) {
    final ad = a.createdAt, bd = b.createdAt;
    if (ad != null && bd != null) return bd.compareTo(ad);
    if (ad != null) return -1;
    if (bd != null) return 1;
    return (b.id ?? 0).compareTo(a.id ?? 0);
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

  // ---------------------------------------------------------------------------
  // v3 Orders: quote, propose, withdraw
  // ---------------------------------------------------------------------------

  static String _decimal(double v) => v.toStringAsFixed(2);

  /// GET v3/listings/{id}/quote/: produce at [agreedPricePerKg] plus the
  /// Delivery Fee. It does not check stock; proposing does.
  Future<BuyerResult<V3Quote>> quote({
    required int listingId,
    required double quantityKg,
    required double agreedPricePerKg,
    String deliveryChoice = 'delivery',
  }) async {
    final url = _url('$_v3ListingsPath$listingId/quote/').replace(queryParameters: {
      'quantity_kg': _decimal(quantityKg),
      'agreed_price_per_kg': _decimal(agreedPricePerKg),
      'delivery_choice': deliveryChoice,
    });
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.get(url, headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
    } catch (e) {
      debugPrint('GET quote failed: ${e.runtimeType}');
      return BuyerResult(
        success: false,
        message: e is TimeoutException ? 'The server took too long to work out the price. Please try again.' : _networkMessage,
      );
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    if (code == 200 && decoded is Map<String, dynamic>) {
      return BuyerResult(success: true, message: '', data: V3Quote.fromJson(decoded), statusCode: code);
    }
    return BuyerResult(
      success: false,
      statusCode: code,
      authExpired: code == 401,
      message: _friendlyQuoteError(
        serverMessage(decoded, code, fallback: 'Couldn\'t work out the price (HTTP $code).'),
        serverCode(decoded),
      ),
    );
  }

  /// The Delivery Fee errors the server sends, said so the buyer knows what
  /// to do: by the error's [code], or by its words when there is none.
  static String _friendlyQuoteError(String text, [String? code]) {
    final lower = text.toLowerCase();
    if (code == 'map_pin_missing' ||
        code == 'map_pin_invalid' ||
        lower.contains('no map pin') ||
        lower.contains('map pin is not valid')) {
      // The server doesn't say which address: the farm's pickup address or
      // the buyer's business address.
      return 'Delivery can\'t be priced: the farm\'s pickup address or your business address has no map pin yet. '
          'Ask the FTH team to add the missing pin, then try again.';
    }
    if (code == 'road_distance_unavailable' || lower.contains('road distance')) {
      return 'Delivery can\'t be priced right now (the road distance service is not available). Please try again later.';
    }
    if (code == 'no_road_route' || lower.contains('no road route')) {
      return 'Delivery can\'t be priced: no road route was found between the farm and your business.';
    }
    return text;
  }

  /// POST v3/orders/: proposes an Order at [agreedPricePerKg]. Nothing is
  /// held until the farmer accepts. Reuse [idempotencyKey] on every retry of
  /// the same proposal.
  Future<OrderCreateResult> proposeOrder({
    required int listingId,
    required double quantityKg,
    required double agreedPricePerKg,
    required String idempotencyKey,
    String deliveryChoice = 'delivery',
  }) async {
    final url = _url(_v3OrdersPath);
    final body = jsonEncode({
      'listing_id': listingId,
      'quantity_kg': _decimal(quantityKg),
      'agreed_price_per_kg': _decimal(agreedPricePerKg),
      'idempotency_key': idempotencyKey,
      'delivery_choice': deliveryChoice,
    });
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.post(url, headers: AuthService.authenticatedHeaders, body: body).timeout(_timeout),
      );
    } catch (e) {
      debugPrint('POST v3 order failed: ${e.runtimeType}');
      return OrderCreateResult(
        outcome: OrderCreateOutcome.network,
        statusCode: 0,
        message: e is TimeoutException
            ? 'The server took too long to answer. Your order may or may not have been sent; '
                'trying again is safe and will not create a duplicate.'
            : _networkMessage,
      );
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    debugPrint('POST v3 order status: $code');
    if ((code == 200 || code == 201) && decoded is Map<String, dynamic>) {
      return OrderCreateResult(
        outcome: code == 201 ? OrderCreateOutcome.created : OrderCreateOutcome.replayed,
        statusCode: code,
        message: code == 201 ? 'Order sent to the farmer.' : 'This order was already sent.',
        order: BuyerOrder.fromJson(decoded),
      );
    }
    if (code == 400) {
      final fieldErrors = _fieldErrors(decoded);
      final listingGone = (fieldErrors['listing_id'] ?? const []).any((m) => m.toLowerCase().contains('not available'));
      return OrderCreateResult(
        outcome: OrderCreateOutcome.validation,
        statusCode: code,
        message: listingGone
            ? 'This crop can\'t be ordered anymore: it sold out or was hidden by the farmer. Pull down on Browse to see what is available now.'
            : _friendlyQuoteError(serverMessage(decoded, code), serverCode(decoded)),
        fieldErrors: fieldErrors,
      );
    }
    if (code == 401) {
      return OrderCreateResult(
        outcome: OrderCreateOutcome.authExpired,
        statusCode: code,
        message: serverMessage(decoded, code, fallback: _sessionMessage),
      );
    }
    if (code == 409) {
      // A late or unpaid earlier Order blocks new proposals; or this key was
      // used with different values.
      final keyClash = serverCode(decoded) == 'request_key_reused' ||
          serverMessage(decoded, code).toLowerCase().contains('request key');
      return OrderCreateResult(
        outcome: keyClash ? OrderCreateOutcome.keyConflict : OrderCreateOutcome.other,
        statusCode: code,
        message: serverMessage(decoded, code),
      );
    }
    if (code == 503) {
      return OrderCreateResult(
        outcome: OrderCreateOutcome.other,
        statusCode: code,
        message: _friendlyQuoteError(
          serverMessage(decoded, code, fallback: 'Not available right now. Please try again later.'),
          serverCode(decoded),
        ),
      );
    }
    return OrderCreateResult(outcome: OrderCreateOutcome.other, statusCode: code, message: serverMessage(decoded, code));
  }

  /// POST v3/orders/batch/ (capstone ticket 07): several proposals, maybe
  /// from different Farms, all or nothing. Each item keeps its own
  /// idempotency key, so a retry returns the same Orders. When it fails,
  /// [BatchOrderResult.itemErrors] holds each item's own message (null for an
  /// item that would have gone through) and no Order was made.
  Future<BatchOrderResult> proposeBatch(
    List<({int listingId, double quantityKg, double agreedPricePerKg, String idempotencyKey})> items,
  ) async {
    final url = _url('${_v3OrdersPath}batch/');
    final body = jsonEncode({
      'items': [
        for (final it in items)
          {
            'listing_id': it.listingId,
            'quantity_kg': _decimal(it.quantityKg),
            'agreed_price_per_kg': _decimal(it.agreedPricePerKg),
            'idempotency_key': it.idempotencyKey,
            'delivery_choice': 'delivery',
          },
      ],
    });
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.post(url, headers: AuthService.authenticatedHeaders, body: body).timeout(_timeout),
      );
    } catch (e) {
      debugPrint('POST v3 batch failed: ${e.runtimeType}');
      return BatchOrderResult(
        success: false,
        network: true,
        message: e is TimeoutException
            ? 'The server took too long to answer. Your orders may or may not have been sent; '
                'trying again is safe and will not create duplicates.'
            : _networkMessage,
      );
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    debugPrint('POST v3 batch status: $code');
    if ((code == 200 || code == 201) && decoded is Map && decoded['orders'] is List) {
      return BatchOrderResult(
        success: true,
        replayed: code == 200,
        orders: [
          for (final o in decoded['orders'] as List)
            if (o is Map<String, dynamic>) BuyerOrder.fromJson(o),
        ],
      );
    }
    if (code == 401) {
      return BatchOrderResult(success: false, authExpired: true, message: serverMessage(decoded, code, fallback: _sessionMessage));
    }
    if (code == 403 && decoded is Map && decoded['code'] == 'ratings_pending') {
      return const BatchOrderResult(
        success: false,
        message: 'Rate or skip the people on your Completed Orders first, then send your order again.',
      );
    }
    final errors = <String?>[];
    final codes = <String?>[];
    final rows = decoded is Map ? decoded['items'] : null;
    if (rows is List) {
      for (final row in rows) {
        if (row is Map && row.isNotEmpty) {
          errors.add(_friendlyQuoteError(serverMessage(row, code), serverCode(row)));
          codes.add(serverCode(row));
        } else {
          errors.add(null);
          codes.add(null);
        }
      }
    }
    return BatchOrderResult(
      success: false,
      message: _friendlyQuoteError(
        serverMessage(decoded, code, fallback: 'No order was sent. Please try again.'),
        serverCode(decoded),
      ),
      itemErrors: errors,
      itemCodes: codes,
    );
  }

  /// POST v3/orders/{id}/withdraw/. [strike] is true when withdrawing this
  /// late recorded a Buyer Violation.
  Future<({bool success, String message, BuyerOrder? order, bool strike, bool authExpired})> withdrawOrder(int orderId) async {
    final url = _url('$_v3OrdersPath$orderId/withdraw/');
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.post(url, headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
    } catch (e) {
      debugPrint('POST withdraw failed: ${e.runtimeType}');
      return (success: false, message: _networkMessage, order: null, strike: false, authExpired: false);
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    if (code == 200 && decoded is Map<String, dynamic>) {
      final strike = decoded['strike'] == true;
      return (
        success: true,
        message: strike
            ? 'Order withdrawn. Because it was less than 24 hours before the delivery date, a Violation was added to your account.'
            : 'Order withdrawn. The farmer was told.',
        order: BuyerOrder.fromJson(decoded),
        strike: strike,
        authExpired: false,
      );
    }
    return (
      success: false,
      message: serverMessage(decoded, code, fallback: 'Couldn\'t withdraw the order (HTTP $code).'),
      order: null,
      strike: false,
      authExpired: code == 401,
    );
  }

  /// POST v3/orders/{id}/pay/: starts (or returns the pending) GCash
  /// Payment of an Arrived order. [data] is the checkout page to open.
  Future<BuyerResult<String>> startPayment(int orderId) async {
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.post(_url('$_v3OrdersPath$orderId/pay/'), headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
    } catch (e) {
      return const BuyerResult(success: false, message: _networkMessage);
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    if ((code == 200 || code == 201) && decoded is Map<String, dynamic>) {
      final url = decoded['checkout_url'];
      if (url is String && url.trim().isNotEmpty) {
        return BuyerResult(success: true, message: '', data: url.trim(), statusCode: code);
      }
      if (decoded['status'] == 'succeeded') {
        return BuyerResult(success: false, statusCode: code, message: 'This order is already paid.');
      }
      return BuyerResult(success: false, statusCode: code, message: 'GCash gave no payment page. Please try again.');
    }
    final message = switch (code) {
      503 => 'Payments are not switched on yet. Please try again later.',
      502 => 'GCash couldn\'t start the payment. Please try again.',
      _ => serverMessage(decoded, code, fallback: 'Couldn\'t start the payment (HTTP $code).'),
    };
    return BuyerResult(success: false, statusCode: code, authExpired: code == 401, message: message);
  }

  /// GET v3/orders/{id}/arrival-photo/: a link to the arrival photo that
  /// works for 5 minutes.
  Future<BuyerResult<String>> arrivalPhotoUrl(int orderId) async {
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.get(_url('$_v3OrdersPath$orderId/arrival-photo/'), headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
    } catch (e) {
      return const BuyerResult(success: false, message: _networkMessage);
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    if (code == 200 && decoded is Map<String, dynamic> && decoded['url'] is String) {
      return BuyerResult(success: true, message: '', data: decoded['url'] as String, statusCode: code);
    }
    return BuyerResult(
      success: false,
      statusCode: code,
      authExpired: code == 401,
      message: serverMessage(decoded, code, fallback: 'Couldn\'t load the arrival photo (HTTP $code).'),
    );
  }

  /// POST v3/orders/{id}/report-problem/ with [kind] `short`, `damaged` or
  /// `wrong` and a [note]. Paying pauses until Staff settle it.
  Future<BuyerResult<BuyerOrder>> reportProblem(int orderId, {required String kind, required String note}) =>
      _postV3Order('$orderId/report-problem/', {'kind': kind, 'note': note}, 'Couldn\'t send the report');

  /// POST v3/orders/{id}/unchosen-choice/ with `cancel`: no Mover chose the
  /// delivery and the buyer cancels it (free, no Violation).
  Future<BuyerResult<BuyerOrder>> cancelUnchosen(int orderId) =>
      _postV3Order('$orderId/unchosen-choice/', {'choice': 'cancel'}, 'Couldn\'t cancel the order');

  Future<BuyerResult<BuyerOrder>> _postV3Order(String path, Map<String, Object?> body, String failure) async {
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http
            .post(_url('$_v3OrdersPath$path'), headers: AuthService.authenticatedHeaders, body: jsonEncode(body))
            .timeout(_timeout),
      );
    } catch (e) {
      return const BuyerResult(success: false, message: _networkMessage);
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    if (code == 200 && decoded is Map<String, dynamic>) {
      return BuyerResult(success: true, message: '', data: BuyerOrder.fromJson(decoded), statusCode: code);
    }
    return BuyerResult(
      success: false,
      statusCode: code,
      authExpired: code == 401,
      message: serverMessage(decoded, code, fallback: '$failure (HTTP $code).'),
    );
  }

  /// POST strikes/{id}/review/: asks Staff to look at a Violation again (once,
  /// within 30 days of it).
  Future<BuyerResult<bool>> askStrikeReview(int strikeId, String reason) async {
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http
            .post(
              _url('$_strikesPath$strikeId/review/'),
              headers: AuthService.authenticatedHeaders,
              body: jsonEncode({'reason': reason}),
            )
            .timeout(_timeout),
      );
    } catch (e) {
      return const BuyerResult(success: false, message: _networkMessage);
    }
    final code = response.statusCode;
    if (code == 200 || code == 201) return BuyerResult(success: true, message: '', data: true, statusCode: code);
    return BuyerResult(
      success: false,
      statusCode: code,
      authExpired: code == 401,
      message: serverMessage(_decode(response.body), code, fallback: 'Couldn\'t ask for a review (HTTP $code).'),
    );
  }

  /// GET strikes/: the buyer's Violations and the Unpaid Orders that block new
  /// proposals.
  Future<BuyerResult<BuyerStanding>> fetchStanding() async {
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.get(_url(_strikesPath), headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
    } catch (e) {
      return const BuyerResult(success: false, message: _networkMessage);
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    if (code == 200 && decoded is Map<String, dynamic>) {
      return BuyerResult(success: true, message: '', data: BuyerStanding.fromJson(decoded), statusCode: code);
    }
    return BuyerResult(
      success: false,
      statusCode: code,
      authExpired: code == 401,
      message: serverMessage(decoded, code, fallback: 'Couldn\'t load your Violations (HTTP $code).'),
    );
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

/// The price of a quantity before proposing (GET v3/listings/{id}/quote/).
class V3Quote {
  final double? quantityKg;
  final double? agreedPricePerKg;
  final String? fulfilment;
  final double? produceTotal;
  final double? distanceKm;
  final double? deliveryFee;
  final double? total;
  final String? routeAttribution;

  const V3Quote({
    this.quantityKg,
    this.agreedPricePerKg,
    this.fulfilment,
    this.produceTotal,
    this.distanceKm,
    this.deliveryFee,
    this.total,
    this.routeAttribution,
  });

  static double? _d(dynamic v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

  factory V3Quote.fromJson(Map<String, dynamic> json) => V3Quote(
        quantityKg: _d(json['quantity_kg']),
        agreedPricePerKg: _d(json['agreed_price_per_kg']),
        fulfilment: json['fulfilment']?.toString(),
        produceTotal: _d(json['produce_total']),
        distanceKm: _d(json['distance_km']),
        deliveryFee: _d(json['delivery_fee']),
        total: _d(json['total']),
        routeAttribution: json['route_attribution']?.toString(),
      );
}

/// One Violation on the buyer's account.
typedef BuyerStrike = AccountStrike;

/// The buyer's standing: Violations, and Orders closed as Unpaid that keep them
/// from proposing new Orders.
class BuyerStanding {
  final List<BuyerStrike> strikes;
  final List<({int? orderId, String cropName, String? nextStep})> unpaidBlocks;

  /// The Violations that still count (not removed after a review).
  int get activeCount => strikes.where((s) => !s.removed).length;

  const BuyerStanding({this.strikes = const [], this.unpaidBlocks = const []});

  bool get blocked => unpaidBlocks.isNotEmpty;

  factory BuyerStanding.fromJson(Map<String, dynamic> json) {
    final blocks = <({int? orderId, String cropName, String? nextStep})>[];
    final rawBlocks = json['unpaid_blocks'];
    if (rawBlocks is List) {
      for (final b in rawBlocks) {
        if (b is! Map) continue;
        blocks.add((
          orderId: b['order_id'] is num ? (b['order_id'] as num).toInt() : null,
          cropName: b['crop_name']?.toString() ?? '',
          nextStep: b['next_step'] is String && (b['next_step'] as String).trim().isNotEmpty
              ? (b['next_step'] as String).trim()
              : null,
        ));
      }
    }
    return BuyerStanding(strikes: AccountStrike.listFrom(json['strikes']), unpaidBlocks: blocks);
  }
}
