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
  });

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
