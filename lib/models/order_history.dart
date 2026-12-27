/// One status change of a v3 Order (`history` in the v3 order object):
/// `{"type": "status", "status": "accepted", "by": "farmer", "at": "…", "note": null}`.
/// An entry of another [type] is not a status change; it is named by its type.
class OrderHistoryStep {
  final String status;

  /// `status` for a change of status, else what happened (for example
  /// `switched_to_buyer_pickup`).
  final String type;

  /// `buyer`, `farmer`, `mover`, `staff` or `system`.
  final String by;
  final DateTime? at;
  final String? note;

  const OrderHistoryStep({required this.status, required this.by, this.at, this.note, this.type = 'status'});

  bool get isStatusChange => type == 'status';

  /// Oldest first, as the server sends them; unreadable rows are skipped.
  static List<OrderHistoryStep> listFrom(dynamic json) {
    if (json is! List) return const [];
    final steps = <OrderHistoryStep>[];
    for (final row in json) {
      if (row is! Map) continue;
      final status = row['status'];
      if (status is! String || status.isEmpty) continue;
      final at = row['at'];
      final note = row['note'];
      final type = row['type'];
      steps.add(OrderHistoryStep(
        type: type is String && type.isNotEmpty ? type : 'status',
        status: status,
        by: row['by'] is String ? row['by'] as String : '',
        at: at is String ? DateTime.tryParse(at)?.toLocal() : null,
        note: note is String && note.trim().isNotEmpty ? note.trim() : null,
      ));
    }
    return steps;
  }

  /// "Accepted", "Picked up", …
  String get label => isStatusChange ? _statusLabel : _words(type);

  static String _words(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).replaceAll('_', ' ');

  String get _statusLabel => switch (status) {
        'proposed' => 'Proposed',
        'accepted' => 'Accepted',
        'chosen' => 'Delivery company chosen',
        'declined' => 'Declined',
        'withdrawn' => 'Withdrawn',
        'lapsed' => 'Lapsed',
        'picked_up' => 'Picked up',
        'arrived' => 'Arrived',
        'paid' => 'Paid',
        'completed' => 'Completed',
        'cancelled' => 'Cancelled',
        'unpaid' => 'Closed as unpaid',
        _ => _words(status),
      };

  /// "by the farmer", … (empty when unknown).
  String get byLabel => switch (by) {
        'buyer' => 'by the buyer',
        'farmer' => 'by the farmer',
        'mover' => 'by the logistics company',
        'staff' => 'by the FTH team',
        'system' => 'automatically',
        _ => '',
      };

  /// [steps] plus "Delivery company chosen" right after Accepted when a
  /// logistics company [moverName] carries the order. Choosing doesn't
  /// change the order's status, so the server's history has no step for it
  /// (and no time: the step shows without one).
  static List<OrderHistoryStep> withMover(List<OrderHistoryStep> steps, String? moverName) {
    final name = moverName?.trim();
    if (name == null || name.isEmpty) return steps;
    final accepted = steps.lastIndexWhere((s) => s.isStatusChange && s.status == 'accepted');
    if (accepted < 0) return steps;
    return [
      ...steps.take(accepted + 1),
      OrderHistoryStep(status: 'chosen', by: '', note: name),
      ...steps.skip(accepted + 1),
    ];
  }

  bool get isStop => isStatusChange && const {'declined', 'withdrawn', 'lapsed', 'cancelled', 'unpaid'}.contains(status);
}
