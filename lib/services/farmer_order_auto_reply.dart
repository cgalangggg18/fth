import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/farmer_order_model.dart';
import 'conversation_service.dart';

/// Sends the buyer an automatic thank-you from the farmer's account for each
/// new order, in their chat, so both of them see it.
///
/// The farmer's app sends it when it notices the order: on its 60-second
/// order check while the app is open, or when the app is opened next. Each
/// order gets at most one reply. The first time this runs for a farmer, the
/// orders already there are only recorded, so earlier buyers are not
/// messaged. The farmer can turn it off in Profile.
class FarmerOrderAutoReply extends ChangeNotifier {
  FarmerOrderAutoReply._();
  static final FarmerOrderAutoReply instance = FarmerOrderAutoReply._();

  static String _enabledKey(String userId) => 'farmer_order_auto_reply_on_$userId';
  static String _sentKey(String userId) => 'farmer_order_auto_reply_sent_v1_$userId';

  /// At most this many order ids are remembered (oldest dropped first).
  static const int _maxIds = 1000;

  static final NumberFormat _kg = NumberFormat('#,##0.##');

  String? _userId;
  bool _loaded = false;
  bool _enabled = true;

  /// Orders that existed when this first ran for the farmer are never
  /// answered: every order id up to this one (numeric ids).
  int? _baselineMaxId;
  bool _hasRecord = false;

  /// Orders already answered (or recorded at the baseline).
  final Set<String> _done = {};

  /// Orders being answered right now, so a quick second check can't answer
  /// the same order twice.
  final Set<String> _sending = {};

  bool get enabled => _enabled;

  /// Loads [userId]'s setting and the orders already answered.
  Future<void> attach(String? userId) async {
    if (_loaded && userId == _userId) return;
    _userId = userId;
    _loaded = false;
    _enabled = true;
    _baselineMaxId = null;
    _hasRecord = false;
    _done.clear();
    _sending.clear();
    if (userId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (userId != _userId) return;
      _enabled = prefs.getBool(_enabledKey(userId)) ?? true;
      final raw = prefs.getString(_sentKey(userId));
      if (raw != null) {
        final map = jsonDecode(raw);
        if (map is Map) {
          _hasRecord = true;
          _baselineMaxId = map['baseline_max_id'] is int ? map['baseline_max_id'] as int : null;
          if (map['ids'] is List) _done.addAll((map['ids'] as List).map((e) => e.toString()));
        }
      }
    } catch (e) {
      debugPrint('Couldn\'t read the order auto-reply record: $e');
    }
    _loaded = true;
    notifyListeners();
  }

  /// Turns the automatic order reply on or off for this farmer.
  Future<void> setEnabled(bool on) async {
    _enabled = on;
    notifyListeners();
    final userId = _userId;
    if (userId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_enabledKey(userId), on);
    } catch (e) {
      debugPrint('Couldn\'t save the order auto-reply setting: $e');
    }
  }

  /// Forgets everything (on logout).
  void reset() {
    _userId = null;
    _loaded = false;
    _enabled = true;
    _baselineMaxId = null;
    _hasRecord = false;
    _done.clear();
    _sending.clear();
  }

  /// Call with every freshly loaded order list. Answers the new ones.
  Future<void> process(List<FarmerOrderModel> orders) async {
    final userId = _userId;
    if (!_loaded || userId == null) return;

    if (!_hasRecord) {
      // First run for this farmer: what is there now is old news.
      int? maxId;
      for (final o in orders) {
        final id = o.numericId;
        if (id != null && (maxId == null || id > maxId)) maxId = id;
        if (o.orderId.isNotEmpty) _done.add(o.orderId);
      }
      _baselineMaxId = maxId;
      _hasRecord = true;
      await _save(userId);
      return;
    }
    if (!_enabled) return;

    for (final o in orders) {
      if (userId != _userId) return; // logged out meanwhile
      if (!_isNew(o)) continue;
      final buyerId = o.buyerId?.trim();
      if (buyerId == null || buyerId.isEmpty || o.isCancelled) {
        // Nobody to message, or nothing to thank for: don't try again.
        _done.add(o.orderId);
        continue;
      }
      _sending.add(o.orderId);
      try {
        final chat = await ConversationService.farmer.startConversation(buyerId);
        await ConversationService.farmer.sendMessage(chat.id, body: textFor(o));
        _done.add(o.orderId);
      } on ConversationException catch (e) {
        debugPrint('Order auto-reply for ${o.orderId} not sent: ${e.message}');
        // A buyer who can't be messaged (blocked, unavailable) is not tried
        // again; a network problem is tried at the next order check.
        if (e.recipientUnavailable) _done.add(o.orderId);
      } catch (e) {
        debugPrint('Order auto-reply for ${o.orderId} failed: ${e.runtimeType}');
      } finally {
        _sending.remove(o.orderId);
      }
    }
    await _save(userId);
  }

  bool _isNew(FarmerOrderModel o) {
    if (o.orderId.isEmpty || _done.contains(o.orderId) || _sending.contains(o.orderId)) return false;
    final id = o.numericId;
    final baseline = _baselineMaxId;
    return id == null || baseline == null || id > baseline;
  }

  /// "Salamat po sa inyong order #12 (Tomato, 10 kg)! …", in Filipino and
  /// English, marked as automatic.
  static String textFor(FarmerOrderModel o) {
    final crop = o.cropName == 'Crop not specified' ? null : o.cropName;
    final kg = o.quantityKg == null ? null : '${_kg.format(o.quantityKg!)} kg';
    final what = [?crop, ?kg].join(', ');
    final ref = o.orderId.isEmpty ? 'order' : 'order #${o.orderId}';
    final detail = what.isEmpty ? '' : ' ($what)';
    return 'Salamat po sa inyong $ref$detail! Natanggap ko na po ito, at sasagutin ko ito sa app sa lalong madaling panahon.\n\n'
        'Thank you for your $ref$detail! I have received it and will accept or decline it in the app soon.\n\n'
        '(Automatic reply)';
  }

  Future<void> _save(String userId) async {
    while (_done.length > _maxIds) {
      _done.remove(_done.first);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _sentKey(userId),
        jsonEncode({'baseline_max_id': _baselineMaxId, 'ids': _done.toList()}),
      );
    } catch (e) {
      debugPrint('Couldn\'t save the order auto-reply record: $e');
    }
  }
}
