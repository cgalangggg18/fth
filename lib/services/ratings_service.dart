import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'api_errors.dart';
import 'auth_service.dart';

// Ratings (capstone tickets 37, 39, 40), the same routes under every role:
//
//   GET  {role}/ratings/due/                         Orders with Ratings Due
//   POST {role}/ratings/due/orders/{id}/skip/        "Skip this Order"
//   POST {role}/ratings/due/skip-all/                "Skip all"
//   GET  {role}/ratings/to-give/                     Orders the person can still rate
//   GET  {role}/ratings/orders/{id}/                 one Order to rate
//   PUT  {role}/ratings/orders/{id}/{rated}/         give or change one Rating
//   GET  {role}/ratings/received/                    revealed Ratings of me
//   POST {role}/ratings/received/{id}/review/        ask for a Rating Review
//   GET  {role}/ratings/given/                       Ratings I gave
//   PUT  {role}/ratings/given/{id}/comment/          rewrite a comment Staff did not show
//   GET  {role}/ratings/summary/                     my own average
//
// The rules live on the server; the app only shows them. A Rating is of a
// person on an Order, never of the app: never show a store review prompt.

DateTime? _when(dynamic v) => v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;
int? _int(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));
double? _double(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
String? _text(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// A Manila day sent as `YYYY-MM-DD`, kept as that calendar day.
DateTime? _day(dynamic v) {
  final s = _text(v);
  if (s == null || s.length < 10) return null;
  return DateTime.tryParse(s.substring(0, 10));
}

/// Another person's average, shown once they have 3 revealed Ratings.
class RatingSummary {
  final double? average;
  final int count;
  final List<RatingComment> comments;

  const RatingSummary({this.average, this.count = 0, this.comments = const []});

  static RatingSummary? tryParse(dynamic json) {
    if (json is! Map) return null;
    final rows = json['comments'];
    return RatingSummary(
      average: _double(json['average']),
      count: _int(json['count']) ?? 0,
      comments: rows is List ? rows.map(RatingComment.tryParse).whereType<RatingComment>().toList() : const [],
    );
  }
}

class RatingComment {
  final String comment;

  /// "a Buyer", "a Farmer", "a Mover" or "a former user"; never a name.
  final String from;
  final int? stars;
  final DateTime? at;

  const RatingComment({required this.comment, required this.from, this.stars, this.at});

  static RatingComment? tryParse(dynamic json) {
    if (json is! Map) return null;
    final text = _text(json['comment']);
    if (text == null) return null;
    return RatingComment(comment: text, from: _text(json['from']) ?? 'someone', stars: _int(json['stars']), at: _when(json['at']));
  }
}

/// What the writer sees of their own Rating.
class MyRating {
  final int id;
  final int? orderId;

  /// `buyer`, `farmer` or `mover`.
  final String rated;
  final int? stars;
  final bool noOpinion;
  final String? comment;

  /// null (no comment), `pending`, `approved`, `rejected` or `removed`.
  final String? commentState;
  final bool revealed;
  final bool canChange;
  final String? notShownReasonText;
  final String? notShownNote;
  final bool canRewriteComment;
  final DateTime? givenAt;

  const MyRating({
    required this.id,
    required this.rated,
    this.orderId,
    this.stars,
    this.noOpinion = false,
    this.comment,
    this.commentState,
    this.revealed = false,
    this.canChange = false,
    this.notShownReasonText,
    this.notShownNote,
    this.canRewriteComment = false,
    this.givenAt,
  });

  static MyRating? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _int(json['rating_id']);
    if (id == null) return null;
    return MyRating(
      id: id,
      orderId: _int(json['order_id']),
      rated: _text(json['rated']) ?? '',
      stars: _int(json['stars']),
      noOpinion: json['no_opinion'] == true,
      comment: _text(json['comment']),
      commentState: _text(json['comment_state']),
      revealed: json['revealed'] == true,
      canChange: json['can_change'] == true,
      notShownReasonText: _text(json['comment_not_shown_reason_text']),
      notShownNote: _text(json['comment_not_shown_note']),
      canRewriteComment: json['can_rewrite_comment'] == true,
      givenAt: _when(json['given_at']),
    );
  }
}

/// One person to answer on an Order.
class RatePerson {
  /// `buyer`, `farmer` or `mover`.
  final String rated;
  final String name;
  final MyRating? rating;
  final bool canAnswer;

  const RatePerson({required this.rated, required this.name, this.rating, this.canAnswer = false});

  bool get answered => rating != null;

  static RatePerson? tryParse(dynamic json) {
    if (json is! Map) return null;
    final rated = _text(json['rated']);
    if (rated == null) return null;
    return RatePerson(
      rated: rated,
      name: _text(json['name']) ?? rated,
      rating: MyRating.tryParse(json['rating']),
      canAnswer: json['can_answer'] == true,
    );
  }
}

/// An Order to rate (with `dueSince` when it has Ratings Due).
class OrderToRate {
  final int orderId;
  final String? cropName;
  final double? quantityKg;
  final DateTime? completedAt;

  /// The last Manila day to rate it.
  final DateTime? rateBy;
  final DateTime? dueSince;
  final bool open;
  final List<RatePerson> people;

  const OrderToRate({
    required this.orderId,
    this.cropName,
    this.quantityKg,
    this.completedAt,
    this.rateBy,
    this.dueSince,
    this.open = false,
    this.people = const [],
  });

  /// People still to answer.
  List<RatePerson> get waiting => [for (final p in people) if (!p.answered && p.canAnswer) p];

  static OrderToRate? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _int(json['order_id']);
    if (id == null) return null;
    final rows = json['people'];
    return OrderToRate(
      orderId: id,
      cropName: _text(json['crop_name']),
      quantityKg: _double(json['quantity_kg']),
      completedAt: _when(json['completed_at']),
      rateBy: _day(json['rate_by']),
      dueSince: _day(json['due_since']),
      open: json['open'] == true,
      people: rows is List ? rows.map(RatePerson.tryParse).whereType<RatePerson>().toList() : const [],
    );
  }

  static List<OrderToRate> listFrom(dynamic rows) =>
      rows is List ? rows.map(OrderToRate.tryParse).whereType<OrderToRate>().toList() : const [];
}

