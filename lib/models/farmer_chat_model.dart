class ConversationModel {
  final String id;
  final String recipientId;
  final String recipientName;
  final String recipientRole;
  final String lastMessage;
  final int unreadCount;
  final String updatedAt;

  ConversationModel({
    required this.id,
    required this.recipientId,
    required this.recipientName,
    required this.recipientRole,
    required this.lastMessage,
    required this.unreadCount,
    required this.updatedAt,
  });

  factory ConversationModel.fromJson(Map<String, dynamic> json) {
    return ConversationModel(
      id: (json['id'] ?? json['conversation_id'] ?? '').toString(),
      recipientId: (json['recipient_id'] ?? json['recipient']?['id'] ?? json['user_id'] ?? '').toString(),
      recipientName: json['recipient_name']?.toString() ?? json['recipient']?['name'] ?? json['recipient']?['business_name'] ?? 'Buyer / Contact',
      recipientRole: json['recipient_role']?.toString() ?? json['recipient']?['role'] ?? 'Bulk_Buyer',
      lastMessage: json['last_message']?.toString() ?? json['message']?.toString() ?? '',
      unreadCount: (json['unread_count'] is int) ? json['unread_count'] as int : 0,
      updatedAt: json['updated_at']?.toString() ?? json['created_at']?.toString() ?? 'Just now',
    );
  }
}

class ChatMessageModel {
  final String id;
  final String conversationId;
  final String senderId;
  final String senderName;
  final String body;
  final List<String> imageUrls;
  final String createdAt;
  final bool isMine;

  ChatMessageModel({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.senderName,
    required this.body,
    required this.imageUrls,
    required this.createdAt,
    required this.isMine,
  });

  factory ChatMessageModel.fromJson(Map<String, dynamic> json, String currentUserId) {
    List<String> images = [];
    if (json['image_urls'] is List) {
      images = (json['image_urls'] as List).map((e) => e.toString()).toList();
    } else if (json['images'] is List) {
      images = (json['images'] as List).map((e) => e.toString()).toList();
    }

    final sId = (json['sender_id'] ?? json['sender']?['id'] ?? '').toString();
    final mine = json['is_mine'] == true || (currentUserId.isNotEmpty && sId == currentUserId);

    return ChatMessageModel(
      id: (json['id'] ?? json['message_id'] ?? '').toString(),
      conversationId: (json['conversation_id'] ?? json['conversation'] ?? '').toString(),
      senderId: sId,
      senderName: json['sender_name']?.toString() ?? json['sender']?['name'] ?? 'User',
      body: json['body']?.toString() ?? json['message']?.toString() ?? json['text']?.toString() ?? '',
      imageUrls: images,
      createdAt: json['created_at']?.toString() ?? json['timestamp']?.toString() ?? 'Just now',
      isMine: mine,
    );
  }
}
