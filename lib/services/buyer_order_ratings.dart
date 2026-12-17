import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One star rating + review a bulk buyer gave a farmer for a delivered order.
class FarmerRating {
  final String orderKey;
  final String farmerId;
  final int stars;
  final String review;
  final DateTime ratedAt;

  const FarmerRating({
    required this.orderKey,
    required this.farmerId,
    required this.stars,
    required this.review,
    required this.ratedAt,
  });

  Map<String, dynamic> toJson() => {
        'order': orderKey,
        'farmer': farmerId,
        'stars': stars,
        'review': review,
        'rated_at': ratedAt.toUtc().toIso8601String(),
      };

  static FarmerRating? fromJson(Map<String, dynamic> json) {
    final order = json['order']?.toString();
    final stars = int.tryParse('${json['stars']}');
    if (order == null || stars == null || stars < 1 || stars > 5) return null;
    return FarmerRating(
      orderKey: order,
      farmerId: (json['farmer'] ?? '').toString(),
      stars: stars,
      review: (json['review'] ?? '').toString(),
      ratedAt: DateTime.tryParse('${json['rated_at']}')?.toLocal() ?? DateTime.now(),
    );
  }
}

/// Ratings the buyer gave farmers after delivery, kept on the phone per
/// buyer account. The backend has a farmer `average_rating` column but no
/// endpoint to submit ratings yet, so these are not shared with other
/// buyers until it does.
class OrderRatings extends ChangeNotifier {
  OrderRatings._();

  static final OrderRatings instance = OrderRatings._();

  static String storageKey(String accountId) => 'buyer_order_ratings_v1_$accountId';

  final Map<String, FarmerRating> _byOrder = {};
  String? _accountId;

  FarmerRating? forOrder(String orderKey) => _byOrder[orderKey];

  /// Average stars and count of this buyer's ratings for [farmerId].
  ({double average, int count})? summaryFor(String? farmerId) {
    final id = farmerId?.trim();
    if (id == null || id.isEmpty) return null;
    final mine = _byOrder.values.where((r) => r.farmerId == id).toList();
    if (mine.isEmpty) return null;
    final total = mine.fold<int>(0, (sum, r) => sum + r.stars);
    return (average: total / mine.length, count: mine.length);
  }

  Future<void> attach(String? accountId) async {
    final id = accountId?.trim();
    if (id == null || id.isEmpty || id == _accountId) return;
    _accountId = id;
    _byOrder.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey(id));
      if (raw != null && _accountId == id) {
        final list = jsonDecode(raw);
        if (list is List) {
          for (final item in list) {
            if (item is! Map) continue;
            final rating = FarmerRating.fromJson(Map<String, dynamic>.from(item));
            if (rating != null) _byOrder[rating.orderKey] = rating;
          }
        }
      }
    } catch (e) {
      debugPrint('Couldn\'t read order ratings: $e');
    }
    notifyListeners();
  }

  Future<bool> save(FarmerRating rating) async {
    _byOrder[rating.orderKey] = rating;
    notifyListeners();
    final account = _accountId;
    if (account == null) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.setString(storageKey(account), jsonEncode([for (final r in _byOrder.values) r.toJson()]));
    } catch (e) {
      debugPrint('Couldn\'t store order rating: $e');
      return false;
    }
  }

  void reset() {
    _accountId = null;
    _byOrder.clear();
    notifyListeners();
  }
}