/// A revealed Rating of me.
class ReceivedRating {
  final int id;
  final int? orderId;
  final String from;

  /// `buyer`, `farmer` or `mover`.
  final String? fromRole;
  final int? stars;
  final bool noOpinion;
  final String? comment;
  final DateTime? revealedAt;
  final bool starsRemoved;
  final bool commentRemoved;
  final bool canAskReview;

  /// `asked`, `removed_stars`, `removed_comment`, `removed_both` or `kept`.
  final String? reviewState;
  final String? reviewStateText;
  final String? reviewNote;

  const ReceivedRating({
    required this.id,
    required this.from,
    this.fromRole,
    this.orderId,
    this.stars,
    this.noOpinion = false,
    this.comment,
    this.revealedAt,
    this.starsRemoved = false,
    this.commentRemoved = false,
    this.canAskReview = false,
    this.reviewState,
    this.reviewStateText,
    this.reviewNote,
  });

  static ReceivedRating? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = _int(json['rating_id']);
    if (id == null) return null;
    final review = json['review'];
    return ReceivedRating(
      id: id,
      orderId: _int(json['order_id']),
      from: _text(json['from']) ?? 'someone',
      fromRole: _text(json['from_role']),
      stars: _int(json['stars']),
      noOpinion: json['no_opinion'] == true,
      comment: _text(json['comment']),
      revealedAt: _when(json['revealed_at']),
      starsRemoved: json['stars_removed'] == true,
      commentRemoved: json['comment_removed'] == true,
      canAskReview: json['can_ask_review'] == true,
      reviewState: review is Map ? _text(review['state']) : null,
      reviewStateText: review is Map ? _text(review['state_text']) : null,
      reviewNote: review is Map ? _text(review['note']) : null,
    );
  }
}

