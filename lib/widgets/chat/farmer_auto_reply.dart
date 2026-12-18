import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/conversation_models.dart';

/// Contextual auto-replies a bulk buyer sees when the farmer seems offline.
///
/// The backend has no online/last-seen status or away messages yet, so a
/// farmer counts as offline when they have not sent a message in this chat
/// within [offlineAfter]. The reply is shown only in the buyer's chat,
/// clearly labelled "Auto-reply • Farmer is currently offline", and is never
/// sent to the server as if the farmer had written it. At most one per chat
/// per app session, so it never spams.
class FarmerAutoReply {
  FarmerAutoReply._();

  static const String label = 'Auto-reply • Farmer is currently offline';

  static const Duration offlineAfter = Duration(minutes: 15);

  /// Chats that already got an auto-reply since the app started.
  static final Set<int> _replied = {};

  static final RegExp _orderWords = RegExp(
    r'\b(order|orders|ordered|bulk|reserve|reservation|reserved)\b',
    caseSensitive: false,
  );
  static final RegExp _stockWords = RegExp(
    r'\b(price|prices|presyo|magkano|stock|stocks|available|harvest|harvesting|ani|kg|kgs|kilo|kilos|delivery|deliver|deliveries)\b',
    caseSensitive: false,
  );

  /// The auto-reply text for [buyerMessage], or null when the farmer was
  /// active recently or this chat already got one.
  static String? replyFor({
    required int conversationId,
    required String farmerName,
    required String buyerMessage,
    required DateTime? lastFarmerMessageAt,
    DateTime? now,
  }) {
    if (_replied.contains(conversationId)) return null;
    final current = now ?? DateTime.now();
    if (lastFarmerMessageAt != null && current.difference(lastFarmerMessageAt) < offlineAfter) return null;
    _replied.add(conversationId);
    return textFor(farmerName, buyerMessage);
  }

  /// Order / bulk inquiries first, then price / stock / harvest / delivery
  /// questions; everything else gets the greeting.
  static String textFor(String farmerName, String buyerMessage) {
    if (_orderWords.hasMatch(buyerMessage)) {
      return 'Thank you for your order/bulk inquiry! Once I\'m back online, I will review your requested volume '
          'and delivery schedule and confirm the details with you shortly.';
    }
    if (_stockWords.hasMatch(buyerMessage)) {
      return 'For current stock, price per kg, and expected harvest/delivery dates, you can check my active crop '
          'listings directly on my AniHatid profile. Feel free to leave your target quantity (in kg) and '
          'preferred delivery date here so I can confirm right away!';
    }
    final name = farmerName.trim().isEmpty ? 'the farmer' : farmerName.trim();
    return 'Magandang araw! Thank you for messaging $name\'s farm. I am currently away from my phone or out in '
        'the field, but I have received your inquiry and will reply as soon as I\'m back online.';
  }

  /// Label on the farmer's side for a reply the buyer saw.
  static const String farmerSideLabel = 'Auto-reply the buyer saw while you were offline';

  /// Messages the buyer's app sends by itself (the order summary from the
  /// cart and the cancel reason). The buyer gets no auto-reply for these.
  static bool isAutomaticBuyerMessage(String body) {
    final text = body.trimLeft();
    return text.startsWith('Hi! I just placed an order on AniHatid') || text.startsWith('I cancelled order ');
  }

  /// The auto-replies the buyer saw in this chat, worked out again on the
  /// farmer's phone (the replies are never stored on the server). It uses
  /// the buyer's rule: a buyer message sent when the farmer had not written
  /// for [offlineAfter] gets one reply, and then no more until the farmer
  /// writes again. [messages] are oldest first; [isFarmer] tells which ones
  /// the farmer sent.
  static List<({int afterMessageId, String text})> farmerSideReplies({
    required List<ChatMessage> messages,
    required bool Function(ChatMessage message) isFarmer,
    required String farmerName,
  }) {
    final replies = <({int afterMessageId, String text})>[];
    DateTime? lastFarmerAt;
    var answered = false;
    for (final m in messages) {
      if (isFarmer(m)) {
        lastFarmerAt = m.createdAt ?? lastFarmerAt;
        answered = false;
        continue;
      }
      if (answered || isAutomaticBuyerMessage(m.body)) continue;
      if (m.body.trim().isEmpty && m.imageIds.isEmpty) continue;
      final at = m.createdAt;
      if (lastFarmerAt != null && at != null && at.difference(lastFarmerAt) < offlineAfter) continue;
      replies.add((afterMessageId: m.id, text: textFor(farmerName, m.body)));
      answered = true;
    }
    return replies;
  }

  /// Forget the per-session cooldown (on logout). Saved replies stay on the
  /// phone under each account, so they come back after the next login.
  static void reset() => _replied.clear();

  // --- Keeping the replies -------------------------------------------------
  //
  // The reply is shown only on the buyer's phone, so it is saved there (per
  // account and chat) and shown again under the same message whenever the
  // chat is opened.

  /// At most this many replies are kept per chat (the newest).
  static const int _maxSavedPerChat = 30;

  static String _key(String? myUserId, int conversationId) =>
      'farmer_auto_replies_v1_${myUserId ?? 'anon'}_$conversationId';

  /// Replies saved for this chat: which message each one answers, and its text.
  static Future<List<({int afterMessageId, String text})>> savedFor(String? myUserId, int conversationId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(myUserId, conversationId));
      if (raw == null) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [
        for (final e in list)
          if (e is Map && e['after'] is int && e['text'] is String)
            (afterMessageId: e['after'] as int, text: e['text'] as String),
      ];
    } catch (e) {
      debugPrint('Couldn\'t read saved auto-replies: $e');
      return const [];
    }
  }

  /// Saves a reply shown under message [afterMessageId] of this chat.
  static Future<void> remember(String? myUserId, int conversationId, int afterMessageId, String text) async {
    try {
      final saved = List.of(await savedFor(myUserId, conversationId));
      if (saved.any((r) => r.afterMessageId == afterMessageId)) return;
      saved.add((afterMessageId: afterMessageId, text: text));
      final kept = saved.length > _maxSavedPerChat ? saved.sublist(saved.length - _maxSavedPerChat) : saved;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key(myUserId, conversationId),
        jsonEncode([for (final r in kept) {'after': r.afterMessageId, 'text': r.text}]),
      );
    } catch (e) {
      debugPrint('Couldn\'t save the auto-reply: $e');
    }
  }
}
