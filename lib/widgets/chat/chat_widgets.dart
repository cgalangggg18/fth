import 'package:flutter/material.dart';
import '../../utils/stable_network_image.dart';
import 'package:intl/intl.dart';
import '../../models/conversation_models.dart';
import '../../services/conversation_service.dart';
import '../../utils/image_saver.dart';
import '../../localization/app_phrases.dart';

/// Colours of one side's chat screens (orange for bulk buyers, green for
/// farmers).
class ChatPalette {
  /// Buttons, links and icons.
  final Color accent;

  /// Background of my own message bubbles (white text on it).
  final Color mine;

  /// Background of the other person's bubbles.
  final Color theirs;

  /// Soft border and light fills.
  final Color border;

  /// Background of unread count badges.
  final Color badge;

  const ChatPalette({
    required this.accent,
    required this.mine,
    required this.theirs,
    required this.border,
    required this.badge,
  });
}

/// "Today", "Yesterday", a weekday, or a date, for the line between days.
String chatDayLabel(DateTime day) {
  final now = DateTime.now();
  // UTC dates, so daylight saving can't make a day 23 hours long.
  final today = DateTime.utc(now.year, now.month, now.day);
  final date = DateTime.utc(day.year, day.month, day.day);
  final days = today.difference(date).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days > 1 && days < 7) return DateFormat('EEEE').format(day);
  return DateFormat(day.year == now.year ? 'EEE, MMM d' : 'MMM d, yyyy').format(day);
}

/// The time under a message, e.g. "3:05 PM".
String chatTimeLabel(DateTime time) => DateFormat('h:mm a').format(time);

/// Same calendar day?
bool isSameChatDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// A small rounded count, e.g. unread messages. Shows "99+" past 99.
class UnreadCountBadge extends StatelessWidget {
  final int count;
  final Color color;

  const UnreadCountBadge({super.key, required this.count, this.color = Colors.redAccent});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
      child: TrText(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
      ),
    );
  }
}

/// An icon button with a small red count in its corner (cart, messages).
class BadgeIconButton extends StatelessWidget {
  final IconData icon;
  final int count;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color iconColor;
  final Color badgeColor;

  const BadgeIconButton({
    super.key,
    required this.icon,
    required this.count,
    required this.tooltip,
    required this.onPressed,
    this.iconColor = Colors.black87,
    this.badgeColor = Colors.redAccent,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: count > 0 ? '$tooltip ($count)' : tooltip,
      onPressed: onPressed,
      icon: Badge(
        isLabelVisible: count > 0,
        backgroundColor: badgeColor,
        label: TrText(count > 99 ? '99+' : '$count'),
        child: Icon(icon, color: iconColor),
      ),
    );
  }
}

/// The line between days in a chat.
class ChatDaySeparator extends StatelessWidget {
  final DateTime day;

  const ChatDaySeparator({super.key, required this.day});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: BorderRadius.circular(12)),
          child: TrText(
            chatDayLabel(day),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

/// A photo from a message. Its link is fetched only when the photo is
/// shown (links expire after a few minutes; [ConversationService.imageUrl]
/// caches them). Tap the broken-photo icon to try again.
class ChatRemoteImage extends StatefulWidget {
  final ConversationService service;
  final int conversationId;
  final int imageId;
  final BoxFit fit;

  /// True on the black full-screen viewer (light icons).
  final bool onDark;

  const ChatRemoteImage({
    super.key,
    required this.service,
    required this.conversationId,
    required this.imageId,
    this.fit = BoxFit.cover,
    this.onDark = false,
  });

  @override
  State<ChatRemoteImage> createState() => _ChatRemoteImageState();
}

class _ChatRemoteImageState extends State<ChatRemoteImage> {
  String? _url;
  bool _failed = false;

  /// A link that fails to load is renewed once by itself.
  bool _renewed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    try {
      final url = await widget.service.imageUrl(widget.conversationId, widget.imageId, refresh: refresh);
      if (!mounted) return;
      setState(() {
        _url = url;
        _failed = false;
      });
    } on ConversationException catch (e) {
      debugPrint('[Chat] Photo ${widget.imageId} link failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _retry() {
    setState(() {
      _failed = false;
      _url = null;
    });
    _load(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = widget.onDark ? Colors.white70 : Colors.grey.shade500;
    final url = _url;
    if (_failed) {
      return Center(
        child: IconButton(
          tooltip: context.tr('Load photo again'),
          onPressed: _retry,
          icon: Icon(Icons.broken_image_outlined, color: iconColor),
        ),
      );
    }
    if (url == null) {
      return Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2, color: iconColor),
        ),
      );
    }
    return Image(
      image: StableNetworkImage(url),
      fit: widget.fit,
      loadingBuilder: (context, child, progress) => progress == null
          ? child
          : Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2, color: iconColor),
              ),
            ),
      errorBuilder: (context, error, stackTrace) {
        if (!_renewed) {
          // The link may have expired: get a new one once.
          _renewed = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _load(refresh: true);
          });
        }
        return Center(
          child: IconButton(
            tooltip: context.tr('Load photo again'),
            onPressed: _retry,
            icon: Icon(Icons.broken_image_outlined, color: iconColor),
          ),
        );
      },
    );
  }
}

