import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/conversation_models.dart';
import '../../providers/cart_provider.dart';
import '../../services/auth_service.dart';
import '../../services/conversation_inbox.dart';
import '../../services/conversation_service.dart';
import '../../services/crop_service.dart' show MarketplaceException;
import '../../widgets/chat/chat_widgets.dart';
import 'buyer_chat_screen.dart';
import 'buyer_order_notifications.dart';
import 'buyer_session.dart';
import 'cart_screen.dart';
import 'marketplace_widgets.dart';

// Bulk buyer <-> farmer messages: the Messages tab (inbox), the "Message"
// button, the unread count, and a watcher that announces new messages.
// The chat itself is BuyerChatScreen (buyer_chat_screen.dart).

/// The farmer whose chat is being opened right now, so a second tap on any
/// Message button waits instead of starting another request.
final ValueNotifier<String?> _openingChatWith = ValueNotifier<String?>(null);

/// Starts (or reopens) the chat with the verified farmer [farmerId] (a
/// listing's `farmerId`) and opens it. Problems are shown in a SnackBar.
Future<void> openFarmerChat(BuildContext context, {required String farmerId, String? farmerName}) async {
  if (_openingChatWith.value != null) return; // double tap
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context);
  final id = farmerId.trim();
  final name = (farmerName ?? '').trim();
  final who = name.isEmpty ? 'This farmer' : name;

  if (id.isEmpty) {
    messenger?.showSnackBar(SnackBar(content: Text('$who can\'t receive messages yet.')));
    return;
  }
  if (!AuthService.isAuthenticated) {
    messenger?.showSnackBar(const SnackBar(content: Text('Please log in to message farmers.')));
    return;
  }

  _openingChatWith.value = id;
  final inbox = BuyerMessagesController.instance;
  // Logging out resets the inbox: an answer that comes after that belongs
  // to the old account and is dropped.
  final generation = inbox.generation;
  bool loggedOut() => inbox.generation != generation || !AuthService.isAuthenticated;
  try {
    final conversation = await ConversationService.buyer.startConversation(id);
    if (loggedOut()) return;
    inbox.upsert(conversation);
    _openingChatWith.value = null;
    if (!navigator.mounted) return;
    await _showChat(navigator, conversation);
  } on ConversationException catch (e) {
    if (loggedOut()) return;
    if (e.needsLogin) {
      if (context.mounted) await BuyerSession.showSessionExpired(context, message: e.message);
      return;
    }
    messenger?.showSnackBar(SnackBar(
      content: Text(e.recipientUnavailable ? '$who can\'t receive messages right now.' : e.message),
    ));
  } finally {
    _openingChatWith.value = null;
  }
}

/// Shows the chat [conversation]. When it is already open under other
/// screens (chat -> View profile -> Message), it goes back to it instead
/// of opening a second copy.
Future<void> _showChat(NavigatorState navigator, ChatConversation conversation) async {
  final inbox = BuyerMessagesController.instance;
  final open = inbox.openChatScreen(conversation.id);
  if (open is Route && open.isActive && open.navigator == navigator) {
    navigator.popUntil((route) => route == open);
    return;
  }
  final generation = inbox.generation;
  await navigator.push(
    MaterialPageRoute(builder: (_) => BuyerChatScreen(conversation: conversation)),
  );
  // Back from the chat: bring the unread counts up to date (not after a
  // logout).
  if (inbox.generation == generation && AuthService.isAuthenticated) unawaited(inbox.refresh());
}

/// Outlined orange "Message" button that opens the chat with a farmer.
/// [compact] shows only the chat icon (for tight rows).
class MessageFarmerButton extends StatelessWidget {
  final String farmerId;
  final String? farmerName;
  final bool compact;

  /// The button's text ("Message farmer" on an order).
  final String label;

  /// Closes the current route first (e.g. the order sheet), so the chat
  /// and its messages aren't opened from a sheet that is going away.
  final bool closeSheetFirst;

  /// Smallest height of the text button (48 on order cards, next to the
  /// other full-size buttons).
  final double minHeight;

  const MessageFarmerButton({
    super.key,
    required this.farmerId,
    this.farmerName,
    this.compact = false,
    this.label = 'Message',
    this.closeSheetFirst = false,
    this.minHeight = 40,
  });

  void _open(BuildContext context) {
    var target = context;
    if (closeSheetFirst) {
      target = Navigator.of(context, rootNavigator: true).context;
      Navigator.of(context).pop();
    }
    openFarmerChat(target, farmerId: farmerId, farmerName: farmerName);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: _openingChatWith,
      builder: (context, opening, _) {
        final busy = opening != null;
        final spinning = opening == farmerId.trim();
        final VoidCallback? onPressed = busy ? null : () => _open(context);
        final Widget icon = spinning
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: BuyerColors.orange),
              )
            : const Icon(Icons.chat_bubble_outline, size: 20);
        final name = (farmerName ?? '').trim();

