class NotificationModel {
  final String id;
  final String title;
  final String message;
  final String type; // 'harvest', 'order', 'general'
  final String? cropId;
  final String? listingId;
  bool isRead;
  final DateTime createdAt;

  NotificationModel({
    required this.id,
    required this.title,
    required this.message,
    required this.type,
    this.cropId,
    this.listingId,
    this.isRead = false,
    required this.createdAt,
  });

  factory NotificationModel.fromJson(Map<String, dynamic> json) {
    String pId = (json['id'] ?? json['notification_id'] ?? DateTime.now().millisecondsSinceEpoch).toString();
    String pCropId = (json['crop_id'] ?? json['crop'] ?? '').toString();
    String pListingId = (json['listing_id'] ?? json['listing'] ?? '').toString();

    DateTime pCreatedAt = DateTime.now();
    if (json['created_at'] != null) {
      pCreatedAt = DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now();
    }

    return NotificationModel(
      id: pId,
      title: (json['title'] ?? 'Harvest Notification').toString(),
      message: (json['message'] ?? json['body'] ?? '').toString(),
      type: (json['type'] ?? 'harvest').toString(),
      cropId: pCropId.isNotEmpty ? pCropId : null,
      listingId: pListingId.isNotEmpty ? pListingId : null,
      isRead: json['is_read'] == true || json['read'] == true,
      createdAt: pCreatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'message': message,
      'type': type,
      'crop_id': cropId,
      'listing_id': listingId,
      'is_read': isRead,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
