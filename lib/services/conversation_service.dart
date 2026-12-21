import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/conversation_models.dart';
import 'api_constants.dart';
import 'auth_service.dart';

/// Why a chat request failed, with a message that can be shown as is.
class ConversationException implements Exception {
  final String message;
  final int? statusCode;

  /// The session is gone (HTTP 401, or a 403 that isn't about blocking).
  final bool needsLogin;

  /// 403 "Messaging is unavailable.": someone blocked the other, or the
  /// other account is no longer available.
  final bool messagingUnavailable;

  /// 404 "Recipient is unavailable." when starting a chat: the person isn't
  /// verified (or has the same role).
  final bool recipientUnavailable;

  const ConversationException(
    this.message, {
    this.statusCode,
    this.needsLogin = false,
    this.messagingUnavailable = false,
    this.recipientUnavailable = false,
  });

  @override
  String toString() => message;
}

/// Buyer <-> farmer chat on the backend's shared conversation API. The
/// routes are the same for both roles, under `/api/businesses` for bulk
/// buyers and `/api/farmers` for farmers, with the logged-in user's token.
///
/// Every method throws [ConversationException] when it fails.
class ConversationService {
  ConversationService._(this.basePath);

  /// Chat for the logged-in bulk buyer.
  static final ConversationService buyer = ConversationService._('/api/businesses');

  /// Chat for the logged-in farmer.
  static final ConversationService farmer = ConversationService._('/api/farmers');

  /// Chat for the logged-in logistics manager (with farmers and buyers).
  static final ConversationService logistics = ConversationService._('/api/movers');

  /// `/api/businesses`, `/api/farmers` or `/api/logistics`.
  final String basePath;

  /// The server sends at most this many messages per request.
  static const int pageSize = 100;

  /// Limits the server checks when a message is sent.
  static const int maxPhotos = 5;
  static const int maxBodyLength = 4000;

  /// The free server can be slow, especially while it handles a few requests
  /// in a row (opening a chat, blocking and reporting).
  static const Duration _timeout = Duration(seconds: 40);
  static const Duration _uploadTimeout = Duration(seconds: 60);

  /// Stops paging after this many pages (10,000 messages) just in case.
  static const int _maxPages = 100;

  /// Photo links last 5 minutes on the server; reuse them for 4.
  static const Duration _imageUrlMaxAge = Duration(minutes: 4);
  final Map<String, ({String url, DateTime fetchedAt})> _imageUrls = {};
  final Map<String, Future<String>> _imageUrlsInFlight = {};

  Uri _url(String path, [Map<String, String>? query]) {
    final url = Uri.parse('${ApiConstants.baseUrl}$basePath/conversations/$path');
    return query == null ? url : url.replace(queryParameters: query);
  }

  // --- Conversations ---

  /// GET conversations/: newest first, with unread counts.
  Future<List<ChatConversation>> listConversations() async {
    final data = await _request('GET', _url(''), what: 'load your messages');
    final rows = data is List ? data : (data is Map && data['results'] is List ? data['results'] as List : const []);
    final result = <ChatConversation>[];
    for (final row in rows) {
      // One unreadable row must not hide the others.
      try {
        result.add(ChatConversation.fromJson(Map<String, dynamic>.from(row as Map)));
      } catch (e) {
        debugPrint('[Chat] Skipped unreadable conversation: $e');
      }
    }
    return result;
  }

  /// POST conversations/: opens the chat with [recipientId], or returns
  /// the one that already exists. Throws with [recipientUnavailable] when
  /// the server says "Recipient is unavailable." (404).
  Future<ChatConversation> startConversation(String recipientId) async {
    final id = int.tryParse(recipientId.trim());
    if (id == null || id <= 0) {
      throw const ConversationException('This person can\'t receive messages.', recipientUnavailable: true);
    }
    final data = await _request('POST', _url(''), body: {'recipient_id': id}, what: 'start the chat');
    return _conversationFrom(data);
  }

  // --- Messages ---

  /// GET `messages/?after=<id>`: every message newer than [after], oldest
  /// first. The server sends 100 at a time, so this keeps asking until a
  /// page comes back with fewer. `after: 0` loads the whole history.
  Future<List<ChatMessage>> fetchMessages(int conversationId, {int after = 0}) async {
    final messages = <ChatMessage>[];
    var cursor = after;
    for (var page = 0; page < _maxPages; page++) {
      final data = await _request(
        'GET',
        _url('$conversationId/messages/', {'after': '$cursor'}),
        what: 'load the messages',
      );
      final rows = data is List ? data : const [];
      for (final row in rows) {
        try {
          messages.add(ChatMessage.fromJson(Map<String, dynamic>.from(row as Map)));
        } catch (e) {
          debugPrint('[Chat] Skipped unreadable message: $e');
        }
      }
      if (rows.length < pageSize || messages.isEmpty) break;
      // Next page starts after the newest message so far.
      final last = messages.last.id;
      if (last <= cursor) break;
      cursor = last;
    }
    return messages;
  }