        if (compact) {
          return IconButton.outlined(
            tooltip: name.isEmpty ? 'Message the farmer' : 'Message $name',
            onPressed: onPressed,
            icon: icon,
            style: IconButton.styleFrom(
              foregroundColor: BuyerColors.orange,
              side: const BorderSide(color: BuyerColors.orange),
            ),
          );
        }
        return OutlinedButton.icon(
          onPressed: onPressed,
          icon: icon,
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          style: OutlinedButton.styleFrom(
            foregroundColor: BuyerColors.orange,
            side: const BorderSide(color: BuyerColors.orange),
            minimumSize: Size(64, minHeight),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      },
    );
  }
}

/// The bulk buyer's conversations and unread total. The last list is kept
/// so the Messages tab opens instantly. Call [reset] on logout.
class BuyerMessagesController extends ConversationInbox {
  BuyerMessagesController._() : super(ConversationService.buyer);

  static final BuyerMessagesController instance = BuyerMessagesController._();
}

/// The Messages tab: every chat with a farmer, newest first, with unread
/// counts. Pull down to refresh; it also refreshes whenever it is shown.
class BuyerMessagesTab extends StatefulWidget {
  /// True while this tab is the visible one.
  final bool active;

  const BuyerMessagesTab({super.key, required this.active});

  @override
  State<BuyerMessagesTab> createState() => _BuyerMessagesTabState();
}

class _BuyerMessagesTabState extends State<BuyerMessagesTab> {
  final BuyerMessagesController _inbox = BuyerMessagesController.instance;

  @override
  void initState() {
    super.initState();
    if (widget.active) _refreshAfterFrame();
  }

  @override
  void didUpdateWidget(covariant BuyerMessagesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _refreshAfterFrame();
  }

  /// After the frame: refreshing notifies listeners, which must not happen
  /// while the dashboard is building.
  void _refreshAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && AuthService.isAuthenticated) _inbox.refresh();
    });
  }

  Future<void> _open(ChatConversation conversation) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => BuyerChatScreen(conversation: conversation)),
    );
    if (mounted) unawaited(_inbox.refresh());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text('Messages', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        actions: const [_CartButton(), BuyerNotificationBell()],
      ),
      body: RefreshIndicator(
        color: BuyerColors.orange,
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
        return const MarketplaceLoading(label: 'Loading your messages...');
      }
      if (error != null) {
        return MarketplaceError(
          error: MarketplaceException(error.message, needsLogin: error.needsLogin),
          onRetry: _inbox.refresh,
          title: 'Couldn\'t load your messages',
        );
      }
      return const MarketplaceMessage(
        icon: Icons.chat_bubble_outline,
        title: 'No messages yet',
        message: 'Tap Message on a farmer or crop to start a conversation.',
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: conversations.length + (error != null ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 76),
      itemBuilder: (context, index) {
        if (error != null) {
          if (index == 0) return _RefreshErrorBanner(message: error.message, onRetry: _inbox.refresh);
          index--;
        }
        final conversation = conversations[index];
        final participant = conversation.participant;
        return ConversationTile(
          key: ValueKey(conversation.id),
          conversation: conversation,
          palette: buyerChatPalette,
          avatar: FarmerAvatar(name: participant.name, photoUrl: farmerPhotoFor(participant.userId), size: 48),
          badges: [if (participant.verified && participant.isFarmer) const VerifiedBadge(compact: true)],
          subtitle: conversationSubtitle(conversation, blockedWord: 'farmer'),
          onTap: () => _open(conversation),
        );
      },
    );
  }
}

/// "Couldn't refresh" above a list that is still shown.
class _RefreshErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _RefreshErrorBanner({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, color: Colors.red[700], size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Couldn\'t refresh: $message',
              style: TextStyle(color: Colors.red[800], fontSize: 12.5),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

/// Cart icon with the number of cart lines; opens the cart.
class _CartButton extends StatelessWidget {
  const _CartButton();

  @override
  Widget build(BuildContext context) {
    final count = context.watch<CartProvider>().itemCount;
    return BadgeIconButton(
      icon: Icons.shopping_cart_outlined,
      count: count,
      tooltip: 'Cart',
      iconColor: Colors.orange,
      badgeColor: Colors.red,
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen())),
    );
  }
}

/// The Messages icon for the bottom bar, with the unread count.
/// Use `BuyerMessagesNavIcon(selected: true)` as the active icon.
class BuyerMessagesNavIcon extends StatelessWidget {
  final bool selected;

  const BuyerMessagesNavIcon({super.key, this.selected = false});

