import 'dart:async';
import '../app_header.dart';
import 'package:farmm/theme/app_theme.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/conversation_models.dart';
import '../../services/conversation_inbox.dart';
import '../../services/conversation_service.dart';
import '../../services/unsent_messages.dart';
import 'chat_widgets.dart';
import 'farmer_auto_reply.dart';
import '../../localization/app_phrases.dart';
import '../../utils/capitalize_input.dart';

/// The chat screen shared by bulk buyers and farmers: a header, the
/// messages (mine on the right, theirs on the left, with day lines and
/// photos), and a composer for text and up to 5 photos.
///
/// While it can be seen it checks for new messages every few seconds (not
/// while the app is in the background or another screen covers it), and
/// marks the other person's messages as read when it opens, when new ones
/// arrive and when it is uncovered. The ⋮ menu blocks, unblocks or reports
/// the other person.
class ConversationView extends StatefulWidget {
  final ConversationService service;
  final ChatConversation conversation;

  /// The logged-in user's account id, to tell my messages from theirs.
  /// When unknown, any message not sent by the other person is mine.
  final String? myUserId;
  final ChatPalette palette;

  /// The middle of the header: avatar, name, badges and links.
  final Widget Function(BuildContext context, ChatConversation conversation) headerBuilder;

  /// The inbox to keep in step (unread counts, block changes).
  final ConversationInbox? inbox;

  /// Called once when the session turns out to be gone.
  final void Function(String message)? onNeedsLogin;

  /// Shown when there are no messages yet.
  final String emptyHint;

  /// What the other person is, for notes like "You blocked this farmer".
  final String otherWord;

  /// How often to check for new messages while open.
  final Duration pollEvery;

  /// Shows a local, clearly labelled auto-reply after the user sends a
  /// message while the other person seems offline (bulk buyer → farmer).
  /// Not sent to the server.
  final bool farmerAutoReply;

  /// On the farmer's side: shows, under each buyer message that got an
  /// auto-reply on the buyer's phone, the same reply as the farmer's own
  /// labelled note. [farmerName] is the name used in the reply.
  final bool showSentAutoReplies;
  final String farmerName;

  const ConversationView({
    super.key,
    required this.service,
    required this.conversation,
    required this.myUserId,
    required this.palette,
    required this.headerBuilder,
    this.inbox,
    this.onNeedsLogin,
    this.emptyHint = 'Say hello to start the conversation.',
    this.otherWord = 'user',
    this.pollEvery = const Duration(seconds: 5),
    this.farmerAutoReply = false,
    this.showSentAutoReplies = false,
    this.farmerName = '',
  });

  @override
  State<ConversationView> createState() => _ConversationViewState();
}

/// A message being sent (or that failed to send) from this phone.
class _Outgoing {
  final String body;
  final List<ChatPhoto> photos;

  /// Why it failed, or null while it is being sent. Empty for a message
  /// kept on the phone from an earlier visit.
  String? error;

  _Outgoing({required this.body, required this.photos, this.error});

  /// Kept on the phone when it fails: text only (photos are too big).
  bool get canKeep => photos.isEmpty && body.trim().isNotEmpty;
}

/// The line between two days in the message list.
/// A local auto-reply shown after the message it answers (never sent).
class _AutoReplyNote {
  final int afterMessageId;
  final String text;

  /// True on the farmer's side: the farmer's own reply, on the right.
  final bool mine;
  const _AutoReplyNote(this.afterMessageId, this.text, {this.mine = false});
}

class _DayLine {
  final DateTime day;
  const _DayLine(this.day);
}

enum _ChatAction { block, unblock, report }

class _ConversationViewState extends State<ConversationView> with WidgetsBindingObserver {
  late ChatConversation _conversation = widget.conversation;

  /// Messages from the server, oldest first, without duplicates.
  final List<ChatMessage> _messages = [];
  final List<_AutoReplyNote> _autoReplies = [];
  final Set<int> _messageIds = {};

  /// Ids of messages sent from this screen (always mine).
  final Set<int> _sentIds = {};
  final List<_Outgoing> _outgoing = [];

  bool _loading = true;
  ConversationException? _loadError;

