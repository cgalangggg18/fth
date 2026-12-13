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

  /// The chat that is open on screen right now (its new messages are read
  /// there, so they aren't announced).
  int? activeConversationId;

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
    } on ConversationException catch (e) {
      if (generation != _generation) return;
      _error = e;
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
    _conversations = const [];
    _hasLoaded = false;
    _loading = false;
    _error = null;
    activeConversationId = null;
    service.clearCache();
    notifyListeners();
  }
}
