import 'dart:async';
import '../utils/server_words.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;

/// Turns a failed request into one plain sentence a farmer can read.
///
/// The server (Django REST Framework) reports errors in several shapes:
///   {"detail": "Not found."}
///   {"price_per_kg": ["A valid number is required."]}
///   {"non_field_errors": ["This crop already has a listing."]}
///   an HTML page when the server itself crashed (HTTP 500 / 502)
/// Use [fromResponse] for an answer with an error status code, and
/// [fromException] for a request that never got an answer.
class ApiErrors {
  ApiErrors._();

  static const String sessionExpired = 'Your session has expired. Please log in again.';

  static const String tookTooLong = 'The server took too long to answer. Please try again.';

  static const String noConnection = 'Couldn\'t reach the server. Check your internet connection.';

  static const String unexpectedAnswer = 'The server sent an unexpected answer. Please try again in a minute.';

  /// For a "create" request that timed out: the server may have saved it
  /// anyway, so the farmer must look before sending it a second time.
  static const String maybeNotSaved =
      'The server took too long to answer. It may not have been saved. Check the list before trying again.';

  /// The sentence to show for the error answer [r]. [fallback] says what
  /// failed ("Couldn't save the farm.") and is used when the server gave no
  /// readable reason.
  static String fromResponse(http.Response r, String fallback) {
    final code = r.statusCode;
    // Checked before the body: the server's own 401 text is
    // "Given token not valid for any token type", which means nothing to a farmer.
    if (code == 401) return sessionExpired;

    final reason = messageInBody(r.body);
    if (reason != null) return reason;

    if (code == 403) return sessionExpired;
    if (code >= 500) return '$fallback The server had a problem (error $code). Please try again in a few minutes.';
    return '$fallback (error $code)';
  }

  /// The sentence to show when the request threw [error] instead of answering.
  static String fromException(Object error) {
    if (error is TimeoutException) return tookTooLong;
    // A 2xx answer whose body is not the JSON we expected.
    if (error is FormatException || error is TypeError) return unexpectedAnswer;
    return noConnection;
  }

  static bool isTimeout(Object error) => error is TimeoutException;

  /// The server's reason inside an error [body], or null when the body has
  /// none (empty, an HTML error page, or JSON without any text).
  static String? messageInBody(String body) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      return null; // not JSON, e.g. an HTML "Server Error (500)" page
    }
    final found = _firstMessage(decoded, 0);
    if (found == null) return null;
    final text = inAppWords(found);
    return text.length > 200 ? '${text.substring(0, 200)}...' : text;
  }

  // Keys that describe the answer but are not a reason to show.
  static const Set<String> _notAMessage = {'status', 'status_code', 'code', 'success', 'ok'};

  // Keys whose text is about the whole request, so no field name is shown.
  static const Set<String> _wholeRequestKeys = {'detail', 'message', 'error', 'errors', 'non_field_errors', '__all__'};

  static String? _firstMessage(dynamic value, int depth) {
    if (depth > 4) return null;
    if (value is String) {
      final text = value.trim();
      return text.isEmpty ? null : text;
    }
    if (value is List) {
      for (final item in value) {
        final text = _firstMessage(item, depth + 1);
        if (text != null) return text;
      }
      return null;
    }
    if (value is! Map) return null;

    // A general reason first, then the first field with an error.
    for (final key in const ['detail', 'message', 'error', 'non_field_errors']) {
      final text = _firstMessage(value[key], depth + 1);
      if (text != null) return text;
    }
    for (final entry in value.entries) {
      final key = entry.key.toString();
      if (_notAMessage.contains(key)) continue;
      final text = _firstMessage(entry.value, depth + 1);
      if (text == null) continue;
      // A nested object ({"address": {"barangay": [...]}}) is already
      // labelled with its own field name.
      if (entry.value is Map || _wholeRequestKeys.contains(key)) return text;
      return '${_fieldLabel(key)}: $text';
    }
    return null;
  }

  /// "price_per_kg" -> "Price per kg".
  static String _fieldLabel(String key) {
    final words = key.replaceAll('_', ' ').trim();
    if (words.isEmpty) return key;
    return words[0].toUpperCase() + words.substring(1);
  }
}