  /// Newest id seen when checking the server; the next check asks for
  /// messages after it. (Messages I just sent don't move it, so a message
  /// that arrived just before mine is never skipped.)
  int _cursor = 0;
  Timer? _pollTimer;
  bool _polling = false;

  /// Newest message of theirs already marked as read.
  int _readThrough = 0;
  bool _sending = false;
  bool _askedToLogin = false;

  /// False while another full screen (e.g. the farmer's profile) covers
  /// this chat. Then nothing is marked read, so the unread count and the
  /// "New message" note still tell the user.
  bool _onScreen = true;

  /// What this chat is known by in the inbox: its route (or this screen
  /// when it has none).
  Object? _screen;

  final TextEditingController _text = TextEditingController();
  final List<ChatPhoto> _photos = [];
  final ImagePicker _picker = ImagePicker();
  bool _picking = false;

  /// The message list (reversed: offset 0 is the newest message).
  final ScrollController _scroll = ScrollController();

  int get _id => _conversation.id;
  ConversationService get _service => widget.service;
  ChatPalette get _palette => widget.palette;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAll();
    _loadSavedAutoReplies();
    _loadUnsent();
    _text.addListener(_draftChanged);
  }

  // --- Unsent text kept on the phone (weak signal) ---

  Timer? _draftTimer;

  /// Messages that failed on an earlier visit, and the unsent typed text.
  Future<void> _loadUnsent() async {
    final failed = await UnsentMessages.failed(widget.myUserId, _id);
    final draft = await UnsentMessages.draft(widget.myUserId, _id);
    if (!mounted) return;
    setState(() {
      for (final body in failed) {
        if (!_outgoing.any((o) => o.body == body)) {
          _outgoing.add(_Outgoing(body: body, photos: const [], error: ''));
        }
      }
    });
    if (draft.isNotEmpty && _text.text.isEmpty) {
      _text.value = TextEditingValue(text: draft, selection: TextSelection.collapsed(offset: draft.length));
    }
  }

  /// Saves the failed text messages of this chat.
  void _keepFailed() {
    unawaited(UnsentMessages.saveFailed(
      widget.myUserId,
      _id,
      [for (final o in _outgoing) if (o.error != null && o.canKeep) o.body],
    ));
  }

  /// Saves what is typed, a moment after typing stops.
  void _draftChanged() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 600), _saveDraft);
  }

  void _saveDraft() => unawaited(UnsentMessages.saveDraft(widget.myUserId, _id, _text.text));

  /// Auto-replies shown in this chat before stay where they were.
  Future<void> _loadSavedAutoReplies() async {
    if (!widget.farmerAutoReply) return;
    final saved = await FarmerAutoReply.savedFor(widget.myUserId, _id);
    if (!mounted || saved.isEmpty) return;
    setState(() {
      for (final r in saved) {
        if (!_autoReplies.any((n) => n.afterMessageId == r.afterMessageId)) {
          _autoReplies.add(_AutoReplyNote(r.afterMessageId, r.text));
        }
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tickers are off while a full screen covers this one (dialogs and
    // menus don't count), so this runs again when that changes.
    final onScreen = TickerMode.valuesOf(context).enabled;
    final screen = _screen ??= ModalRoute.of(context) ?? this;
    widget.inbox?.chatShown(screen, _id, onScreen: onScreen);
    if (onScreen == _onScreen) return;
    _onScreen = onScreen;
    // While loading, _loadAll does this when it is done.
    if (_loading || _loadError != null) return;
    if (onScreen) {
      // Back on screen: read what came in, and catch up.
      _markRead();
      _poll();
      _startPolling();
    } else {
      _stopPolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopPolling();
    widget.inbox?.chatClosed(_screen ?? this);
    _draftTimer?.cancel();
    _text.removeListener(_draftChanged);
    _saveDraft();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_loading && _loadError == null && _onScreen) {
        _poll();
        _startPolling();
      }
    } else if (state == AppLifecycleState.paused) {
      // Don't check for messages while the app is in the background.
      _stopPolling();
    }
  }

  // --- Loading and checking for new messages ---

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(widget.pollEvery, (_) => _poll());
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  /// Loads the whole history (page by page on the server side).
  Future<void> _loadAll() async {
    if (!_loading || _loadError != null) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final messages = await _service.fetchMessages(_id);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _messages.clear();
        _messageIds.clear();
        _add(messages);
        _cursor = messages.isEmpty ? 0 : messages.map((m) => m.id).reduce(math.max);
      });
      _markRead();
      if (_onScreen) _startPolling();
    } on ConversationException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e;
      });
      _askToLogin(e);
    }
  }

  /// Asks the server for messages newer than [_cursor].
  Future<void> _poll() async {
    if (_polling || _loading || _loadError != null || !mounted) return;
    _polling = true;
    try {
      final fresh = await _service.fetchMessages(_id, after: _cursor);
      if (!mounted || fresh.isEmpty) return;
      var added = false;
      setState(() {
        added = _add(fresh);
        _cursor = math.max(_cursor, fresh.map((m) => m.id).reduce(math.max));
      });
      if (added) _markRead();
    } on ConversationException catch (e) {
      debugPrint('[Chat] Checking for new messages failed: $e');
      if (e.needsLogin) {
        _pollTimer?.cancel();
        _pollTimer = null;
        _askToLogin(e);
      }
    } finally {
      _polling = false;
    }
  }

  /// Adds messages that aren't shown yet and keeps them oldest first.
  /// Call inside setState. Returns true when something was added.
  bool _add(List<ChatMessage> messages) {
    var added = false;
    for (final message in messages) {
      if (_messageIds.add(message.id)) {
        _messages.add(message);
        added = true;
      }
    }
    if (added) _messages.sort((a, b) => a.id.compareTo(b.id));
    return added;
  }

  bool _isMine(ChatMessage message) {
    if (_sentIds.contains(message.id)) return true;
    final me = widget.myUserId;
    if (me != null && me.isNotEmpty) return message.senderId == me;
    final them = _conversation.participant.userId;
    return them != null && message.senderId != null && message.senderId != them;
  }

  /// Tells the server the newest message of theirs was read (only while
  /// this chat can be seen).
  Future<void> _markRead() async {
    if (!_onScreen) return;
    ChatMessage? latest;
    for (final message in _messages.reversed) {
      if (!_isMine(message)) {
        latest = message;
        break;
      }
    }
    if (latest == null || latest.id <= _readThrough) return;
    final previous = _readThrough;
    final target = latest.id;
    _readThrough = target;
    final inbox = widget.inbox;
    try {
      await _service.markRead(_id, target);
      inbox?.markConversationRead(_id);
    } on ConversationException catch (e) {
      debugPrint('[Chat] Marking messages read failed: $e');
      // Try again with the next new message.
      if (_readThrough == target) _readThrough = previous;
    }
  }

  void _askToLogin(ConversationException e) {
    if (!e.needsLogin || _askedToLogin) return;
    _askedToLogin = true;
    widget.onNeedsLogin?.call(e.message);
  }

  // --- Sending ---

  Future<void> _send() async {
    if (_sending || _conversation.blocked) return;
    final text = _text.text.trim();
    if (text.isEmpty && _photos.isEmpty) return;
    final outgoing = _Outgoing(body: text, photos: List.of(_photos));
    setState(() {
      _outgoing.add(outgoing);
      _photos.clear();
    });
    _text.clear();
    _draftTimer?.cancel();
    _saveDraft();
    _scrollToNewest();
    await _deliver(outgoing);
  }

  /// Jumps back to the newest message (after sending while scrolled up).
  void _scrollToNewest() {
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  /// Sends (or re-sends) one message. On failure it stays on screen with
  /// Retry and Delete.
  Future<void> _deliver(_Outgoing outgoing) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      outgoing.error = null;
    });
    try {
      final message = await _service.sendMessage(_id, body: outgoing.body, photos: outgoing.photos);
      if (!mounted) return;
      _sentIds.add(message.id);
      setState(() {
        _outgoing.remove(outgoing);
        _add([message]);
        _maybeAutoReply(message);
      });
      _keepFailed();
    } on ConversationException catch (e) {
      if (!mounted) return;
      setState(() {
        outgoing.error = e.message;
        if (e.messagingUnavailable) _conversation = _conversation.copyWith(blocked: true);
      });
      _keepFailed();
      _askToLogin(e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Farmer looks offline (no message from them in a while): show one
  /// labelled auto-reply under the buyer's message, once per chat.
  void _maybeAutoReply(ChatMessage sent) {
    if (!widget.farmerAutoReply || _conversation.participant.role != 'Farmer') return;
    DateTime? lastFarmerAt;
    for (final m in _messages.reversed) {
      if (!_isMine(m)) {
        lastFarmerAt = m.createdAt;
        break;
      }
    }
    final text = FarmerAutoReply.replyFor(
      conversationId: _id,
      farmerName: _conversation.participant.name,
      buyerMessage: sent.body,
      lastFarmerMessageAt: lastFarmerAt,
    );
    if (text != null) {
      _autoReplies.add(_AutoReplyNote(sent.id, text));
      // Kept on the phone, so it is still there when the chat is opened again.
      FarmerAutoReply.remember(widget.myUserId, _id, sent.id, text).ignore();
    }
  }

  Future<void> _pickPhotos() async {
    final remaining = ConversationService.maxPhotos - _photos.length;
    if (remaining <= 0) {
      _snack('You can add up to ${ConversationService.maxPhotos} photos to one message.');
      return;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.photo_camera_outlined, color: _palette.accent),
                title: const TrText('Take a photo'),
                onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
              ),
              ListTile(
                leading: Icon(Icons.photo_library_outlined, color: _palette.accent),
                title: const TrText('Choose from gallery'),
                subtitle: Text(remaining == 1
                    ? context.tr('You can add 1 more photo')
                    : context.trf('You can add up to {count} photos', {'count': remaining})),
                onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;

    setState(() => _picking = true);
    var tooMany = false, wrongType = 0, tooBig = 0;
    final added = <ChatPhoto>[];
    try {
      final List<XFile> files;
      if (source == ImageSource.camera) {
        final file = await _picker.pickImage(source: ImageSource.camera, imageQuality: 80, maxWidth: 1600, maxHeight: 1600);
        files = file == null ? const [] : [file];
      } else {
        files = await _picker.pickMultiImage(imageQuality: 80, maxWidth: 1600, maxHeight: 1600, limit: remaining);
      }
      tooMany = files.length > remaining;
      for (final file in files.take(remaining)) {
        final bytes = await file.readAsBytes();
        final type = ChatPhoto.contentTypeOf(bytes);
        if (type == null) {
          wrongType++;
        } else if (bytes.length > ChatPhoto.maxBytes) {
          tooBig++;
        } else {
          added.add(ChatPhoto(bytes: bytes, contentType: type));
        }
      }
    } catch (e) {
      debugPrint('[Chat] Picking photos failed: $e');
      if (mounted) _snack('Couldn\'t open your photos. Check the app\'s camera and photo permissions.');
    }
    if (!mounted) return;
    setState(() {
      _picking = false;
      _photos.addAll(added);
    });
    if (wrongType > 0) {
      _snack('Only JPG, PNG or WebP photos can be sent.');
    } else if (tooBig > 0) {
      _snack('Each photo must be 5 MB or smaller.');
    } else if (tooMany) {
      _snack('Only the first $remaining photos were added (${ConversationService.maxPhotos} per message).');
    }
  }

  // --- Block and report ---

  Future<void> _onMenu(_ChatAction action) async {
    switch (action) {
      case _ChatAction.block:
        await _block();
      case _ChatAction.unblock:
        await _unblock();
      case _ChatAction.report:
        await _report();
    }
  }

  Future<void> _block() async {
    final name = _conversation.participant.name;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.trf('Block {name}?', {'name': name})),
        content: SingleChildScrollView(
          child: Text(
            context.trf(
              'You won\'t be able to send each other messages. You can unblock {name} later from this menu.',
              {'name': name},
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const TrText('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const TrText('Block', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _changeBlock(() => _service.block(_id), '$name is blocked.');
  }

  Future<void> _unblock() async {
    await _changeBlock(() => _service.unblock(_id), '${_conversation.participant.name} is unblocked.');
  }

  Future<void> _changeBlock(Future<ChatConversation> Function() call, String done) async {
    final inbox = widget.inbox;
    final generation = inbox?.generation;
    try {
      final updated = await call();
      // Not into the next account's inbox after a logout.
      if (inbox != null && inbox.generation == generation) inbox.upsert(updated);
      if (!mounted) return;
      setState(() => _conversation = updated);
      _snack(done);
    } on ConversationException catch (e) {
      if (!mounted) return;
      _snack(e.message);
      _askToLogin(e);
    }
  }

  Future<void> _report() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _ReportDialog(name: _conversation.participant.name, accent: _palette.accent),
    );
    if (reason == null || !mounted) return;
    try {
      await _service.report(_id, reason);
      if (mounted) _snack('Thank you. Your report was sent to the FTH team.');
    } on ConversationException catch (e) {
      if (!mounted) return;
      _snack(e.message);
      _askToLogin(e);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: TrText(message)));
  }

  // --- Leaving with an unsent message ---

  /// True when something here hasn't reached the server yet: typed text,
  /// picked photos, or a message that is still sending or failed.
  /// Typed text and failed text messages are kept on the phone, so only
  /// photos and a message still sending need asking (or everything, when
  /// the account isn't known and nothing can be kept).
  bool get _hasUnsent {
    if (widget.myUserId == null || widget.myUserId!.isEmpty) {
      return _text.text.trim().isNotEmpty || _photos.isNotEmpty || _outgoing.isNotEmpty;
    }
    return _photos.isNotEmpty || _outgoing.any((o) => o.error == null || !o.canKeep);
  }

  /// Back with an unsent message: ask before leaving the chat.
  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const TrText('Leave this chat?'),
        content: const SingleChildScrollView(
          child: TrText('Your message hasn\'t been sent yet. If you leave now, it may be lost.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const TrText('Stay')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const TrText('Leave', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    // pop() skips the PopScope below, so this really leaves.
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  // --- Layout ---

  @override
  Widget build(BuildContext context) {
    final page = AnnotatedRegion<SystemUiOverlayStyle>(
      value: headerOverlay(RoleTone.current),
      child: Scaffold(
        backgroundColor: AppColors.page,
        body: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              _buildHeader(),
              Expanded(child: _buildMessages()),
              // With very large text (and the keyboard open) the composer
              // could push everything off screen, so it gets at most half
              // the height and scrolls inside.
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.5),
                child: _buildComposer(),
              ),
            ],
          ),
        ),
      ),
    );
    // The back arrow and Android Back ask first when a message hasn't been
    // sent. Built again as the text changes, so the rule follows typing.
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _text,
      child: page,
      builder: (context, _, child) => PopScope(
        canPop: !_hasUnsent,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmLeave();
        },
        child: child!,
      ),
    );
  }

  /// A custom header instead of an AppBar, so it can grow with large text.
  Widget _buildHeader() {
    final participant = _conversation.participant;
    final tone = RoleTone.current;
    return Material(
      color: tone.head,
      shape: headerShape,
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              const BackButton(),
              Expanded(child: widget.headerBuilder(context, _conversation)),
              PopupMenuButton<_ChatAction>(
                tooltip: context.tr('More options'),
                icon: Icon(Icons.more_vert, color: tone.onHead),
                onSelected: _onMenu,
                itemBuilder: (context) => [
                  if (_conversation.blockedByMe)
                    PopupMenuItem(
                      value: _ChatAction.unblock,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.lock_open, color: AppColors.textMuted),
                        title: TrText('Unblock'),
                      ),
                    )
                  else if (participant.isAvailable)
                    const PopupMenuItem(
                      value: _ChatAction.block,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.block, color: Colors.red),
                        title: TrText('Block'),
                      ),
                    ),
                  PopupMenuItem(
                    value: _ChatAction.report,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.flag_outlined, color: _palette.accent),
                      title: const TrText('Report'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessages() {
    if (_loading && _messages.isEmpty) {
      return Center(child: CircularProgressIndicator(color: _palette.accent));
    }
    final error = _loadError;
    if (error != null && _messages.isEmpty) {
      return _CenteredNote(
        icon: error.needsLogin ? Icons.lock_outline : Icons.cloud_off,
        title: error.needsLogin ? 'Please log in again' : 'Couldn\'t load the messages',
        message: error.message,
        action: error.needsLogin
            ? null
            : OutlinedButton.icon(
                onPressed: _loadAll,
                icon: const Icon(Icons.refresh),
                label: const TrText('Retry'),
                style: OutlinedButton.styleFrom(foregroundColor: RoleTone.forAccent(_palette.accent).strong),
              ),
      );
    }

    final entries = _entries();
    if (entries.isEmpty) {
      return _CenteredNote(icon: Icons.chat_bubble_outline, title: 'No messages yet', message: widget.emptyHint);
    }
    // Reversed, so the newest message sits at the bottom and the list
    // opens there.
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      itemCount: entries.length,
      itemBuilder: (context, index) => _buildEntry(entries[entries.length - 1 - index]),
    );
  }

  /// Day lines, messages and messages being sent, oldest first.
  List<Object> _entries() {
    final entries = <Object>[];
    DateTime? lastDay;
    final notes = widget.showSentAutoReplies
        ? [
            for (final r in FarmerAutoReply.farmerSideReplies(
              messages: _messages,
              isFarmer: _isMine,
              farmerName: widget.farmerName,
            ))
              _AutoReplyNote(r.afterMessageId, r.text, mine: true),
          ]
        : _autoReplies;
    for (final message in _messages) {
      final at = message.createdAt;
      if (at != null && (lastDay == null || !isSameChatDay(lastDay, at))) {
        entries.add(_DayLine(at));
        lastDay = at;
      }
      entries.add(message);
      for (final note in notes) {
        if (note.afterMessageId == message.id) entries.add(note);
      }
    }
    if (_outgoing.isNotEmpty) {
      final now = DateTime.now();
      if (lastDay == null || !isSameChatDay(lastDay, now)) entries.add(_DayLine(now));
      entries.addAll(_outgoing);
    }
    return entries;
  }

  Widget _buildEntry(Object entry) {
    if (entry is _DayLine) return ChatDaySeparator(day: entry.day);
    if (entry is ChatMessage) return _buildMessage(entry);
    if (entry is _Outgoing) return _buildOutgoing(entry);
    if (entry is _AutoReplyNote) {
      return entry.mine
          ? _AutoReplyBubble(
              text: entry.text,
              mine: true,
              color: _palette.accent,
              label: FarmerAutoReply.farmerSideLabel,
            )
          : _AutoReplyBubble(text: entry.text);
    }
    return const SizedBox.shrink();
  }

  Widget _buildMessage(ChatMessage message) {
    final at = message.createdAt;
    final mine = _isMine(message);
    final bubble = _Bubble(
      key: ValueKey('message-${message.id}'),
      mine: mine,
      palette: _palette,
      body: message.unsent ? '' : message.body,
      unsent: message.unsent,
      time: at == null ? null : chatTimeLabel(at),
      photos: message.unsent || message.imageIds.isEmpty ? null : _remotePhotos(message.imageIds),
    );
    // Hold your own message to unsend it, while that is still allowed.
    if (!mine || !message.canUnsend) return bubble;
    return GestureDetector(
      key: ValueKey('unsend-${message.id}'),
      behavior: HitTestBehavior.translucent,
      onLongPress: () => _unsend(message),
      child: bubble,
    );
  }

  Future<void> _unsend(ChatMessage message) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Unsend this message?'),
        content: const TrText('It will be removed for both of you. They may have read it already.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: TrText('Unsend', style: TextStyle(color: AppColors.ink(Colors.red.shade700), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    try {
      final updated = await _service.unsend(_id, message.id);
      if (!mounted) return;
      setState(() {
        final i = _messages.indexWhere((m) => m.id == message.id);
        if (i >= 0) _messages[i] = updated;
      });
    } on ConversationException catch (e) {
      if (mounted) _snack(e.message);
    } catch (_) {
      if (mounted) _snack('Couldn\'t unsend the message. Please try again.');
    }
  }

  Widget _remotePhotos(List<int> imageIds) {
    final size = imageIds.length == 1 ? 200.0 : 110.0;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (var i = 0; i < imageIds.length; i++)
          GestureDetector(
            onTap: () => showChatImageViewer(
              context,
              service: _service,
              conversationId: _id,
              imageIds: imageIds,
              initialIndex: i,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: size,
                height: size,
                color: AppColors.line,
                child: ChatRemoteImage(
                  key: ValueKey('photo-$_id-${imageIds[i]}'),
                  service: _service,
                  conversationId: _id,
                  imageId: imageIds[i],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildOutgoing(_Outgoing outgoing) {
    final error = outgoing.error;
    final photos = outgoing.photos.isEmpty
        ? null
        : Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final photo in outgoing.photos)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(photo.bytes, width: 72, height: 72, fit: BoxFit.cover),
                ),
            ],
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Opacity(
          opacity: error == null ? 0.7 : 1,
          child: _Bubble(mine: true, palette: _palette, body: outgoing.body, photos: photos),
        ),
        if (error == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.5, color: _palette.accent),
                ),
                const SizedBox(width: 6),
                TrText('Sending…', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ],
            ),
          )
        else
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Icon(Icons.error_outline, size: 16, color: AppColors.ink(Colors.red.shade700)),
              if (error.isEmpty)
                TrText(
                  'Not sent. Saved on this phone: tap Retry when you have signal.',
                  style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.red.shade700)),
                )
              else
                Text(context.trf('Not sent: {error}', {'error': error}), style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.red.shade700))),
              TextButton(
                onPressed: _sending || _conversation.blocked ? null : () => _deliver(outgoing),
                child: TrText('Retry', style: TextStyle(color: RoleTone.forAccent(_palette.accent).strong, fontWeight: FontWeight.bold)),
              ),
              TextButton(
                onPressed: () {
                  setState(() => _outgoing.remove(outgoing));
                  _keepFailed();
                },
                child: TrText('Delete', style: TextStyle(color: AppColors.textMuted)),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildComposer() {
    if (_conversation.blocked) {
      final participant = _conversation.participant;
      final String note;
      if (!participant.isAvailable) {
        note = 'This account is no longer available, so you can\'t send messages here.';
      } else if (_conversation.blockedByMe) {
        note = 'You blocked this ${widget.otherWord}. Unblock them from the menu (top right) to send messages.';
      } else {
        note = 'You can\'t send messages in this chat right now.';
      }
      return Material(
        color: AppColors.soft,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.lock_outline, color: AppColors.textMuted),
                const SizedBox(width: 10),
                Expanded(child: TrText(note, style: TextStyle(fontSize: 13, color: AppColors.text))),
              ],
            ),
          ),
        ),
      );
    }

    // Fewer lines for the text box when the text is very large.
    final bigText = MediaQuery.textScalerOf(context).scale(14) > 21;
    return Material(
      color: AppColors.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_photos.isNotEmpty)
                SizedBox(
                  height: 76,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    itemCount: _photos.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) => _PhotoPreview(
                      photo: _photos[index],
                      onRemove: _sending ? null : () => setState(() => _photos.removeAt(index)),
                    ),
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: context.tr('Add photos'),
                    onPressed: _picking || _sending || _photos.length >= ConversationService.maxPhotos ? null : _pickPhotos,
                    icon: Icon(Icons.add_photo_alternate_outlined, color: _palette.accent),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _text,
                      minLines: 1,
                      maxLines: bigText ? 3 : 5,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                      // Enter (the keyboard's send key) sends right away;
                      // long messages still wrap onto more lines.
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      // Keeps the keyboard open for the next message.
                      onEditingComplete: () {},
                      inputFormatters: [CapitalizeInput.sentences, LengthLimitingTextInputFormatter(ConversationService.maxBodyLength)],
                      decoration: InputDecoration(
                        hintText: context.tr('Write a message…'),
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFFF3F4F6),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _text,
                    builder: (context, value, _) {
                      if (_sending) {
                        return Padding(
                          padding: const EdgeInsets.all(12),
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: _palette.accent),
                          ),
                        );
                      }
                      final canSend = value.text.trim().isNotEmpty || _photos.isNotEmpty;
                      return IconButton.filled(
                        tooltip: context.tr('Send'),
                        onPressed: canSend ? _send : null,
                        style: IconButton.styleFrom(
                          backgroundColor: _palette.accent,
                          foregroundColor: RoleTone.forAccent(_palette.accent).onButton,
                        ),
                        icon: const Icon(Icons.send_rounded),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One message bubble: mine on the right in the accent colour, theirs on
/// the left in the soft colour.
class _Bubble extends StatelessWidget {
  final bool mine;
  final ChatPalette palette;
  final String body;
  final String? time;
  final Widget? photos;

  /// The sender unsent it: shown as "Message unsent".
  final bool unsent;

  const _Bubble({
    super.key,
    required this.mine,
    required this.palette,
    required this.body,
    this.time,
    this.photos,
    this.unsent = false,
  });

  @override
  Widget build(BuildContext context) {
    final maxWidth = MediaQuery.sizeOf(context).width * 0.78;
    final textColor = mine ? Colors.white : AppColors.text;
    const round = Radius.circular(16);
    const tail = Radius.circular(4);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: mine ? palette.mine : AppColors.pale(palette.theirs),
            border: mine ? null : Border.all(color: palette.border),
            borderRadius: BorderRadius.only(
              topLeft: round,
              topRight: round,
              bottomLeft: mine ? round : tail,
              bottomRight: mine ? tail : round,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              ?photos,
              if (photos != null && body.isNotEmpty) const SizedBox(height: 6),
              if (body.isNotEmpty) Text(body, style: TextStyle(color: textColor, fontSize: 15, height: 1.3)),
              if (unsent)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.block_rounded, size: 15, color: mine ? Colors.white70 : AppColors.textMuted),
                    const SizedBox(width: 6),
                    TrText(
                      'Message unsent',
                      style: TextStyle(
                        color: mine ? Colors.white70 : AppColors.textMuted,
                        fontSize: 14,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              if (time != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: TrText(
                    time!,
                    style: TextStyle(fontSize: 12, color: mine ? Colors.white70 : AppColors.textMuted),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A picked photo in the composer, with an x to remove it.
class _PhotoPreview extends StatelessWidget {
  final ChatPhoto photo;
  final VoidCallback? onRemove;

  const _PhotoPreview({required this.photo, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.memory(photo.bytes, width: 64, height: 64, fit: BoxFit.cover),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: Material(
            color: AppColors.textMuted,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onRemove,
              // Bigger than it looks needed, so the x is easy to hit.
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(Icons.close, size: 18, color: Colors.white),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A centred icon, title and text that scrolls when the text is large.
class _CenteredNote extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const _CenteredNote({required this.icon, required this.title, required this.message, this.action});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 56, color: Colors.grey.shade400),
                  const SizedBox(height: 12),
                  TrText(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.text),
                  ),
                  const SizedBox(height: 6),
                  TrText(message, textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted, height: 1.4)),
                  if (action != null) ...[const SizedBox(height: 16), action!],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks why the user is reporting this chat. Pops with the reason, or
/// null when cancelled.
class _ReportDialog extends StatefulWidget {
  final String name;
  final Color accent;

  const _ReportDialog({required this.name, required this.accent});

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final TextEditingController _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.trf('Report {name}?', {'name': widget.name})),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const TrText('The FTH team will review this chat. Tell us what went wrong.'),
            const SizedBox(height: 12),
            TextField(
              inputFormatters: [CapitalizeInput.sentences],
              controller: _reason,
              autofocus: true,
              minLines: 2,
              maxLines: 4,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: context.tr('e.g. spam, rude messages, a suspicious offer'),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const TrText('Cancel')),
        TextButton(
          onPressed: _reason.text.trim().isEmpty ? null : () => Navigator.pop(context, _reason.text.trim()),
          child: TrText('Send report', style: TextStyle(color: widget.accent, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

/// The farmer's auto-reply: left side, cream with an orange label, so it is
/// clearly an automatic note and not a message the farmer typed.
class _AutoReplyBubble extends StatelessWidget {
  final String text;

  /// The farmer's side: on the right, in the farmer's colour.
  final bool mine;
  final Color color;
  final String label;

  const _AutoReplyBubble({
    required this.text,
    this.mine = false,
    this.color = _orange,
    this.label = FarmerAutoReply.label,
  });

  static const Color _orange = Color(0xFFF57C00);

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: mine ? color.withValues(alpha: 0.08) : AppColors.pale(Color(0xFFFFF5E6)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.schedule_send, size: 14, color: color),
                  const SizedBox(width: 4),
                  Flexible(
                    child: TrText(
                      label,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: color),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(text, style: TextStyle(fontSize: 14, color: AppColors.text)),
            ],
          ),
        ),
      ),
    );
  }
}
