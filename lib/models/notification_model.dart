import '../utils/server_words.dart';

/// Kinds of in-app alerts. The backend has no notifications endpoint, so
/// every alert is derived on the phone: farmer alerts from the farmer's
/// real listings, orders and crop calendars; bulk buyer alerts from the
/// buyer's real orders.
class AlertType {
  AlertType._();

  static const String order = 'order';
  static const String soldOut = 'sold_out';
  static const String lowStock = 'low_stock';
  static const String harvest = 'harvest';

  /// From the server's inbox (GET {role}/notifications/), not about an order.
  static const String server = 'server';

  /// From the server's inbox: a new chat message.
  static const String message = 'message';
}

class NotificationModel {
  /// Stable id built from the data it describes, e.g. "sold_out:16" or
  /// "order:12:cancelled". Read state is stored locally under this id.
  final String id;

  /// One of [AlertType].
  final String type;
  final String title;
  final String message;

  /// The listing to open when the alert is tapped (stock and harvest alerts).
  final String? listingId;

  /// The order this alert is about (order alerts).
  final String? orderId;

  /// The server's notification_id for an inbox item, else null.
  final int? serverId;

  /// The server's kind, e.g. "order.payment_requested"; null for phone alerts.
  final String? kind;

  /// A real date from the server or the crop calendar, or (for an order
  /// status change) when the app noticed the change. Null when the alert
  /// describes a current condition with no known start time.
  final DateTime? createdAt;

  bool isRead;

  NotificationModel({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    this.listingId,
    this.orderId,
    this.createdAt,
    this.isRead = false,
    this.serverId,
    this.kind,
  });

  /// Who caused an inbox item, by its kind: `Farmer`, `Bulk_Buyer` or
  /// `Mover_Manager`. Null for the system's own news (payouts, reminders,
  /// cancellations) and for messages (the inbox doesn't say who wrote).
  String? get senderRole => switch (kind) {
        'order.proposed' || 'order.withdrawn' || 'order.problem' || 'order.completed' => 'Bulk_Buyer',
        'order.accepted' || 'order.declined' => 'Farmer',
        // To the buyer it is about the farmer's harvest; to the farmer it is
        // the system's own news (and has no single order).
        'preorder.short' => orderId == null ? null : 'Farmer',
        'delivery.chosen' ||
        'delivery.released' ||
        'delivery.claimed' ||
        'order.picked_up' ||
        'order.payment_requested' ||
        'trip.planned' ||
        'trip.in_transit' ||
        'trip.completed' =>
          'Mover_Manager',
        _ => null,
      };

  /// One notification from the server's inbox:
  /// `{"notification_id", "kind", "title", "body", "data", "created_at", "read_at"}`.
  /// An item with `data.order_id` opens the order.
  static NotificationModel? fromServer(dynamic json) {
    if (json is! Map) return null;
    final raw = json['notification_id'];
    final id = raw is int ? raw : int.tryParse('${raw ?? ''}');
    if (id == null) return null;
    final kind = json['kind'] is String ? json['kind'] as String : '';
    final data = json['data'];
    final order = data is Map ? data['order_id'] : null;
    final orderId = order == null ? null : '$order';
    final created = json['created_at'];
    final title = json['title'];
    final body = json['body'];
    return NotificationModel(
      id: 'server:$id',
      serverId: id,
      kind: kind,
      type: kind.startsWith('strike.')
          ? AlertType.server // opens the Violations, not the order
          : (orderId != null && orderId.isNotEmpty) || kind == 'preorder.short'
          ? AlertType.order
          : (kind == 'message.received' ? AlertType.message : AlertType.server),
      title: title is String && title.trim().isNotEmpty ? inAppWords(title.trim()) : 'Notification',
      message: body is String ? inAppWords(body.trim()) : '',
      orderId: orderId,
      createdAt: created is String ? DateTime.tryParse(created)?.toLocal() : null,
      isRead: json['read_at'] != null,
    );
  }

  /// Opens the Violations page (buyers and logistics companies).
  bool get opensStrikes => (kind ?? '').startsWith('strike.');

  /// Opens the farmer's requested crops.
  bool get opensCropRequests => (kind ?? '').startsWith('crop_type.');

  /// True when tapping should open the order (or the Orders tab).
  bool get opensOrders => type == AlertType.order;

  /// True when tapping should open a listing's detail sheet.
  bool get opensListing => !opensOrders && listingId != null && listingId!.isNotEmpty;

  /// For saving order updates on the phone (read state is saved separately).
  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'title': title,
        'message': message,
        'listing_id': listingId,
        'order_id': orderId,
        'created_at': createdAt?.toUtc().toIso8601String(),
      };

  /// Reads what [toJson] saved; null when the entry is unreadable.
  static NotificationModel? fromJson(dynamic json) {
    if (json is! Map) return null;
    final id = json['id'];
    final type = json['type'];
    final title = json['title'];
    if (id is! String || id.isEmpty || type is! String || title is! String) return null;
    final message = json['message'];
    final listingId = json['listing_id'];
    final orderId = json['order_id'];
    final createdAt = json['created_at'];
    return NotificationModel(
      id: id,
      type: type,
      title: title,
      message: message is String ? message : '',
      listingId: listingId is String ? listingId : null,
      orderId: orderId is String ? orderId : null,
      createdAt: createdAt is String ? DateTime.tryParse(createdAt)?.toLocal() : null,
    );
  }
}
