import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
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
            style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700), fontWeight: FontWeight.w600),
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

/// Each role's colour, label and icon in chats: green Farmer, orange
/// Bulk Buyer (#F57C00), blue Logistics. Unknown accounts are grey.
class ChatRoleStyle {
  final Color color;
  final Color light;
  final String label;
  final IconData icon;

  const ChatRoleStyle(this.color, this.light, this.label, this.icon);

  static const ChatRoleStyle farmer = ChatRoleStyle(Color(0xFF2E7D32), Color(0xFFE8F5E9), 'Farmer', Icons.agriculture);
  static const ChatRoleStyle buyer = ChatRoleStyle(Color(0xFFF57C00), Color(0xFFFFF5E6), 'Buyer', Icons.storefront);
  static const ChatRoleStyle logistics = ChatRoleStyle(Color(0xFF0277BD), Color(0xFFE1F5FE), 'Logistics', Icons.local_shipping);
  static const ChatRoleStyle testBuyer = ChatRoleStyle(Color(0xFF6D4C41), Color(0xFFEFEBE9), 'Test buyer', Icons.science_outlined);
  static const ChatRoleStyle unknown = ChatRoleStyle(Color(0xFF757575), Color(0xFFEEEEEE), 'Unavailable', Icons.person_off_outlined);

  /// From a server role name: `Farmer`, `Bulk_Buyer`, `Mover_Manager`.
  static ChatRoleStyle ofRole(String? role) => of(ChatParticipant(name: '', role: role));

  static ChatRoleStyle of(ChatParticipant p) {
    if (p.isMock) return testBuyer;
    return switch (p.role) {
      'Farmer' => farmer,
      'Bulk_Buyer' => buyer,
      'Mover_Manager' || 'Logistics_Manager' || 'Logistics' => logistics,
      _ => unknown,
    };
  }
}

/// Names the chat server doesn't send. A logistics account is a person (the
/// Mover Manager), so the server gives their own name; the orders know the
/// company (`mover` on an Order), and are remembered here by user id.
class ChatDirectory {
  ChatDirectory._();

  static final Map<String, String> _companies = {};

  /// Remembers that [userId] manages the logistics company [company].
  static void rememberCompany(String? userId, String? company) {
    final id = userId?.trim();
    final name = company?.trim();
    if (id == null || id.isEmpty || name == null || name.isEmpty) return;
    _companies[id] = name;
  }

  static void clear() => _companies.clear();

  /// The logistics company of [p], when an order has told us.
  static String? companyOf(ChatParticipant p) {
    final id = p.userId;
    if (id == null || ChatRoleStyle.of(p) != ChatRoleStyle.logistics) return null;
    return _companies[id];
  }

  /// The name to show: a logistics company's name, else the person's.
  static String displayName(ChatParticipant p) => companyOf(p) ?? p.name;
}

/// "Farmer", "Buyer" or "Logistics" in the role's colour.
class ChatRoleChip extends StatelessWidget {
  final ChatParticipant participant;
  const ChatRoleChip({super.key, required this.participant});

  @override
  Widget build(BuildContext context) => RoleBadge(style: ChatRoleStyle.of(participant));
}

/// A role badge outside chats too: order cards, delivery cards.
class RoleBadge extends StatelessWidget {
  final ChatRoleStyle style;
  const RoleBadge({super.key, required this.style});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: AppColors.pale(style.light), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 12, color: style.color),
          const SizedBox(width: 3),
          TrText(style.label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: style.color)),
        ],
      ),
    );
  }
}

/// A round avatar in the role's colours: initials, or the role's icon.
class ChatRoleAvatar extends StatelessWidget {
  final ChatParticipant participant;
  final double size;

  /// A profile photo (e.g. a farmer's), shown inside the role's ring.
  final String? photoUrl;

  const ChatRoleAvatar({super.key, required this.participant, this.size = 48, this.photoUrl});