/// My own Profile summary: `average` only from 3 Ratings.
class MyRatingSummary {
  final double? average;
  final int count;
  final int shownFrom;
  final List<RatingComment> comments;

  const MyRatingSummary({this.average, this.count = 0, this.shownFrom = 3, this.comments = const []});

  static MyRatingSummary fromJson(dynamic json) {
    if (json is! Map) return const MyRatingSummary();
    final rows = json['comments'];
    return MyRatingSummary(
      average: _double(json['average']),
      count: _int(json['count']) ?? 0,
      shownFrom: _int(json['shown_from']) ?? 3,
      comments: rows is List ? rows.map(RatingComment.tryParse).whereType<RatingComment>().toList() : const [],
    );
  }
}

class RatingsResult<T> {
  final bool success;
  final T? data;
  final String message;
  final int statusCode;

  const RatingsResult({required this.success, this.data, this.message = '', this.statusCode = 0});
}

class RatingsService {
  RatingsService._();

  static const Duration _timeout = Duration(seconds: 25);

  static Uri _url(String path) => Uri.parse('${ApiConstants.baseUrl}${AuthService.rolePrefix}/ratings/$path');

  static dynamic _decode(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  static Future<RatingsResult<T>> _send<T>(
    String method,
    String path,
    T Function(dynamic json) read, {
    Object? body,
    String fallback = 'Couldn\'t load your ratings. Please try again.',
  }) async {
    final http.Response r;
    try {
      r = await AuthService.sendAuthorized(() {
        final url = _url(path);
        final headers = AuthService.authenticatedHeaders;
        final encoded = body == null ? null : jsonEncode(body);
        final Future<http.Response> request = switch (method) {
          'PUT' => http.put(url, headers: headers, body: encoded),
          'POST' => http.post(url, headers: headers, body: encoded),
          _ => http.get(url, headers: headers),
        };
        return request.timeout(_timeout);
      });
    } catch (e) {
      debugPrint('$method ratings/$path failed: ${e.runtimeType}');
      return RatingsResult(success: false, message: ApiErrors.fromException(e));
    }
    if (r.statusCode >= 200 && r.statusCode < 300) {
      try {
        return RatingsResult(success: true, data: read(_decode(r.body)), statusCode: r.statusCode);
      } catch (e) {
        debugPrint('ratings/$path: unexpected answer ${e.runtimeType}');
        return RatingsResult(success: false, message: ApiErrors.unexpectedAnswer, statusCode: r.statusCode);
      }
    }
    return RatingsResult(success: false, message: ApiErrors.fromResponse(r, fallback), statusCode: r.statusCode);
  }

  static Future<RatingsResult<List<OrderToRate>>> due() =>
      _send('GET', 'due/', (j) => OrderToRate.listFrom(j is Map ? j['orders'] : null));

  static Future<RatingsResult<List<OrderToRate>>> toGive() => _send('GET', 'to-give/', OrderToRate.listFrom);

  static Future<RatingsResult<OrderToRate>> order(int orderId) =>
      _send('GET', 'orders/$orderId/', (j) => OrderToRate.tryParse(j)!);

  /// Stars 1 to 5 with an optional comment, or [noOpinion].
  static Future<RatingsResult<MyRating>> give(
    int orderId,
    String rated, {
    int? stars,
    String? comment,
    bool noOpinion = false,
  }) {
    final c = comment?.trim() ?? '';
    final body = noOpinion
        ? {'no_opinion': true}
        : {
            'stars': stars,
            if (c.isNotEmpty) 'comment': c,
          };
    return _send('PUT', 'orders/$orderId/$rated/', (j) => MyRating.tryParse(j)!,
        body: body, fallback: 'Couldn\'t save your rating. Please try again.');
  }

  static Future<RatingsResult<List<OrderToRate>>> skipOrder(int orderId) => _send(
        'POST',
        'due/orders/$orderId/skip/',
        (j) => OrderToRate.listFrom(j is Map && j['due'] is Map ? j['due']['orders'] : null),
        fallback: 'Couldn\'t skip this Order. Please try again.',
      );

  static Future<RatingsResult<List<OrderToRate>>> skipAll() => _send(
        'POST',
        'due/skip-all/',
        (j) => OrderToRate.listFrom(j is Map && j['due'] is Map ? j['due']['orders'] : null),
        fallback: 'Couldn\'t skip these Orders. Please try again.',
      );

  /// A plain list, or the `results` of a paginated answer.
  static List _rows(dynamic j) => j is List ? j : (j is Map && j['results'] is List ? j['results'] as List : const []);

  static Future<RatingsResult<List<ReceivedRating>>> received() =>
      _send('GET', 'received/', (j) => _rows(j).map(ReceivedRating.tryParse).whereType<ReceivedRating>().toList());

  static Future<RatingsResult<List<MyRating>>> given() =>
      _send('GET', 'given/', (j) => _rows(j).map(MyRating.tryParse).whereType<MyRating>().toList());

  static Future<RatingsResult<MyRatingSummary>> summary() => _send('GET', 'summary/', MyRatingSummary.fromJson);

  static Future<RatingsResult<MyRating>> rewriteComment(int ratingId, String comment) => _send(
        'PUT',
        'given/$ratingId/comment/',
        (j) => MyRating.tryParse(j)!,
        body: {'comment': comment.trim()},
        fallback: 'Couldn\'t save your comment. Please try again.',
      );

  static Future<RatingsResult<ReceivedRating>> askReview(int ratingId, String reason) => _send(
        'POST',
        'received/$ratingId/review/',
        (j) => ReceivedRating.tryParse(j)!,
        body: {'reason': reason.trim()},
        fallback: 'Couldn\'t send your request. Please try again.',
      );
}

/// Ratings Due: from day 3 after an Order completes, the server holds up new
/// business (`403 ratings_pending`) until the person rates or skips.
///
/// * [check] asks the server (app open, sign-in, back from the background).
/// * [blocked] is called by the HTTP client when an answer is
///   `403 {"code": "ratings_pending", "orders": [...]}`.
/// Either one puts the Orders in [show]; the app root opens the rating
/// screen from it.
class RatingsDue {
  RatingsDue._();

