import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Chat text that hasn't reached the server, kept on the phone so it is
/// still there after leaving the chat or closing the app (weak signal):
/// messages that failed to send, and what was typed but not sent yet.
///
/// Only text is kept: photos are too big for the phone's small storage.
/// Everything is per account and per chat, and is wiped on logout.
/// Nothing is ever sent by itself: the user taps Retry.
class UnsentMessages {
  UnsentMessages._();

  static const String _failedPrefix = 'chat_unsent:';
  static const String _draftPrefix = 'chat_draft:';

  /// A chat's text is never longer than this (the server's own limit is
  /// smaller), so a broken save can't fill the phone.
  static const int _maxChars = 4000;

  static String? _key(String prefix, String? userId, int conversationId) {
    if (userId == null || userId.isEmpty) return null;
    return '$prefix$userId:$conversationId';
  }

  /// Failed messages of one chat, oldest first.
  static Future<List<String>> failed(String? userId, int conversationId) async {
    final key = _key(_failedPrefix, userId, conversationId);
    if (key == null) return const [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [for (final item in list) if (item is String && item.trim().isNotEmpty) item];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> saveFailed(String? userId, int conversationId, List<String> bodies) async {
    final key = _key(_failedPrefix, userId, conversationId);
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final kept = [
        for (final b in bodies)
          if (b.trim().isNotEmpty) b.length > _maxChars ? b.substring(0, _maxChars) : b,
      ];
      if (kept.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, jsonEncode(kept));
      }
    } catch (e) {
      debugPrint('Saving unsent messages failed: ${e.runtimeType}');
    }
  }

  /// What was typed in one chat but not sent, or ''.
  static Future<String> draft(String? userId, int conversationId) async {
    final key = _key(_draftPrefix, userId, conversationId);
    if (key == null) return '';
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(key) ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> saveDraft(String? userId, int conversationId, String text) async {
    final key = _key(_draftPrefix, userId, conversationId);
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (text.trim().isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, text.length > _maxChars ? text.substring(0, _maxChars) : text);
      }
    } catch (e) {
      debugPrint('Saving a chat draft failed: ${e.runtimeType}');
    }
  }

  /// Forgets every account's unsent text (logout).
  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((k) => k.startsWith(_failedPrefix) || k.startsWith(_draftPrefix)).toList()) {
        await prefs.remove(key);
      }
    } catch (e) {
      debugPrint('Clearing unsent messages failed: ${e.runtimeType}');
    }
  }
}
