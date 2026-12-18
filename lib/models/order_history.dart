/// One status change of a v3 Order (`history` in the v3 order object):
/// `{"status": "accepted", "by": "farmer", "at": "…", "note": null}`.
class OrderHistoryStep {
  final String status;

  /// `buyer`, `farmer`, `mover`, `staff` or `system`.
  final String by;
  final DateTime? at;
  final String? note;

  const OrderHistoryStep({required this.status, required this.by, this.at, this.note});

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
      steps.add(OrderHistoryStep(
        status: status,
        by: row['by'] is String ? row['by'] as String : '',
        at: at is String ? DateTime.tryParse(at)?.toLocal() : null,
        note: note is String && note.trim().isNotEmpty ? note.trim() : null,
      ));
    }
    return steps;
  }

  /// "Accepted", "Picked up", …
  String get label => switch (status) {
        'proposed' => 'Proposed',
        'accepted' => 'Accepted',
        'declined' => 'Declined',
        'withdrawn' => 'Withdrawn',
        'lapsed' => 'Lapsed',
        'picked_up' => 'Picked up',
        'arrived' => 'Arrived',
        'paid' => 'Paid',
        'completed' => 'Completed',
        'cancelled' => 'Cancelled',
        'unpaid' => 'Closed as unpaid',
        _ => status.isEmpty ? status : status[0].toUpperCase() + status.substring(1).replaceAll('_', ' '),
      };

  /// "by the farmer", … (empty when unknown).
  String get byLabel => switch (by) {
        'buyer' => 'by the buyer',
        'farmer' => 'by the farmer',
        'mover' => 'by the logistics company',
        'staff' => 'by the AniHatid team',
        'system' => 'automatically',
        _ => '',
      };

  bool get isStop => const {'declined', 'withdrawn', 'lapsed', 'cancelled', 'unpaid'}.contains(status);
}
