/// One thing the viewer may do with a v3 Order now (`actions` in the v3
/// Order and Delivery objects, architecture ticket 01):
/// `{"action", "available", "reason", "deadline", "consequence"}`.
class OrderAction {
  /// `withdraw`, `unchosen_choice`, `pay`, `report_problem`, `photo`,
  /// `accept`, `decline`, `picked_up`, `collected`, `arrived`, `choose`,
  /// `add_to_trip`, `give_back`, …
  final String name;

  /// False when it is out of reach only for now; [reasonText] says why.
  final bool available;
  final String? reasonCode;

  /// The server's own words, ready to show.
  final String? reasonText;

  /// `pay_by`, `free_until`, `collect_by` or `choice_until`.
  final String? deadlineKind;
  final DateTime? deadlineAt;

  /// `strike`, `late_strike`, `lapses` or `cancelled`: what happens from
  /// [deadlineAt] on.
  final String? consequenceCode;
  final String? consequenceText;

  const OrderAction({
    required this.name,
    this.available = true,
    this.reasonCode,
    this.reasonText,
    this.deadlineKind,
    this.deadlineAt,
    this.consequenceCode,
    this.consequenceText,
  });

  static String? _text(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

  static OrderAction? tryParse(dynamic json) {
    if (json is! Map) return null;
    final name = _text(json['action']);
    if (name == null) return null;
    final reason = json['reason'];
    final deadline = json['deadline'];
    final consequence = json['consequence'];
    final at = deadline is Map ? _text(deadline['at']) : null;
    return OrderAction(
      name: name,
      available: json['available'] == true,
      reasonCode: reason is Map ? _text(reason['code']) : null,
      reasonText: reason is Map ? _text(reason['text']) : null,
      deadlineKind: deadline is Map ? _text(deadline['kind']) : null,
      deadlineAt: at == null ? null : DateTime.tryParse(at)?.toLocal(),
      consequenceCode: consequence is Map ? _text(consequence['code']) : null,
      consequenceText: consequence is Map ? _text(consequence['text']) : null,
    );
  }

  /// Waiting only because the person still has people to rate.
  bool get waitsForRatings => !available && (reasonCode == 'ratings_due' || reasonCode == 'ratings_pending');
}

/// The server's list of what the viewer may do with one Order. An action
/// that can't be done at all is left out of it.
class OrderActions {
  final List<OrderAction> all;

  const OrderActions(this.all);

  /// Null when the server sent no list (old orders): the app then falls
  /// back to the order's status. An empty list means nothing can be done.
  static OrderActions? tryParse(dynamic json) =>
      json is List ? OrderActions(json.map(OrderAction.tryParse).whereType<OrderAction>().toList()) : null;

  OrderAction? operator [](String name) {
    for (final a in all) {
      if (a.name == name) return a;
    }
    return null;
  }

  /// Listed, whether it can be done now or only later.
  bool has(String name) => this[name] != null;

  /// Can be done now.
  bool can(String name) => this[name]?.available ?? false;
}
