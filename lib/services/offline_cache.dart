import 'dart:async';
import 'dart:convert';
import 'dart:io' show HandshakeException, SocketException;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;
import 'package:shared_preferences/shared_preferences.dart';
import 'api_constants.dart';
import 'auth_service.dart';
import 'ratings_service.dart';

/// Weak-signal mode: the last answer of each list (orders, listings,
/// deliveries, chats, notifications, profile) is kept on the phone. When the
/// internet drops, the app shows that saved answer instead of an error, and
/// [OfflineStatus] tells the screens to show "Offline: saved information
/// from 10:42 AM". The next answer that arrives from the server clears it.
///
/// Only GET requests are saved, per account, and only for the lists above
/// (never photos or uploads). Nothing is ever sent from the saved copy, and
/// it is wiped on logout.
class OfflineStatus {
  OfflineStatus._();

  /// When the saved information being shown was loaded; null when online.
  static final ValueNotifier<DateTime?> showingSavedFrom = ValueNotifier<DateTime?>(null);

  static void _showing(DateTime savedAt) {
    final current = showingSavedFrom.value;
    // The oldest saved time is the one to warn about.
    if (current == null || savedAt.isBefore(current)) showingSavedFrom.value = savedAt;
  }

  static void _online() {
    if (showingSavedFrom.value != null) showingSavedFrom.value = null;
  }
}

/// The saved answers, in SharedPreferences.
class OfflineCache {
  OfflineCache._();

  static const String _prefix = 'offline_get:';

  /// Answers larger than this aren't saved (keeps the phone's storage small).
  static const int maxBytes = 400 * 1024;

  /// Paths whose answers are worth keeping for weak signal.
  static const List<String> _savedPaths = [
    '/orders',
    '/listings',
    'deliveries',
    '/trips',
    '/vehicles',
    '/drivers',
    '/conversations',
    '/notifications',
    '/me/',
    '/farms',
    '/payouts',
    '/payout-number',
    '/strikes',
    '/calendar',
  ];

  /// Never kept: photos, uploads, payment pages and price quotes (they must
  /// always be fresh).
  static const List<String> _neverPaths = ['photo', 'upload', '/pay/', '/quote/', 'checkout'];

  static bool isSaved(Uri url) {
    final path = url.path;
    if (_neverPaths.any(path.contains)) return false;
    return _savedPaths.any(path.contains);
  }

  static String? _keyFor(Uri url) {
    final user = AuthService.currentUserData;
    final id = (user?['user_id'] ?? user?['id'])?.toString();
    if (id == null || id.isEmpty) return null;
    return '$_prefix$id:$url';
  }

  static Future<void> save(Uri url, List<int> body, String? contentType) async {
    if (body.length > maxBytes) return;
    final key = _keyFor(url);
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        key,
        jsonEncode({'at': DateTime.now().toIso8601String(), 'type': contentType, 'body': base64Encode(body)}),
      );
    } catch (e) {
      debugPrint('Offline save failed: ${e.runtimeType}');
    }
  }

  static Future<({List<int> body, String? type, DateTime at})?> load(Uri url) async {
    final key = _keyFor(url);
    if (key == null) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final at = DateTime.tryParse('${map['at']}');
      final body = base64Decode('${map['body']}');
      if (at == null) return null;
      return (body: body, type: map['type'] as String?, at: at);
    } catch (e) {
      return null;
    }
  }

  /// Forgets every saved answer (logout).
  static Future<void> clear() async {
    OfflineStatus._online();
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((k) => k.startsWith(_prefix)).toList()) {
        await prefs.remove(key);
      }
    } catch (e) {
      debugPrint('Offline clear failed: ${e.runtimeType}');
    }
  }
}

/// The app's HTTP client (installed in main() with http.runWithClient): GET
/// answers of [OfflineCache.isSaved] lists are kept, and given back when the
/// phone can't reach the server, or when the signal is too slow.
class OfflineCachingClient extends http.BaseClient {
  final http.Client _inner;

  // Not http.Client(): inside runWithClient that would make this same
  // client again, without end.
  OfflineCachingClient([http.Client? inner]) : _inner = inner ?? IOClient();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final cacheable = request.method == 'GET' && OfflineCache.isSaved(request.url);
    if (!cacheable) {
      final response = await _inner.send(request);
      if (response.statusCode < 500) OfflineStatus._online();
      if (response.statusCode == 403 && request.url.toString().startsWith(ApiConstants.baseUrl)) {
        return _watchRatingsPending(request, response);
      }
      return response;
    }
    final slow = Completer<void>();
    final answer = _fetch(request, tooLate: () => slow.isCompleted);
    try {
      // A weak signal is as bad as none: after a short wait the saved copy
      // is shown. The answer is still kept when it comes, for the next load.
      return await answer.timeout(OfflineStatus.showingSavedFrom.value == null ? slowAfter : slowAgain);
    } on TimeoutException {
      final saved = await _savedAnswer(request);
      if (saved == null) return answer;
      slow.complete();
      unawaited(answer.then<void>((_) {}, onError: (_) {}));
      return saved;
    } on Exception catch (e) {
      if (!_isNoConnection(e)) rethrow;
      final saved = await _savedAnswer(request);
      if (saved == null) rethrow;
      return saved;
    }
  }

  /// How long a list may take before its saved copy is shown, and how long
  /// while saved copies are already on the screen.
  static const Duration slowAfter = Duration(seconds: 6);
  static const Duration slowAgain = Duration(seconds: 2);

  /// Asks the server and keeps a good answer. [tooLate]: the saved copy is
  /// already shown, so "Offline" stays until the next load.
  Future<http.StreamedResponse> _fetch(http.BaseRequest request, {required bool Function() tooLate}) async {
    final response = await _inner.send(request);
    if (response.statusCode != 200) {
      if (response.statusCode < 500 && !tooLate()) OfflineStatus._online();
      return response;
    }
    final bytes = await response.stream.toBytes();
    if (!tooLate()) OfflineStatus._online();
    unawaited(OfflineCache.save(request.url, bytes, response.headers['content-type']));
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      response.statusCode,
      contentLength: bytes.length,
      request: request,
      headers: response.headers,
      reasonPhrase: response.reasonPhrase,
    );
  }

  static Future<http.StreamedResponse?> _savedAnswer(http.BaseRequest request) async {
    final saved = await OfflineCache.load(request.url);
    if (saved == null) return null;
    OfflineStatus._showing(saved.at);
    return http.StreamedResponse(
      Stream<List<int>>.value(saved.body),
      200,
      contentLength: saved.body.length,
      request: request,
      headers: {
        'content-type': saved.type ?? 'application/json; charset=utf-8',
        'x-anihatid-saved-at': saved.at.toIso8601String(),
      },
    );
  }

  /// A `403 ratings_pending` answer (Ratings Due, capstone ticket 40)
  /// opens the rating screen wherever it came from. The answer is passed
  /// on unchanged, so the screen that sent it can say why it failed.
  static Future<http.StreamedResponse> _watchRatingsPending(http.BaseRequest request, http.StreamedResponse response) async {
    final bytes = await response.stream.toBytes();
    try {
      final body = utf8.decode(bytes, allowMalformed: true);
      if (RatingsDue.isRatingsPending(body)) RatingsDue.blocked(body);
    } catch (_) {}
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      response.statusCode,
      contentLength: bytes.length,
      request: request,
      headers: response.headers,
      reasonPhrase: response.reasonPhrase,
    );
  }

  static bool _isNoConnection(Exception e) =>
      e is SocketException || e is HandshakeException || e is http.ClientException || e is TimeoutException;

  @override
  void close() => _inner.close();
}
