import 'package:flutter/material.dart';
import '../../models/conversation_models.dart';
import '../../services/auth_service.dart';
import '../../services/conversation_service.dart';
import '../../widgets/chat/conversation_view.dart';
import 'farmer_messages_screen.dart';
import '../../localization/app_phrases.dart';

/// A farmer's chat with one buyer, opened from an order or from the
/// Messages inbox. The chat itself is the shared [ConversationView]: it
/// loads the whole history (past 100 messages), checks for new messages
/// every 5 seconds, marks them read, sends text and photos, and can block
/// or report the buyer.
class FarmerChatScreen extends StatefulWidget {
  final String recipientId;
  final String recipientName;
  final String? conversationId;

  /// The chat as the inbox already knows it (saves a request).
  final ChatConversation? conversation;

  const FarmerChatScreen({
    super.key,
    required this.recipientId,
    required this.recipientName,
    this.conversationId,
    this.conversation,
  });

  @override
  State<FarmerChatScreen> createState() => _FarmerChatScreenState();
}

class _FarmerChatScreenState extends State<FarmerChatScreen> {
  static const Color primaryGreen = Color(0xFF4CAF50);

  final FarmerMessagesController _inbox = FarmerMessagesController.instance;
  ChatConversation? _conversation;
  ConversationException? _error;

  @override
  void initState() {
    super.initState();
    _conversation = widget.conversation ?? _known();
    if (_conversation == null) _start();
  }

  /// The chat from the inbox list, by id or by buyer.
  ChatConversation? _known() {
    final id = int.tryParse(widget.conversationId ?? '');
    for (final c in _inbox.conversations) {
      if (c.id == id || (widget.recipientId.isNotEmpty && c.participant.userId == widget.recipientId)) return c;
    }
    return null;
  }

  /// Opens (or finds) the chat with the buyer on the server.
  Future<void> _start() async {
    if (_error != null) setState(() => _error = null);
    // Logging out resets the inbox: an answer that comes after that belongs
    // to the old account and is dropped.
    final generation = _inbox.generation;
    try {
      final conversation = await ConversationService.farmer.startConversation(widget.recipientId);
      if (_inbox.generation != generation) return;
      _inbox.upsert(conversation);
      if (mounted) setState(() => _conversation = conversation);
    } on ConversationException catch (e) {
      if (!mounted || _inbox.generation != generation) return;
      // A farmer's test buyer can't be messaged first, but an existing chat
      // with it still opens from the inbox list.
      if (e.recipientUnavailable) {
        await _inbox.refresh();
        if (!mounted || _inbox.generation != generation) return;
        final known = _known();
        if (known != null) {
          setState(() => _conversation = known);
          return;
        }
      }
      setState(() => _error = e);
    }
  }

  String? get _myUserId {
    final user = AuthService.currentUserData;
    final id = (user?['user_id'] ?? user?['id'])?.toString().trim();
    return (id == null || id.isEmpty) ? null : id;
  }

  /// The farmer's name as buyers see it in the auto-reply.
  String get _myName {
    final user = AuthService.currentUserData ?? const <String, dynamic>{};
    final full = (user['full_name'] ?? user['name'] ?? '').toString().trim();
    if (full.isNotEmpty) return full;
    return '${user['first_name'] ?? ''} ${user['last_name'] ?? ''}'.trim();
  }

  @override
  Widget build(BuildContext context) {
    final conversation = _conversation;
    if (conversation != null) {
      return ConversationView(
        service: ConversationService.farmer,
        conversation: conversation,
        myUserId: _myUserId,
        palette: farmerChatPalette,
        inbox: _inbox,
        otherWord: 'buyer',
        // Shows the auto-replies the buyer saw while the farmer was away.
        showSentAutoReplies: true,
        farmerName: _myName,
        emptyHint: context.trf(
          'No messages yet with {name}. Send a message to start the conversation.',
          {'name': conversation.participant.name},
        ),
        headerBuilder: (context, conversation) => _ChatHeader(conversation: conversation),
      );
    }

    // Still opening the chat, or it couldn't be opened.
    final error = _error;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0.5,
        title: TrText(widget.recipientName, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: error == null
          ? const Center(child: CircularProgressIndicator(color: primaryGreen))
          : Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(error.needsLogin ? Icons.lock_outline : Icons.chat_bubble_outline,
                        size: 56, color: Colors.grey.shade400),
                    const SizedBox(height: 12),
                    TrText(
                      error.recipientUnavailable ? '{name} can\'t receive messages right now.' : error.message,
                      values: {'name': widget.recipientName},
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade700, height: 1.4),
                    ),
                    if (!error.needsLogin && !error.recipientUnavailable) ...[
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: _start,
                        icon: const Icon(Icons.refresh),
                        label: const TrText('Retry'),
                        style: OutlinedButton.styleFrom(foregroundColor: primaryGreen),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

/// Green avatar, the buyer's name and what kind of account it is.
class _ChatHeader extends StatelessWidget {
  final ChatConversation conversation;

  const _ChatHeader({required this.conversation});

  @override
  Widget build(BuildContext context) {
    final participant = conversation.participant;
    return Row(
      children: [
        FarmerChatAvatar(name: participant.name, size: 40),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TrText(
                participant.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
              ),
              TrText(
                participant.verified && !participant.isMock
                    ? '{role} · Verified'
                    : participant.roleLabel,
                values: {'role': context.tr(participant.roleLabel)},
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
