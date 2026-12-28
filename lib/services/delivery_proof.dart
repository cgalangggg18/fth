import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';

/// What a driver already did at the farm or at the buyer when the signal was
/// gone: the matched QR, and the arrival photo. Kept on the phone so nobody
/// has to scan or take the photo again once the driver is back online (the
/// farmer or buyer may be far away by then).
///
/// Nothing is ever sent by itself: the driver taps the button again. Saved
/// per account, for [keepFor], and wiped on logout.
class DeliveryProof {
  DeliveryProof._();

  static const String _prefix = 'delivery_proof:';

  /// After this a QR must be scanned again.
  static const Duration keepFor = Duration(days: 2);

  static String? _key(int orderId, bool atFarm) {
    final user = AuthService.currentUserData;
    final id = (user?['user_id'] ?? user?['id'])?.toString();
    if (id == null || id.isEmpty) return null;
    return '$_prefix$id:${atFarm ? 'farm' : 'buyer'}:$orderId';
  }

  /// The QR of [orderId] matched at the farm ([atFarm]) or at the buyer.
  static Future<void> save(int orderId, {required bool atFarm, String? photoPath}) async {
    final key = _key(orderId, atFarm);
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode({'at': DateTime.now().toIso8601String(), 'photo': photoPath}));
    } catch (e) {
      debugPrint('Delivery proof not saved: ${e.runtimeType}');
    }
  }

  /// The saved scan (and photo), or null when the QR must be scanned.
  static Future<({String? photoPath})?> load(int orderId, {required bool atFarm, DateTime? now}) async {
    final key = _key(orderId, atFarm);
    if (key == null) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final at = DateTime.tryParse('${map['at']}');
      if (at == null || (now ?? DateTime.now()).difference(at) > keepFor) {
        await prefs.remove(key);
        return null;
      }
      return (photoPath: map['photo'] as String?);
    } catch (e) {
      return null;
    }
  }

  static Future<void> forget(int orderId, {required bool atFarm}) async {
    final key = _key(orderId, atFarm);
    if (key == null) return;
    try {
      await (await SharedPreferences.getInstance()).remove(key);
    } catch (e) {
      debugPrint('Delivery proof not cleared: ${e.runtimeType}');
    }
  }

  /// Forgets everything (logout).
  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((k) => k.startsWith(_prefix)).toList()) {
        await prefs.remove(key);
      }
    } catch (e) {
      debugPrint('Delivery proof not cleared: ${e.runtimeType}');
    }
  }
}
