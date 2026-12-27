/// A Strike Review: Staff look at one Strike again when its owner asks.
class StrikeReview {
  /// `asked` (waiting for Staff), `removed` or `kept`.
  final String state;
  final String? reason;

  /// What Staff answered; null until they decide.
  final String? reply;

  const StrikeReview({required this.state, this.reason, this.reply});

  static StrikeReview? tryParse(dynamic json) {
    if (json is! Map) return null;
    final state = _text(json['state']);
    if (state == null) return null;
    return StrikeReview(state: state, reason: _text(json['reason']), reply: _text(json['reply']));
  }
}

/// One Strike on a buyer's or a logistics company's account
/// (`GET businesses/strikes/` and `GET movers/strikes/` send the same item).
class AccountStrike {
  final int? id;
  final int? orderId;

  /// `late_withdrawal`, `late_payment`, `staff_cancellation`,
  /// `uncollected_pickup` (buyer); `late_release`, `no_show` (logistics).
  final String reason;
  final String reasonLabel;
  final String? note;

  /// What to do now, in the server's words.
  final String? nextStep;
  final DateTime? createdAt;

  /// Staff removed it after a review: it no longer counts.
  final bool removed;
  final StrikeReview? review;

  /// A review can still be asked, until [reviewUntil].
  final bool canAskReview;
  final DateTime? reviewUntil;

  const AccountStrike({
    this.id,
    this.orderId,
    required this.reason,
    required this.reasonLabel,
    this.note,
    this.nextStep,
    this.createdAt,
    this.removed = false,
    this.review,
    this.canAskReview = false,
    this.reviewUntil,
  });

  String get label => reasonLabel;

  static AccountStrike? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _int(json['strike_id']);
    if (id == null) return null;
    final reason = _text(json['reason']) ?? '';
    return AccountStrike(
      id: id,
      orderId: _int(json['order_id']),
      reason: reason,
      reasonLabel: _text(json['reason_label']) ??
          switch (reason) {
            'late_release' => 'Gave a delivery back less than 24 hours before pickup',
            'no_show' => 'Did not show up at the Farm',
            _ => 'Strike',
          },
      note: _text(json['note']),
      nextStep: _text(json['next_step']),
      createdAt: _date(json['created_at']),
      removed: json['removed'] == true,
      review: StrikeReview.tryParse(json['review']),
      canAskReview: json['can_ask_review'] == true,
      reviewUntil: _date(json['review_until']),
    );
  }

  /// Every readable Strike of a `strikes` list, as the server ordered them.
  static List<AccountStrike> listFrom(dynamic json) =>
      json is List ? json.map(tryParse).whereType<AccountStrike>().toList() : const [];
}

String? _text(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
int? _int(dynamic v) => v is num ? v.toInt() : (v is String ? int.tryParse(v.trim()) : null);
DateTime? _date(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
