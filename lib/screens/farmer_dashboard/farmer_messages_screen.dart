import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/conversation_models.dart';
import '../../services/auth_service.dart';
import '../../services/conversation_inbox.dart';
import '../../services/conversation_service.dart';
import '../../widgets/chat/chat_widgets.dart';
import 'farmer_chat_screen.dart';
import '../../localization/app_phrases.dart';

// The farmer's inbox: every chat with a bulk buyer, so a farmer sees a
// buyer's message without having to open that buyer's order first.

/// The farmer dashboard's greens (same as farmer_dashboard_screen.dart).
const Color _primaryGreen = Color(0xFF4CAF50);
const Color _darkGreen = Color(0xFF2E7D32);
const Color _lightGreenBg = Color(0xFFE8F5E9);

/// Green chat colours for farmers.
const ChatPalette farmerChatPalette = ChatPalette(
  accent: _primaryGreen,
  // The darker green keeps white text readable in my bubbles.
  mine: _darkGreen,
  theirs: Colors.white,
  border: Color(0xFFDCE8DC),
  badge: Colors.redAccent,
);

/// The farmer's conversations and unread total. The last list is kept so
/// the inbox opens instantly. Call [reset] on logout.
class FarmerMessagesController extends ConversationInbox {
  FarmerMessagesController._() : super(ConversationService.farmer);

  static final FarmerMessagesController instance = FarmerMessagesController._();
}

/// Round green avatar with the person's initials.
class FarmerChatAvatar extends StatelessWidget {
  final String name;
  final double size;

  const FarmerChatAvatar({super.key, required this.name, this.size = 48});

  static String initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '';
    final first = words.first.characters.first;
    final last = words.length > 1 ? words.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final initials = initialsOf(name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _lightGreenBg,
        shape: BoxShape.circle,
        border: Border.all(color: _primaryGreen.withValues(alpha: 0.4)),
      ),
      child: initials.isEmpty
          ? Icon(Icons.person, size: size * 0.55, color: _darkGreen)
          : TrText(
              initials,
              // Fixed size: the initials must fit the circle at any text size.
              textScaler: TextScaler.noScaling,
              style: TextStyle(color: _darkGreen, fontWeight: FontWeight.bold, fontSize: size * 0.36),
            ),
    );
  }
}

/// The farmer's inbox: buyers who wrote (or were written to), newest
/// chat first, with unread counts. Tap one to open the chat.
class FarmerMessagesScreen extends StatefulWidget {
  const FarmerMessagesScreen({super.key});

  @override
  State<FarmerMessagesScreen> createState() => _FarmerMessagesScreenState();
}

class _FarmerMessagesScreenState extends State<FarmerMessagesScreen> {
  final FarmerMessagesController _inbox = FarmerMessagesController.instance;

  @override
  void initState() {
    super.initState();
    // After the first frame: refreshing notifies listeners.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inbox.refresh();
    });
  }

  Future<void> _open(ChatConversation conversation) async {
    final participant = conversation.participant;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FarmerChatScreen(
          recipientId: participant.userId ?? '',
          recipientName: participant.name,
          conversationId: '${conversation.id}',
          conversation: conversation,
        ),
      ),
    );
    if (mounted) unawaited(_inbox.refresh());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9FBF9),
      appBar: AppBar(
        title: const TrText('Messages', style: TextStyle(color: Colors.black87, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0.5,
      ),
      body: RefreshIndicator(
        color: _primaryGreen,
        onRefresh: _inbox.refresh,
        child: ListenableBuilder(
          listenable: _inbox,
          builder: (context, _) => _buildBody(),
        ),
      ),
    );
  }

  Widget _buildBody() {
    final conversations = _inbox.conversations;
    final error = _inbox.error;

    if (conversations.isEmpty) {
      if (!_inbox.hasLoaded && error == null) {
        return const _ScrollableNote(
          icon: null,
          title: 'Loading your messages...',
          message: '',
        );
      }
      if (error != null) {
        return _ScrollableNote(
          icon: error.needsLogin ? Icons.lock_outline : Icons.cloud_off,
          title: error.needsLogin ? 'Please log in again' : 'Couldn\'t load your messages',
          message: error.message,
          action: OutlinedButton.icon(
            onPressed: _inbox.refresh,
            icon: const Icon(Icons.refresh),
            label: const TrText('Retry'),
            style: OutlinedButton.styleFrom(foregroundColor: _darkGreen),
          ),
        );
      }
      return const _ScrollableNote(
        icon: Icons.chat_bubble_outline,
        title: 'No messages yet',
        message: 'When a buyer messages you about your crops or an order, the chat shows up here.',
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: conversations.length + (error != null ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 76),
      itemBuilder: (context, index) {
        if (error != null) {
          if (index == 0) {
            return Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Icon(Icons.cloud_off_rounded, color: Colors.red[700], size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TrText(
                      'Couldn\'t refresh: {message}',
                      values: {'message': error.message},
                      style: TextStyle(color: Colors.red[800], fontSize: 12.5),
                    ),
                  ),
                  TextButton(onPressed: _inbox.refresh, child: const TrText('Retry')),
                ],
              ),
            );
          }
          index--;
        }
        final conversation = conversations[index];
        return ConversationTile(
          key: ValueKey(conversation.id),
          conversation: conversation,
          palette: farmerChatPalette,
          avatar: FarmerChatAvatar(name: conversation.participant.name),
          badges: [
            if (conversation.participant.verified && !conversation.participant.isMock)
              Tooltip(
                message: context.tr('Verified by AniHatid'),
                child: const Icon(Icons.verified, size: 18, color: _darkGreen),
              ),
          ],
          subtitle: conversationSubtitle(conversation, blockedWord: 'buyer'),
          onTap: () => _open(conversation),
        );
      },
    );
  }
}

/// A centred note that still scrolls (so pull-to-refresh works and large
/// text never overflows). With no [icon] it shows a spinner.
class _ScrollableNote extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String message;
  final Widget? action;

  const _ScrollableNote({required this.icon, required this.title, required this.message, this.action});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon == null)
                      const CircularProgressIndicator(color: _primaryGreen)
                    else
                      Icon(icon, size: 64, color: Colors.grey.shade400),
                    const SizedBox(height: 16),
                    TrText(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.black87),
                    ),
                    if (message.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      TrText(message, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600, height: 1.4)),
                    ],
                    if (action != null) ...[const SizedBox(height: 20), action!],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Chat icon with a red unread count; opens the farmer's inbox. Put it in
/// the dashboard header next to the notification bell.
class FarmerMessagesButton extends StatefulWidget {
  final Color iconColor;

  const FarmerMessagesButton({super.key, this.iconColor = Colors.black87});

  @override
  State<FarmerMessagesButton> createState() => _FarmerMessagesButtonState();
}

class _FarmerMessagesButtonState extends State<FarmerMessagesButton> {
  final FarmerMessagesController _inbox = FarmerMessagesController.instance;

  @override
  void initState() {
    super.initState();
    // Load the count once if nobody has yet (the dashboard refreshes it
    // after that).
    if (!_inbox.hasLoaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && AuthService.isAuthenticated && !_inbox.hasLoaded) _inbox.refresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _inbox,
      builder: (context, _) {
        final unread = _inbox.unreadTotal;
        return BadgeIconButton(
          icon: unread > 0 ? Icons.chat_bubble : Icons.chat_bubble_outline,
          count: unread,
          tooltip: context.tr('Messages'),
          iconColor: unread > 0 ? _darkGreen : widget.iconColor,
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const FarmerMessagesScreen()),
          ),
        );
      },
    );
  }
}
