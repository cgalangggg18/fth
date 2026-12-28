/// Freshness of a harvest (capstone tickets 01 and 23), on Listings, v3
/// Orders and Mover Deliveries. An **estimate** from the harvest time and
/// the crop type's shelf life, not proof of quality: always shown with that
/// wording.
///
/// `good_until` is the last good day (a Philippine date). `best_before` is
/// deprecated and never shown.
class Freshness {
  final DateTime? harvestedAt;

  /// The last day the harvest is offered.
  final DateTime? goodUntil;

  /// Philippine days on sale from today, today included (0 once past).
  final int? daysLeft;

  /// `fresh`, `use_soon` or `past`.
  final String level;

  const Freshness({this.harvestedAt, this.goodUntil, this.daysLeft, this.level = 'fresh'});

  bool get isPast => level == 'past';
  bool get useSoon => level == 'use_soon';

  static Freshness? tryParse(dynamic json) {
    if (json is! Map) return null;
    DateTime? day(dynamic v) {
      if (v is! String || v.length < 10) return null;
      return DateTime.tryParse(v.substring(0, 10));
    }

    final good = day(json['good_until']);
    final level = json['level'] is String ? json['level'] as String : 'fresh';
    if (good == null && json['days_left'] == null) return null;
    final harvested = json['harvested_at'];
    return Freshness(
      harvestedAt: harvested is String ? DateTime.tryParse(harvested)?.toLocal() : null,
      goodUntil: good,
      daysLeft: json['days_left'] is num ? (json['days_left'] as num).toInt() : int.tryParse('${json['days_left']}'),
      level: level,
    );
  }
}

/// The server's ETA of a v3 Order or Delivery (capstone ticket 02): when
/// the produce reaches the Business. Always an estimate (driving time only).
/// Accepted: [arrivesOn] is the Pickup Date and [arrivesAt] is null ("the
/// same day as pickup"). Picked Up: [arrivesAt] is a clock time.
class ServerEta {
  final DateTime? arrivesOn;
  final DateTime? arrivesAt;
  final int? travelMinutes;

  const ServerEta({this.arrivesOn, this.arrivesAt, this.travelMinutes});

  static ServerEta? tryParse(dynamic json) {
    if (json is! Map) return null;
    final on = json['arrives_on'];
    final at = json['arrives_at'];
    final eta = ServerEta(
      arrivesOn: on is String && on.length >= 10 ? DateTime.tryParse(on.substring(0, 10)) : null,
      arrivesAt: at is String ? DateTime.tryParse(at)?.toLocal() : null,
      travelMinutes: json['travel_minutes'] is num ? (json['travel_minutes'] as num).toInt() : null,
    );
    return eta.arrivesOn == null && eta.arrivesAt == null ? null : eta;
  }
}
