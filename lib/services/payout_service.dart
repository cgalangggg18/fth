import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'auth_service.dart';

// Where a Farmer's or Mover's money goes (v3).
//
//   GET  {role}/payout-number/   {"gcash_number", "pending_change"}
//   PUT  {role}/payout-number/   {"gcash_number"} -> outcome set / requested / unchanged
//   GET  {role}/payouts/         {"paid_out_total", "upcoming_total", "payouts": [...]}
//
// {role} is /api/farmers or /api/movers. Buyers have no payouts.

enum PayoutRole { farmer, mover }

/// The GCash number Payouts go to, and a change waiting for Staff.
class PayoutNumber {
  final String? gcashNumber;
  final String? pendingNumber;
  final DateTime? pendingSince;

  const PayoutNumber({this.gcashNumber, this.pendingNumber, this.pendingSince});

  static PayoutNumber fromJson(Map<String, dynamic> json) {
    final pending = json['pending_change'];
    String? text(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    final since = pending is Map ? text(pending['requested_at']) : null;
    return PayoutNumber(
      gcashNumber: text(json['gcash_number']),
      pendingNumber: pending is Map ? text(pending['gcash_number']) : null,
      pendingSince: since == null ? null : DateTime.tryParse(since)?.toLocal(),
    );
  }
}

/// One Payout: the Farmer's share of an Order, or a Delivery Fee.
class Payout {
  final int id;
  final int? orderId;

  /// `farmer` or `delivery_fee`.
  final String kind;
  final String kindLabel;
  final double amount;

  /// `succeeded`, `no_number`, `pending`, `sending`, `sent`, `failed`, `cancelled`.
  final String status;
  final String statusLabel;
  final DateTime? createdAt;
  final DateTime? completedAt;

  const Payout({
    required this.id,
    required this.kind,
    required this.kindLabel,
    required this.amount,
    required this.status,
    required this.statusLabel,
    this.orderId,
    this.createdAt,
    this.completedAt,
  });

  bool get isPaidOut => status == 'succeeded';

  /// Waiting because there is no payout number yet.
  bool get needsNumber => status == 'no_number';

  static Payout? tryParse(dynamic json) {
    if (json is! Map) return null;
    int? asInt(dynamic v) => v is int ? v : int.tryParse('${v ?? ''}');
    double asDouble(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
    DateTime? when(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
    final id = asInt(json['payout_id']);
    if (id == null) return null;
    final kind = '${json['kind'] ?? ''}';
    final status = '${json['status'] ?? ''}';
    return Payout(
      id: id,
      orderId: asInt(json['order_id']),
      kind: kind,
      kindLabel: json['kind_label'] is String
          ? json['kind_label'] as String
          : (kind == 'delivery_fee' ? 'Delivery Fee Payout' : 'Farmer Payout'),
      amount: asDouble(json['amount']),
      status: status,
      statusLabel: json['status_label'] is String ? json['status_label'] as String : status,
      createdAt: when(json['created_at']),
      completedAt: when(json['completed_at']),
    );
  }
}

class PayoutSummary {
  final double paidOutTotal;
  final double upcomingTotal;
  final List<Payout> payouts;

  const PayoutSummary({required this.paidOutTotal, required this.upcomingTotal, required this.payouts});

  static PayoutSummary fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
    final rows = json['payouts'];
    return PayoutSummary(
      paidOutTotal: asDouble(json['paid_out_total']),
      upcomingTotal: asDouble(json['upcoming_total']),
      payouts: rows is List ? rows.map(Payout.tryParse).whereType<Payout>().toList() : const [],
    );
  }
}

class PayoutResult<T> {
  final bool success;
  final String message;
  final T? data;
  final bool authExpired;
  final int statusCode;

  const PayoutResult({required this.success, this.message = '', this.data, this.authExpired = false, this.statusCode = 0});
}

class PayoutService {
  PayoutService._(this.role);

  static final PayoutService farmer = PayoutService._(PayoutRole.farmer);
  static final PayoutService mover = PayoutService._(PayoutRole.mover);

  static PayoutService of(PayoutRole role) => role == PayoutRole.farmer ? farmer : mover;

  final PayoutRole role;

  static const Duration _timeout = Duration(seconds: 25);
  static const String _networkMessage = 'Couldn\'t reach the server. Check your internet connection and try again.';

  String get _prefix => role == PayoutRole.farmer ? '/api/farmers' : '/api/movers';
  Uri _url(String path) => Uri.parse('${ApiConstants.baseUrl}$_prefix/$path');

  static dynamic _decode(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  /// The server's error text: `detail`, or the first field error.
  static String _message(dynamic decoded, int code, String fallback) {
    if (decoded is Map) {
      final detail = decoded['detail'];
      if (detail is String && detail.trim().isNotEmpty) return detail.trim();
      for (final value in decoded.values) {
        if (value is List && value.isNotEmpty && value.first is String) return value.first as String;
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
    }
    if (code == 401) return 'Your session has expired. Please log in again.';
    return fallback;
  }

  Future<PayoutResult<PayoutNumber>> fetchNumber() async {
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.get(_url('payout-number/'), headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
    } catch (e) {
      debugPrint('GET payout-number failed: ${e.runtimeType}');
      return const PayoutResult(success: false, message: _networkMessage);
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    if (code == 200 && decoded is Map<String, dynamic>) {
      return PayoutResult(success: true, data: PayoutNumber.fromJson(decoded), statusCode: code);
    }
    return PayoutResult(
      success: false,
      statusCode: code,
      authExpired: code == 401,
      message: _message(decoded, code, 'Couldn\'t load your payout number (HTTP $code).'),
    );
  }

  /// Sets the first number (at once) or asks Staff to change it. [message]
  /// says which happened.
  Future<PayoutResult<PayoutNumber>> saveNumber(String gcashNumber) async {
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http
            .put(
              _url('payout-number/'),
              headers: AuthService.authenticatedHeaders,
              body: jsonEncode({'gcash_number': gcashNumber}),
            )
            .timeout(_timeout),
      );
    } catch (e) {
      debugPrint('PUT payout-number failed: ${e.runtimeType}');
      return const PayoutResult(success: false, message: _networkMessage);
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    if ((code == 200 || code == 202) && decoded is Map<String, dynamic>) {
      final outcome = decoded['outcome'];
      final message = switch (outcome) {
        'set' => 'Your GCash payout number was saved.',
        'requested' => 'Staff will check the new number. Payouts go to your current number until it is approved.',
        _ => 'Your payout number is unchanged.',
      };
      return PayoutResult(success: true, message: message, data: PayoutNumber.fromJson(decoded), statusCode: code);
    }
    return PayoutResult(
      success: false,
      statusCode: code,
      authExpired: code == 401,
      message: _message(decoded, code, 'Couldn\'t save the number (HTTP $code).'),
    );
  }

  Future<PayoutResult<PayoutSummary>> fetchPayouts() async {
    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(
        () => http.get(_url('payouts/'), headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
    } catch (e) {
      debugPrint('GET payouts failed: ${e.runtimeType}');
      return const PayoutResult(success: false, message: _networkMessage);
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    if (code == 200 && decoded is Map<String, dynamic>) {
      return PayoutResult(success: true, data: PayoutSummary.fromJson(decoded), statusCode: code);
    }
    return PayoutResult(
      success: false,
      statusCode: code,
      authExpired: code == 401,
      message: _message(decoded, code, 'Couldn\'t load your payouts (HTTP $code).'),
    );
  }
}