/// Opens the photos of one message full screen, starting at [initialIndex].
/// Pinch to zoom, swipe for the next photo.
Future<void> showChatImageViewer(
  BuildContext context, {
  required ConversationService service,
  required int conversationId,
  required List<int> imageIds,
  int initialIndex = 0,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (context) => _ChatImageViewer(
        service: service,
        conversationId: conversationId,
        imageIds: imageIds,
        initialIndex: initialIndex,
      ),
    ),
  );
}

class _ChatImageViewer extends StatefulWidget {
  final ConversationService service;
  final int conversationId;
  final List<int> imageIds;
  final int initialIndex;

  const _ChatImageViewer({
    required this.service,
    required this.conversationId,
    required this.imageIds,
    required this.initialIndex,
  });

  @override
  State<_ChatImageViewer> createState() => _ChatImageViewerState();
}

class _ChatImageViewerState extends State<_ChatImageViewer> {
  late final PageController _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  bool _saving = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Saves the photo on screen to the gallery (Android/iOS) or downloads it
  /// (web), with a confirmation or error SnackBar.
  Future<void> _saveCurrent() async {
    if (_saving) return;
    final messenger = ScaffoldMessenger.of(context);
    final imageId = widget.imageIds[_index];
    setState(() => _saving = true);
    try {
      final url = await widget.service.imageUrl(widget.conversationId, imageId);
      final message = await saveImageFromUrl(url, baseName: 'fth_chat_${widget.conversationId}_$imageId');
      messenger.showSnackBar(SnackBar(content: TrText(message), backgroundColor: Colors.green.shade700));
    } on ImageSaveException catch (e) {
      messenger.showSnackBar(SnackBar(content: TrText(e.message), backgroundColor: Colors.red.shade700));
    } on ConversationException catch (e) {
      messenger.showSnackBar(SnackBar(content: TrText(e.message), backgroundColor: Colors.red.shade700));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.imageIds.length;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(count > 1
            ? context.trf('Photo {number} of {count}', {'number': _index + 1, 'count': count})
            : context.tr('Photo')),
        actions: [
          IconButton(
            tooltip: context.tr('Download / Save image'),
            onPressed: _saving ? null : _saveCurrent,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.download),
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: count,
        onPageChanged: (index) => setState(() => _index = index),
        itemBuilder: (context, index) => InteractiveViewer(
          maxScale: 4,
          child: SizedBox.expand(
            child: ChatRemoteImage(
              service: widget.service,
              conversationId: widget.conversationId,
              imageId: widget.imageIds[index],
              fit: BoxFit.contain,
              onDark: true,
            ),
          ),
        ),
      ),
    );
  }
}

/// One row of an inbox: avatar, name (+ [badges]), a short line, and the
/// unread count. The server sends no message preview, so [subtitle] says
/// who it is or how many messages are new.
class ConversationTile extends StatelessWidget {
  final ChatConversation conversation;
  final Widget avatar;
  final ChatPalette palette;
  final String subtitle;
  final List<Widget> badges;
  final VoidCallback onTap;

  const ConversationTile({
    super.key,
    required this.conversation,
    required this.avatar,
    required this.palette,
    required this.subtitle,
    required this.onTap,
    this.badges = const [],
  });

  @override
  Widget build(BuildContext context) {
    final unread = conversation.unreadCount;
    final hasUnread = unread > 0;
    return Material(
      color: hasUnread ? palette.theirs : Colors.white,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              avatar,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: TrText(
                            conversation.participant.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.black87,
                              fontWeight: hasUnread ? FontWeight.bold : FontWeight.w600,
                            ),
                          ),
                        ),
                        for (final badge in badges) ...[const SizedBox(width: 4), badge],
                      ],
                    ),
                    const SizedBox(height: 2),
                    TrText(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: conversation.blocked ? Colors.red.shade700 : Colors.grey.shade700,
                        fontWeight: hasUnread ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasUnread) ...[
                const SizedBox(width: 8),
                UnreadCountBadge(count: unread, color: palette.badge),
              ] else
                Icon(Icons.chevron_right, color: Colors.grey.shade400),
            ],
          ),
        ),
      ),
    );
  }
}

/// The inbox line under a name: blocked, new messages, or the role.
String conversationSubtitle(ChatConversation conversation, {required String blockedWord}) {
  final participant = conversation.participant;
  if (!participant.isAvailable) return 'This account is no longer available';
  if (conversation.blockedByMe) return 'You blocked this $blockedWord';
  if (conversation.blocked) return 'Messaging is unavailable';
  final unread = conversation.unreadCount;
  if (unread > 0) return unread == 1 ? '1 new message' : '$unread new messages';
  return '${participant.roleLabel} · Tap to open the chat';
}
