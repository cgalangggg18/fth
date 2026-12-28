import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/conversation_models.dart';
import 'conversation_service.dart';

/// The logged-in user's conversation list and unread total, shared by the
/// inbox screen, the unread badges and the open chat. Bulk buyers and
/// farmers each have one (see BuyerMessagesController and
/// FarmerMessagesController).
///
/// The last list is kept, so the inbox opens instantly and only refreshes.
class ConversationInbox extends ChangeNotifier {
  ConversationInbox(this.service);

  final ConversationService service;

  List<ChatConversation> _conversations = const [];
  bool _hasLoaded = false;
  bool _loading = false;
  ConversationException? _error;
  Future<void>? _inFlight;

  /// Goes up on [reset], so an answer that arrives after logout is ignored.
  int _generation = 0;

  /// Open chat screens (keyed by their route) and the chat each shows,
  /// oldest first.
  final Map<Object, int> _openChats = {};

  /// The open chat screens that can be seen right now (not covered by
  /// another full screen).
  final Set<Object> _chatsOnScreen = {};

  /// Changes on every [reset] (logout). Note it before a request and
  /// compare after it, to drop an answer that belongs to the old account.
  int get generation => _generation;

  /// The newest chat that can be seen right now, or null.
  int? get activeConversationId {
    int? id;
    for (final screen in _chatsOnScreen) {
      id = _openChats[screen];
    }
    return id;
  }

  /// True while a chat with [conversationId] can be seen: its new messages
  /// are read there, so they aren't announced.
  bool isOnScreen(int conversationId) =>
      _chatsOnScreen.any((screen) => _openChats[screen] == conversationId);

  /// The newest open chat screen for [conversationId] (maybe covered by
  /// other screens), or null. It is what the chat passed to [chatShown].
  Object? openChatScreen(int conversationId) {
    Object? found;
    for (final entry in _openChats.entries) {
      if (entry.value == conversationId) found = entry.key;
    }
    return found;
  }

  /// A chat screen ([screen], e.g. its route) tells that it shows
  /// [conversationId] and whether it can be seen right now ([onScreen]).
  void chatShown(Object screen, int conversationId, {required bool onScreen}) {
    _openChats[screen] = conversationId;
    if (onScreen) {
      _chatsOnScreen.add(screen);
    } else {
      _chatsOnScreen.remove(screen);
    }
  }

  /// The chat screen [screen] closed.
  void chatClosed(Object screen) {
    _openChats.remove(screen);
    _chatsOnScreen.remove(screen);
  }

  /// Newest conversation first.
  List<ChatConversation> get conversations => _conversations;

  /// True once a list has loaded since the last [reset].
  bool get hasLoaded => _hasLoaded;
  bool get isLoading => _loading;

  /// Why the last refresh failed, or null if it worked.
  ConversationException? get error => _error;

  /// Unread messages over all conversations.
  int get unreadTotal => _conversations.fold(0, (sum, c) => sum + c.unreadCount);

  /// Reloads the list. Calls made while one is running share it.
  /// Refreshes that failed one after another (any success resets it).
  int _failuresInARow = 0;

  /// Failed background refreshes in a row before the error is shown over
  /// chats that are already loaded.
  static const int _failuresBeforeBanner = 2;

  Future<void> refresh() {
    final running = _inFlight;
    if (running != null) return running;
    final future = _load();
    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
    return future;
  }

  Future<void> _load() async {
    final generation = _generation;
    _loading = true;
    notifyListeners();
    try {
      final list = await service.listConversations();
      if (generation != _generation) return;
      _conversations = List.unmodifiable(list);
      _hasLoaded = true;
      _error = null;
      _failuresInARow = 0;
    } on ConversationException catch (e) {
      if (generation != _generation) return;
      _failuresInARow++;
      // One slow background check (the free server is busy, e.g. right after
      // a block) is not worth a red banner over chats that are already on
      // screen: show it when nothing is loaded yet, when the login is over,
      // or when checks keep failing.
      if (!_hasLoaded || e.needsLogin || _failuresInARow >= _failuresBeforeBanner) {
        _error = e;
      }
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// Shows [conversationId] as read right away (the open chat told the
  /// server already).
  void markConversationRead(int conversationId) {
    var changed = false;
    _conversations = List.unmodifiable(_conversations.map((c) {
      if (c.id != conversationId || c.unreadCount == 0) return c;
      changed = true;
      return c.copyWith(unreadCount: 0);
    }));
    if (changed) notifyListeners();
  }

  /// Adds a chat that was just started, or replaces it after it changed
  /// (e.g. blocked or unblocked).
  void upsert(ChatConversation conversation) {
    final index = _conversations.indexWhere((c) => c.id == conversation.id);
    final list = List.of(_conversations);
    if (index >= 0) {
      list[index] = conversation;
    } else {
      list.insert(0, conversation);
    }
    _conversations = List.unmodifiable(list);
    notifyListeners();
  }

  /// Forgets everything (on logout), so the next account starts clean.
  void reset() {
    _generation++;
    _inFlight = null;
    _failuresInARow = 0;
    _conversations = const [];
    _hasLoaded = false;
    _loading = false;
    _error = null;
    _openChats.clear();
    _chatsOnScreen.clear();
    service.clearCache();
    notifyListeners();
  }
}
