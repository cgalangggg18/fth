import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/buyer_order.dart';
import '../models/conversation_models.dart';
import '../models/farmer_order_model.dart';
import 'conversation_inbox.dart';
import 'conversation_service.dart';

// Farmer accepts or declines an order, carried by chat.
//
// The backend has no accept/decline step (orders go straight to Reserved,
// and only the buyer can cancel). So the farmer's answer is sent as a chat
// message whose first line both apps understand:
//
//   ✅ Order #12 accepted
//   ❌ Order #12 declined
//
// The farmer's app remembers what it answered; the buyer's app reads the
// farmer's new messages and shows "Confirmed by farmer", or "Declined by
// farmer" with a Cancel order button. Only messages sent by that order's own
// farmer count, so nobody else can confirm or decline it.

enum OrderDecision { accepted, declined }

class OrderDecisionInfo {
  final OrderDecision decision;

  /// The farmer's reason, for a decline.
  final String? reason;
  final DateTime? at;

  const OrderDecisionInfo(this.decision, {this.reason, this.at});

  Map<String, dynamic> toJson() => {
        'd': decision == OrderDecision.accepted ? 'a' : 'd',
        if (reason != null) 'r': reason,
        if (at != null) 't': at!.toIso8601String(),
      };

  static OrderDecisionInfo? fromJson(dynamic json) {
    if (json is! Map) return null;
    final d = json['d'];
    if (d != 'a' && d != 'd') return null;
    return OrderDecisionInfo(
      d == 'a' ? OrderDecision.accepted : OrderDecision.declined,
      reason: json['r'] is String ? json['r'] as String : null,
      at: json['t'] is String ? DateTime.tryParse(json['t'] as String) : null,
    );
  }
}

/// The message format, shared by both apps.
class OrderDecisionMessages {
  OrderDecisionMessages._();

  static final RegExp _firstLine = RegExp(r'^\s*(?:✅|❌)?\s*Order #(\d+) (accepted|declined)\b', caseSensitive: false);
  static final RegExp _reasonLine = RegExp(r'^(?:Reason|Dahilan): (.+)$', multiLine: true);

  /// (order id, decision) from a farmer's message, or null.
  static (String, OrderDecisionInfo)? parse(ChatMessage message) {
    final m = _firstLine.firstMatch(message.body);
    if (m == null) return null;
    final accepted = m.group(2)!.toLowerCase() == 'accepted';
    final reason = accepted ? null : _reasonLine.firstMatch(message.body)?.group(1)?.trim();
    return (
      m.group(1)!,
      OrderDecisionInfo(
        accepted ? OrderDecision.accepted : OrderDecision.declined,
        reason: reason,
        at: message.createdAt,
      ),
    );
  }

  static String _what(FarmerOrderModel o) {
    final crop = o.cropName == 'Crop not specified' ? null : o.cropName;
    final kg = o.quantityKg == null ? null : '${o.quantityKg!.toStringAsFixed(o.quantityKg! % 1 == 0 ? 0 : 1)} kg';
    final what = [?crop, ?kg].join(', ');
    return what.isEmpty ? '' : ' ($what)';
  }

  static String accepted(FarmerOrderModel o) {
    final what = _what(o);
    return '✅ Order #${o.orderId} accepted\n'
        'Tinanggap ko po ang inyong order #${o.orderId}$what. Ihahanda ko na po ito para sa delivery.\n'
        'I accepted your order #${o.orderId}$what and will prepare it for delivery.';
  }

  static String declined(FarmerOrderModel o, String reason) {
    final what = _what(o);
    final why = reason.trim().isEmpty ? 'No reason given' : reason.trim();
    return '❌ Order #${o.orderId} declined\n'
        'Pasensya na po, hindi ko maibibigay ang order #${o.orderId}$what. '
        'Pakikansela po ito sa inyong Orders para maibalik ang reserba.\n'
        'Sorry, I can\'t fulfil order #${o.orderId}$what. Please cancel it in your Orders tab.\n'
        'Reason: $why';
  }
}

// --- Farmer side -------------------------------------------------------------

/// The farmer's answers to orders, remembered on the phone per account.
class FarmerOrderDecisions extends ChangeNotifier {
  FarmerOrderDecisions._();
  static final FarmerOrderDecisions instance = FarmerOrderDecisions._();

  static String _key(String userId) => 'farmer_order_decisions_v1_$userId';

  String? _userId;
  final Map<String, OrderDecisionInfo> _decided = {};
  final Set<String> _sending = {};

  OrderDecisionInfo? forOrder(String orderId) => _decided[orderId];
  bool isSending(String orderId) => _sending.contains(orderId);