  /// The Orders to show on the rating screen, or null when nothing to show.
  static final ValueNotifier<List<OrderToRate>?> show = ValueNotifier<List<OrderToRate>?>(null);

  /// Order ids the person closed with "Later": not shown again at launch
  /// until a new Order becomes due. (The 403 answers still show them.)
  static final Set<int> _later = {};
  static DateTime? _lastCheck;
  static bool _checking = false;

  /// Asks the server for Ratings Due. [force] skips the 10-minute wait.
  static Future<void> check({bool force = false}) async {
    if (!AuthService.isAuthenticated || _checking) return;
    final now = DateTime.now();
    if (!force && _lastCheck != null && now.difference(_lastCheck!) < const Duration(minutes: 10)) return;
    _checking = true;
    _lastCheck = now;
    try {
      final result = await RatingsService.due();
      final orders = result.data;
      if (!result.success || orders == null || orders.isEmpty) return;
      final isNew = orders.any((o) => !_later.contains(o.orderId));
      if (isNew) show.value = orders;
    } finally {
      _checking = false;
    }
  }

  /// A `403 ratings_pending` answer: show its Orders now.
  static void blocked(String body) {
    try {
      final json = jsonDecode(body);
      if (json is! Map || json['code'] != 'ratings_pending') return;
      final orders = OrderToRate.listFrom(json['orders']);
      show.value = orders.isEmpty ? null : orders;
      if (orders.isEmpty) unawaited(check(force: true));
    } catch (_) {}
  }

  /// "Later": remember these Orders for this session.
  static void later(Iterable<int> orderIds) => _later.addAll(orderIds);

  /// True when [body] is the server's `ratings_pending` answer.
  static bool isRatingsPending(String body) {
    try {
      final json = jsonDecode(body);
      return json is Map && json['code'] == 'ratings_pending';
    } catch (_) {
      return false;
    }
  }

  /// Sign-out: forget everything.
  static void reset() {
    _later.clear();
    _lastCheck = null;
    show.value = null;
  }
}
