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

  /// Forget the per-session cooldown (on logout).
  static void reset() => _replied.clear();
}