  Future<void> attach(String? userId) async {
    if (userId == _userId) return;
    _userId = userId;
    _decided.clear();
    _sending.clear();
    if (userId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(userId));
      if (raw != null && userId == _userId) {
        final map = jsonDecode(raw);
        if (map is Map) {
          map.forEach((k, v) {
            final info = OrderDecisionInfo.fromJson(v);
            if (info != null) _decided[k.toString()] = info;
          });
        }
      }
    } catch (e) {
      debugPrint('Couldn\'t read order decisions: $e');
    }
    notifyListeners();
  }

  void reset() {
    _userId = null;
    _decided.clear();
    _sending.clear();
  }

  /// Sends the buyer the farmer's answer. Returns null when sent, else a
  /// message for the farmer.
  Future<String?> decide(FarmerOrderModel order, OrderDecision decision, {String reason = ''}) async {
    final buyerId = order.buyerId?.trim();
    final userId = _userId;
    if (buyerId == null || buyerId.isEmpty) return 'This buyer can\'t receive messages, so they can\'t be told.';
    if (userId == null || _sending.contains(order.orderId)) return null;
    _sending.add(order.orderId);
    notifyListeners();
    try {
      final chat = await ConversationService.farmer.startConversation(buyerId);
      await ConversationService.farmer.sendMessage(
        chat.id,
        body: decision == OrderDecision.accepted
            ? OrderDecisionMessages.accepted(order)
            : OrderDecisionMessages.declined(order, reason),
      );
      _decided[order.orderId] = OrderDecisionInfo(
        decision,
        reason: reason.trim().isEmpty ? null : reason.trim(),
        at: DateTime.now(),
      );
      await _save(userId);
      return null;
    } on ConversationException catch (e) {
      return e.message;
    } finally {
      _sending.remove(order.orderId);
      notifyListeners();
    }
  }

  Future<void> _save(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(userId), jsonEncode({for (final e in _decided.entries) e.key: e.value.toJson()}));
    } catch (e) {
      debugPrint('Couldn\'t save order decisions: $e');
    }
  }
}

// --- Buyer side ----------------------------------------------------------------

/// What farmers answered about this buyer's orders, read from their chats.
class BuyerOrderDecisions extends ChangeNotifier {
  BuyerOrderDecisions._();
  static final BuyerOrderDecisions instance = BuyerOrderDecisions._();

  static String _key(String userId) => 'buyer_order_decisions_v1_$userId';

  /// At most this many farmers' chats are read per check, to keep it light.
  static const int _maxChatsPerScan = 6;

  String? _userId;
  final Map<String, OrderDecisionInfo> _decisions = {};

  /// Newest message already read, per chat, so each check reads only new ones.
  final Map<int, int> _readUpTo = {};
  bool _scanning = false;

  OrderDecisionInfo? forOrder(int? orderId) => orderId == null ? null : _decisions['$orderId'];

  Future<void> attach(String? userId) async {
    if (userId == _userId) return;
    _userId = userId;
    _decisions.clear();
    _readUpTo.clear();
    if (userId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(userId));
      if (raw != null && userId == _userId) {
        final map = jsonDecode(raw);
        if (map is Map) {
          final d = map['decisions'];
          if (d is Map) {
            d.forEach((k, v) {
              final info = OrderDecisionInfo.fromJson(v);
              if (info != null) _decisions[k.toString()] = info;
            });
          }
          final r = map['read'];
          if (r is Map) {
            r.forEach((k, v) {
              final chat = int.tryParse(k.toString());
              if (chat != null && v is int) _readUpTo[chat] = v;
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Couldn\'t read farmer answers: $e');
    }
    notifyListeners();
  }

  void reset() {
    _userId = null;
    _decisions.clear();
    _readUpTo.clear();
  }

  /// Reads the new messages from the farmers of [orders] that are still
  /// waiting (Reserved, no trip), using the chats in [inbox].
  Future<void> scan(List<BuyerOrder> orders, ConversationInbox inbox) async {
    final userId = _userId;
    if (userId == null || _scanning) return;
    final waiting = orders.where((o) =>
        o.id != null &&
        o.status == 'reserved' &&
        (o.tripId ?? '').trim().isEmpty &&
        o.farmerId != null &&
        !_decisions.containsKey('${o.id}'));
    final farmerIds = {for (final o in waiting) o.farmerId!.trim()};
    if (farmerIds.isEmpty) return;

    _scanning = true;
    var changed = false;
    try {
      var chatsRead = 0;
      for (final chat in inbox.conversations) {
        if (chatsRead >= _maxChatsPerScan || userId != _userId) break;
        final farmerId = chat.participant.userId?.trim();
        if (farmerId == null || !farmerIds.contains(farmerId)) continue;
        chatsRead++;
        try {
          final messages = await ConversationService.buyer.fetchMessages(chat.id, after: _readUpTo[chat.id] ?? 0);
          for (final m in messages) {
            if (m.id > (_readUpTo[chat.id] ?? 0)) _readUpTo[chat.id] = m.id;
            // Only the farmer's own messages count.
            if (m.senderId?.trim() != farmerId) continue;
            final parsed = OrderDecisionMessages.parse(m);
            if (parsed == null) continue;
            _decisions[parsed.$1] = parsed.$2;
            changed = true;
          }
        } on ConversationException catch (e) {
          debugPrint('Couldn\'t read farmer answers in chat ${chat.id}: ${e.message}');
        }
      }
      await _save(userId);
    } finally {
      _scanning = false;
    }
    if (changed && userId == _userId) notifyListeners();
  }

  Future<void> _save(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key(userId),
        jsonEncode({
          'decisions': {for (final e in _decisions.entries) e.key: e.value.toJson()},
          'read': {for (final e in _readUpTo.entries) '${e.key}': e.value},
        }),
      );
    } catch (e) {
      debugPrint('Couldn\'t save farmer answers: $e');
    }
  }
}
