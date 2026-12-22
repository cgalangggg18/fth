import 'dart:typed_data';

/// Models for in-app chat between bulk buyers and farmers. The JSON comes
/// from the backend's shared conversation API (shared/conversations.py),
/// which is the same for both roles.

/// Reads an int from JSON that may hold an int, a double or a string.
int? _intOf(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

/// The person on the other side of a conversation.
class ChatParticipant {
  /// Their account id, or null when the account is gone or not verified
  /// (the server then sends only "Unavailable user").
  final String? userId;
  final String name;

  /// "Farmer", "Bulk_Buyer", "Logistics_Manager", or null when unknown.
  final String? role;
  final bool verified;

  /// A test buyer a farmer made to try the app (not a real business).
  final bool isMock;

  const ChatParticipant({
    this.userId,
    required this.name,
    this.role,
    this.verified = false,
    this.isMock = false,
  });

  factory ChatParticipant.fromJson(Map<String, dynamic> json) {
    final id = json['user_id']?.toString().trim();
    final name = json['name']?.toString().trim();
    return ChatParticipant(
      userId: (id == null || id.isEmpty) ? null : id,
      name: (name == null || name.isEmpty) ? 'Unavailable user' : name,
      role: json['role']?.toString(),
      verified: json['verified'] == true,
      isMock: json['is_mock'] == true,
    );
  }

  /// False for deleted or unverified accounts.
  bool get isAvailable => userId != null;

  bool get isFarmer => role == 'Farmer';

  /// Short role text for screens, e.g. "Farmer" or "Bulk buyer".
  String get roleLabel {
    if (isMock) return 'Test buyer';
    switch (role) {
      case 'Farmer':
        return 'Farmer';
      case 'Bulk_Buyer':
        return 'Bulk buyer';
      case 'Logistics_Manager':
      case 'Mover_Manager':
        return 'Logistics';
      default:
        return 'Unavailable';
    }
  }
}

/// One conversation in the inbox. The server sends no last-message
/// preview, only the unread count.
class ChatConversation {
  final int id;
  final ChatParticipant participant;

  /// True when nobody can send messages here: one side blocked the other,
  /// or the other account is unavailable.
  final bool blocked;

  /// True when the logged-in user is the one who blocked.
  final bool blockedByMe;

  /// Messages from the other person that this user hasn't read yet.
  final int unreadCount;

  const ChatConversation({
    required this.id,
    required this.participant,
    this.blocked = false,
    this.blockedByMe = false,
    this.unreadCount = 0,
  });

  factory ChatConversation.fromJson(Map<String, dynamic> json) {
    final id = _intOf(json['conversation_id'] ?? json['id']);
    if (id == null) throw const FormatException('Conversation without an id');
    final participant = json['participant'];
    return ChatConversation(
      id: id,
      participant: participant is Map
          ? ChatParticipant.fromJson(Map<String, dynamic>.from(participant))
          : const ChatParticipant(name: 'Unavailable user'),
      blocked: json['blocked'] == true,
      blockedByMe: json['blocked_by_me'] == true,
      unreadCount: _intOf(json['unread_count']) ?? 0,
    );
  }

  ChatConversation copyWith({bool? blocked, bool? blockedByMe, int? unreadCount}) {
    return ChatConversation(
      id: id,
      participant: participant,
      blocked: blocked ?? this.blocked,
      blockedByMe: blockedByMe ?? this.blockedByMe,
      unreadCount: unreadCount ?? this.unreadCount,
    );
  }
}

/// One chat message. Photos come as ids only; their links are fetched
/// separately because they expire after a few minutes.
class ChatMessage {
  final int id;

  /// Who sent it, or null when that account was deleted.
  final String? senderId;
  final String body;

  /// When it was sent, in the phone's local time.
  final DateTime? createdAt;
  final List<int> imageIds;

  /// The sender unsent it: it keeps its place, with no text or photos.
  final bool unsent;

  /// Until when the sender may unsend it (null once unsent, or from an
  /// older server).
  final DateTime? unsendUntil;

  const ChatMessage({
    required this.id,
    this.senderId,
    this.body = '',
    this.createdAt,
    this.imageIds = const [],
    this.unsent = false,
    this.unsendUntil,
  });

  /// True while the sender can still unsend it.
  bool get canUnsend {
    final until = unsendUntil;
    return !unsent && until != null && DateTime.now().isBefore(until);
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final id = _intOf(json['message_id'] ?? json['id']);
    if (id == null) throw const FormatException('Message without an id');
    final images = json['images'];
    final sender = json['sender_id']?.toString().trim();
    return ChatMessage(
      id: id,
      senderId: (sender == null || sender.isEmpty) ? null : sender,
      body: json['body']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal(),
      unsent: json['unsent'] == true,
      unsendUntil: DateTime.tryParse(json['unsend_until']?.toString() ?? '')?.toLocal(),
      imageIds: images is List
          ? images
              .map((image) => _intOf(image is Map ? image['image_id'] : image))
              .whereType<int>()
              .toList()
          : const [],
    );
  }
}

/// A photo picked on the phone, ready to upload with a message.
class ChatPhoto {
  /// The server accepts photos up to 5 MB.
  static const int maxBytes = 5 * 1024 * 1024;

  final Uint8List bytes;

  /// "image/jpeg", "image/png" or "image/webp".
  final String contentType;

  const ChatPhoto({required this.bytes, required this.contentType});

  /// The photo's type from its first bytes, or null when it isn't a JPG,
  /// PNG or WebP (the only types the server accepts).
  static String? contentTypeOf(Uint8List bytes) {
    bool startsWith(List<int> magic, [int offset = 0]) {
      if (bytes.length < offset + magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (bytes[offset + i] != magic[i]) return false;
      }
      return true;
    }

    if (startsWith(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (startsWith(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return 'image/png';
    // "RIFF" .... "WEBP"
    if (startsWith(const [0x52, 0x49, 0x46, 0x46]) && startsWith(const [0x57, 0x45, 0x42, 0x50], 8)) {
      return 'image/webp';
    }
    return null;
  }
}