  /// Uploads [photos] (if any), then POSTs the message. Returns the message
  /// as the server saved it.
  Future<ChatMessage> sendMessage(int conversationId, {String body = '', List<ChatPhoto> photos = const []}) async {
    final text = body.trim();
    if (text.isEmpty && photos.isEmpty) {
      throw const ConversationException('Type a message or add a photo.');
    }
    if (text.length > maxBodyLength) {
      throw const ConversationException('Messages can be at most $maxBodyLength characters.');
    }
    if (photos.length > maxPhotos) {
      throw const ConversationException('You can send up to $maxPhotos photos at a time.');
    }

    final tokens = <String>[];
    for (final photo in photos) {
      tokens.add(await uploadPhoto(conversationId, photo));
    }
    final data = await _request(
      'POST',
      _url('$conversationId/messages/'),
      body: {'body': text, 'uploads': tokens},
      what: 'send the message',
    );
    if (data is! Map) throw const ConversationException('The server sent an unexpected answer.');
    return ChatMessage.fromJson(Map<String, dynamic>.from(data));
  }

  /// Uploads one photo and returns the token to send with the message:
  /// POST uploads/ for a storage slot, then PUT the bytes to its link.
  Future<String> uploadPhoto(int conversationId, ChatPhoto photo) async {
    if (photo.bytes.length > ChatPhoto.maxBytes) {
      throw const ConversationException('Each photo must be 5 MB or smaller.');
    }
    final slot = await _request(
      'POST',
      _url('$conversationId/uploads/'),
      body: {'content_type': photo.contentType, 'size': photo.bytes.length},
      what: 'prepare the photo',
    );
    final uploadUrl = slot is Map ? slot['upload_url']?.toString() : null;
    final token = slot is Map ? slot['upload_token']?.toString() : null;
    if (uploadUrl == null || uploadUrl.isEmpty || token == null || token.isEmpty) {
      throw const ConversationException('Photo upload isn\'t available right now.');
    }
    final headers = <String, String>{'Content-Type': photo.contentType};
    final extra = slot['upload_headers'];
    if (extra is Map) {
      extra.forEach((key, value) => headers[key.toString()] = value.toString());
    }

    // The storage link is already signed, so no login token is sent there.
    final http.Response response;
    try {
      response = await http.put(Uri.parse(uploadUrl), headers: headers, body: photo.bytes).timeout(_uploadTimeout);
    } on TimeoutException {
      throw const ConversationException('Uploading the photo took too long. Please try again.');
    } catch (e) {
      debugPrint('[Chat] Photo upload failed: $e');
      throw const ConversationException('Couldn\'t upload the photo. Check your internet connection.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      debugPrint('[Chat] Photo upload rejected: HTTP ${response.statusCode}');
      throw ConversationException(
        'Couldn\'t upload the photo (HTTP ${response.statusCode}). Please try again.',
        statusCode: response.statusCode,
      );
    }
    return token;
  }

  /// A short-lived link to view a photo in a message. Links are reused for
  /// a few minutes, and two callers asking at once share one request.
  /// [refresh] asks for a new link (e.g. after the old one failed to load).
  Future<String> imageUrl(int conversationId, int imageId, {bool refresh = false}) {
    final key = '$conversationId/$imageId';
    final cached = _imageUrls[key];
    if (!refresh && cached != null && DateTime.now().difference(cached.fetchedAt) < _imageUrlMaxAge) {
      return Future.value(cached.url);
    }
    // (A block body: returning the removed future here would make
    // whenComplete wait for itself.)
    return _imageUrlsInFlight[key] ??= _fetchImageUrl(conversationId, imageId, key).whenComplete(() {
      _imageUrlsInFlight.remove(key);
    });
  }

  Future<String> _fetchImageUrl(int conversationId, int imageId, String key) async {
    final data = await _request('GET', _url('$conversationId/images/$imageId/'), what: 'load the photo');
    final url = data is Map ? data['url']?.toString() : null;
    if (url == null || url.isEmpty) throw const ConversationException('This photo isn\'t available.');
    _imageUrls[key] = (url: url, fetchedAt: DateTime.now());
    return url;
  }

  /// POST read/: marks everything up to [messageId] as read. Returns the
  /// id the server now counts as read.
  Future<int?> markRead(int conversationId, int messageId) async {
    final data = await _request(
      'POST',
      _url('$conversationId/read/'),
      body: {'message_id': messageId},
      what: 'mark the messages as read',
    );
    return data is Map ? int.tryParse('${data['read_through']}') : null;
  }

  // --- Safety ---

  /// POST block/: stops messages both ways. Returns the updated chat.
  ///
  /// The admin dashboard lists reports, not blocks, so every block also
  /// files a report (POST report/) starting with "BLOCKED", with [reason]
  /// when one was given. The block stands even if that report fails.
  Future<ChatConversation> block(int conversationId, {String? reason}) async {
    final data = await _request('POST', _url('$conversationId/block/'), what: 'block this user');
    final why = reason?.trim() ?? '';
    try {
      await report(
        conversationId,
        why.isEmpty ? 'BLOCKED: this user blocked the other person (no reason given).' : 'BLOCKED: $why',
      );
    } on ConversationException catch (e) {
      debugPrint('[Chat] Block report not sent: ${e.message}');
    }
    return _conversationFrom(data);
  }

  /// DELETE messages/{id}/: unsends one of this user's own messages (only
  /// until its `unsend_until`). Returns the message, now unsent.
  Future<ChatMessage> unsend(int conversationId, int messageId) async {
    final data = await _request('DELETE', _url('$conversationId/messages/$messageId/'), what: 'unsend the message');
    if (data is! Map) throw const ConversationException('The server sent an unexpected answer.');
    try {
      return ChatMessage.fromJson(Map<String, dynamic>.from(data));
    } on FormatException {
      throw const ConversationException('The server sent an unexpected answer.');
    }
  }

  /// DELETE block/: lifts this user's block. Returns the updated chat.
  Future<ChatConversation> unblock(int conversationId) async {
    final data = await _request('DELETE', _url('$conversationId/block/'), what: 'unblock this user');
    return _conversationFrom(data);
  }

  /// POST report/: sends a report about this chat to the AniHatid team.
  Future<void> report(int conversationId, String reason) async {
    final text = reason.trim();
    if (text.isEmpty) throw const ConversationException('Please say what went wrong.');
    await _request('POST', _url('$conversationId/report/'), body: {'reason': text}, what: 'send the report');
  }

  /// Forgets cached photo links (on logout).
  void clearCache() {
    _imageUrls.clear();
    _imageUrlsInFlight.clear();
  }

  // --- Helpers ---

  ChatConversation _conversationFrom(dynamic data) {
    if (data is! Map) throw const ConversationException('The server sent an unexpected answer.');
    try {
      return ChatConversation.fromJson(Map<String, dynamic>.from(data));
    } on FormatException {
      throw const ConversationException('The server sent an unexpected answer.');
    }
  }

  /// Sends one request with the logged-in user's token (renewed once on
  /// 401) and returns the decoded JSON, or throws [ConversationException].
  Future<dynamic> _request(String method, Uri url, {Object? body, required String what}) async {
    Future<http.Response> send() {
      final headers = AuthService.authenticatedHeaders;
      final encoded = body == null ? null : jsonEncode(body);
      switch (method) {
        case 'POST':
          return http.post(url, headers: headers, body: encoded);
        case 'DELETE':
          return http.delete(url, headers: headers, body: encoded);
        default:
          return http.get(url, headers: headers);
      }
    }

    final http.Response response;
    try {
      response = await AuthService.sendAuthorized(send).timeout(_timeout);
    } on TimeoutException {
      debugPrint('[Chat] $method ${url.path} timed out');
      throw const ConversationException('The server took too long to answer. Please try again.');
    } catch (e) {
      debugPrint('[Chat] $method ${url.path} failed: $e');
      throw const ConversationException('Couldn\'t reach the server. Check your internet connection.');
    }

    final status = response.statusCode;
    if (status >= 200 && status < 300) {
      if (response.body.trim().isEmpty) return null;
      try {
        return jsonDecode(response.body);
      } catch (_) {
        throw const ConversationException('The server sent an unexpected answer.');
      }
    }
    final detail = _serverMessage(response.body);
    debugPrint('[Chat] $method ${url.path} -> HTTP $status ${detail ?? ''}');
    throw _errorFor(status, detail, what);
  }

  /// Turns an error status into a message people can act on.
  static ConversationException _errorFor(int status, String? detail, String what) {
    if (status == 401) {
      return const ConversationException(
        'Your session has expired. Please log in again.',
        statusCode: 401,
        needsLogin: true,
      );
    }
    if (status == 403) {
      if (detail == 'Messaging is unavailable.') {
        return const ConversationException(
          'Messaging is unavailable in this chat.',
          statusCode: 403,
          messagingUnavailable: true,
        );
      }
      return ConversationException(
        detail ?? 'Please log in again to use messages.',
        statusCode: 403,
        needsLogin: true,
      );
    }
    if (status == 404) {
      if (detail == 'Recipient is unavailable.') {
        return const ConversationException(
          'This person can\'t receive messages right now.',
          statusCode: 404,
          recipientUnavailable: true,
        );
      }
      return const ConversationException('This chat is no longer available.', statusCode: 404);
    }
    if (status >= 500 && detail == null) {
      return ConversationException('The server had a problem. Couldn\'t $what. Please try again later.', statusCode: status);
    }
    return ConversationException(detail ?? 'Couldn\'t $what (HTTP $status).', statusCode: status);
  }

  /// The server's own error text: `detail`, or the first validation
  /// message (e.g. `{"non_field_errors": ["Provide text or at least one image."]}`).
  static String? _serverMessage(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map) {
        final direct = data['detail'] ?? data['message'] ?? data['error'];
        if (direct is String && direct.trim().isNotEmpty) return direct.trim();
        for (final value in data.values) {
          final text = value is List && value.isNotEmpty ? value.first.toString() : (value is String ? value : null);
          if (text != null && text.trim().isNotEmpty) return text.trim();
        }
      }
      if (data is List && data.isNotEmpty && data.first is String) return data.first as String;
    } catch (_) {
      // Not JSON (e.g. an HTML error page).
    }
    return null;
  }
}