  static String initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '';
    final first = words.first.characters.first;
    final last = words.length > 1 ? words.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final style = ChatRoleStyle.of(participant);
    final initials = initialsOf(ChatDirectory.displayName(participant));
    final photo = photoUrl;
    final fallback = initials.isEmpty
        ? Icon(style.icon, size: size * 0.5, color: style.color)
        : Text(
            initials,
            // Fixed size: the initials must fit the circle at any text size.
            textScaler: TextScaler.noScaling,
            style: TextStyle(color: style.color, fontWeight: FontWeight.bold, fontSize: size * 0.36),
          );
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.pale(style.light),
              shape: BoxShape.circle,
              border: Border.all(color: style.color, width: 1.5),
            ),
            child: (photo == null || photo.isEmpty)
                ? fallback
                : ClipOval(
                    child: Image(
                      image: StableNetworkImage(photo),
                      width: size,
                      height: size,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, progress) => progress == null ? child : fallback,
                      errorBuilder: (context, error, stack) => fallback,
                    ),
                  ),
          ),
          // The role's icon in a small dot, so the role shows even at a glance.
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: size * 0.42,
              height: size * 0.42,
              decoration: BoxDecoration(
                color: style.color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Icon(style.icon, size: size * 0.24, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// Name, role chip and (for a logistics company) the person behind it: the
/// top of every chat screen.
class ChatParticipantTitle extends StatelessWidget {
  final ChatParticipant participant;
  final List<Widget> badges;

  /// Shows "View profile" under the badge when set.
  final VoidCallback? onViewProfile;

  /// The colour of "View profile" (the viewer's theme).
  final Color? linkColor;

  const ChatParticipantTitle({
    super.key,
    required this.participant,
    this.badges = const [],
    this.onViewProfile,
    this.linkColor,
  });

  @override
  Widget build(BuildContext context) {
    final company = ChatDirectory.companyOf(participant);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                ChatDirectory.displayName(participant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
              ),
            ),
            for (final b in badges) ...[const SizedBox(width: 4), b],
          ],
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            ChatRoleChip(participant: participant),
            if (company != null) ...[
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  participant.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
                ),
              ),
            ],
          ],
        ),
        if (onViewProfile != null && participant.isAvailable)
          TextButton(
            onPressed: onViewProfile,
            style: TextButton.styleFrom(
              foregroundColor: linkColor ?? ChatRoleStyle.of(participant).color,
              padding: EdgeInsets.zero,
              // At least 44 px tall, so it is easy to hit with a thumb.
              minimumSize: const Size(48, 44),
              alignment: Alignment.centerLeft,
            ),
            child: const TrText('View profile', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
      ],
    );
  }
}

/// One order between you and the person, for their profile sheet.
class ChatProfileOrder {
  final String title;
  final String status;
  const ChatProfileOrder(this.title, this.status);
}

/// "View profile" for anyone you chat with: name, role, the logistics
/// company behind a manager, verified status, [facts] the app knows (e.g. a
/// buyer's record) and the [orders] you have together. Built only from data
/// the app already has; the server has no profile page for buyers or
/// logistics companies.
Future<void> showChatProfileSheet(
  BuildContext context, {
  required ChatParticipant participant,
  List<String> facts = const [],
  List<ChatProfileOrder> orders = const [],
}) {
  final style = ChatRoleStyle.of(participant);
  final company = ChatDirectory.companyOf(participant);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (sheet) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(sheet).size.height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Center(child: ChatRoleAvatar(participant: participant, size: 72)),
            const SizedBox(height: 12),
            Text(
              ChatDirectory.displayName(participant),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Center(child: RoleBadge(style: style)),
            const SizedBox(height: 12),
            if (company != null)
              _ProfileLine(icon: Icons.badge_outlined, text: sheet.trf('Managed by {name}', {'name': participant.name})),
            _ProfileLine(
              icon: participant.verified ? Icons.verified : Icons.info_outline,
              text: participant.isMock
                  ? sheet.tr('A test buyer made by a farmer, not a real business.')
                  : participant.verified
                      ? sheet.tr('Verified by AniHatid')
                      : sheet.tr('Not verified'),
              color: participant.verified ? style.color : null,
            ),
            for (final f in facts) _ProfileLine(icon: Icons.insights_outlined, text: f),
            const SizedBox(height: 10),
            TrText(
              'ORDERS TOGETHER',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.ink(Colors.grey.shade600), letterSpacing: 0.8),
            ),
            const SizedBox(height: 6),
            if (orders.isEmpty)
              TrText('No orders together yet.', style: TextStyle(color: AppColors.ink(Colors.grey.shade600)))
            else
              for (final o in orders.take(20))
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: style.light.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: Text(o.title, style: const TextStyle(fontWeight: FontWeight.w600))),
                      const SizedBox(width: 8),
                      Flexible(
                        child: TrText(
                          o.status,
                          textAlign: TextAlign.end,
                          style: TextStyle(fontSize: 12.5, color: style.color, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    ),
  );
}

class _ProfileLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color? color;
  const _ProfileLine({required this.icon, required this.text, this.color});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color ?? AppColors.ink(Colors.grey.shade600)),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(fontSize: 13.5, color: color ?? AppColors.text))),
          ],
        ),
      );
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
      color: hasUnread ? AppColors.pale(palette.theirs) : AppColors.surface,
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
                          child: Text(
                            ChatDirectory.displayName(conversation.participant),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              color: AppColors.text,
                              fontWeight: hasUnread ? FontWeight.bold : FontWeight.w600,
                            ),
                          ),
                        ),
                        for (final badge in badges) ...[const SizedBox(width: 4), badge],
                      ],
                    ),
                    const SizedBox(height: 3),
                    // Every row says who it is: Farmer, Buyer or Logistics,
                    // and for a logistics company, the person behind it.
                    Row(
                      children: [
                        ChatRoleChip(participant: conversation.participant),
                        if (ChatDirectory.companyOf(conversation.participant) != null) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              conversation.participant.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    TrText(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: conversation.blocked ? Colors.red.shade700 : AppColors.ink(Colors.grey.shade700),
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
  // The role is on the chip above this line.
  return 'Tap to open the chat';
}