  @override
  Widget build(BuildContext context) {
    final inbox = BuyerMessagesController.instance;
    return ListenableBuilder(
      listenable: inbox,
      builder: (context, _) {
        final count = inbox.unreadTotal;
        return Badge(
          isLabelVisible: count > 0,
          backgroundColor: Colors.red,
          label: Text(count > 99 ? '99+' : '$count'),
          child: Icon(selected ? Icons.chat_bubble : Icons.chat_bubble_outline),
        );
      },
    );
  }
}

/// Keeps the unread count fresh while the buyer dashboard is open: it
/// refreshes on open, when the app comes back to the foreground and every
/// 45 seconds (not while the app is in the background or logged out).
/// When a farmer sends something new it shows "New message from (name)"
/// with an Open button.
class BuyerMessagesWatcher extends StatefulWidget {
  final Widget child;

  /// Opens the Messages tab; used by "Open" when several farmers wrote.
  /// Without it, "Open" opens the newest chat with new messages.
  final VoidCallback? onOpenInbox;

  const BuyerMessagesWatcher({super.key, required this.child, this.onOpenInbox});

  @override
  State<BuyerMessagesWatcher> createState() => _BuyerMessagesWatcherState();
}

class _BuyerMessagesWatcherState extends State<BuyerMessagesWatcher> with WidgetsBindingObserver {
  static const Duration _refreshEvery = Duration(seconds: 45);

  final BuyerMessagesController _inbox = BuyerMessagesController.instance;
  Timer? _timer;

  /// Unread count per conversation at the last check; null until the first
  /// list, so messages that were already waiting aren't announced.
  Map<int, int>? _lastUnread;

  /// True while the inbox is loading a new list from the server.
  bool _refreshing = false;

  /// The "New message from ..." SnackBar until it closes.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _announcement;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _inbox.addListener(_onInboxChanged);
    if (_inbox.hasLoaded) _lastUnread = _unreadById();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    _startTimer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _inbox.removeListener(_onInboxChanged);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _startTimer();
    } else if (state == AppLifecycleState.paused) {
      // Don't ask the server while the app is in the background.
      _timer?.cancel();
      _timer = null;
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = AuthService.isAuthenticated ? Timer.periodic(_refreshEvery, (_) => _refresh()) : null;
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    if (!AuthService.isAuthenticated) {
      // Logged out: stop asking.
      _timer?.cancel();
      _timer = null;
      return;
    }
    await _inbox.refresh();
  }

  Map<int, int> _unreadById() => {for (final c in _inbox.conversations) c.id: c.unreadCount};

  void _onInboxChanged() {
    if (!mounted) return;
    if (_inbox.isLoading) {
      _refreshing = true;
      return;
    }
    if (!_inbox.hasLoaded) {
      // Logged out (reset) or not loaded yet: start over. A note about the
      // old account's messages must not stay on the login screen.
      _lastUnread = null;
      _refreshing = false;
      if (_announcement != null) {
        _announcement = null;
        ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      }
      return;
    }
    final before = _lastUnread;
    _lastUnread = _unreadById();
    // Only a fresh list from the server can bring new messages; local
    // changes (a chat marked read, a chat just started) are just recorded.
    final fromServer = _refreshing;
    _refreshing = false;
    if (before == null || !fromServer) return;

    final fresh = _inbox.conversations
        .where((c) => !_inbox.isOnScreen(c.id) && c.unreadCount > (before[c.id] ?? 0))
        .toList();
    if (fresh.isNotEmpty) _announce(fresh);
  }

  void _announce(List<ChatConversation> fresh) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final navigator = Navigator.of(context);
    final generation = _inbox.generation;
    final first = fresh.first;
    final text = fresh.length == 1
        ? 'New message from ${first.participant.name}'
        : 'New messages from ${first.participant.name} and ${fresh.length - 1} more';

    messenger.hideCurrentSnackBar();
    final announcement = messenger.showSnackBar(SnackBar(
      backgroundColor: BuyerColors.orange,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 5),
      // A SnackBar with a button stays until tapped unless told otherwise.
      persist: false,
      content: Row(
        children: [
          const Icon(Icons.chat_bubble, color: Colors.white, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ],
      ),
      action: SnackBarAction(
        label: 'Open',
        textColor: Colors.white,
        onPressed: () {
          // Only for the dashboard and account that got the message.
          if (!mounted || _inbox.generation != generation || !AuthService.isAuthenticated) return;
          final openInbox = widget.onOpenInbox;
          if (fresh.length > 1 && openInbox != null) {
            openInbox();
            return;
          }
          if (!navigator.mounted) return;
          unawaited(_showChat(navigator, first));
        },
      ),
    ));
    _announcement = announcement;
    announcement.closed.whenComplete(() {
      if (identical(_announcement, announcement)) _announcement = null;
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
