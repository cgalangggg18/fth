import 'dart:async';
import 'crop_service.dart' show ReferencePrice;
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'api_errors.dart';
import 'auth_service.dart';

// Farmer-side management of one listing: crop calendar, pricing and expenses.
// Formats verified against the live backend (2026-12-14):
//   GET/PATCH  /api/farmers/listings/<id>/calendar/
//   GET/PATCH  /api/farmers/listings/<id>/pricing/
//   GET/POST   /api/farmers/listings/<id>/expenses/
//   PATCH/DELETE /api/farmers/listings/<id>/expenses/<expense_id>/
// Dates are "YYYY-MM-DD"; money and kg come back as strings or numbers.

double? _num(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

int? _int(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  return int.tryParse(v.toString());
}

DateTime? _date(dynamic v) => v == null ? null : DateTime.tryParse(v.toString());

/// "YYYY-MM-DD", the only date format the backend accepts.
String apiDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Outcome of a write call. [message] is safe to show to the farmer.
class ListingOpResult<T> {
  final bool success;
  final String message;
  final T? data;

  /// True when the server never answered in time. For a request that adds
  /// something, it may have been saved anyway: check before sending it again.
  final bool timedOut;

  const ListingOpResult({required this.success, required this.message, this.data, this.timedOut = false});
}

class ListingCalendar {
  final int? calendarId;
  final DateTime? landPreparationStart;
  final DateTime? landPreparationEnd;
  final DateTime? plantingStart;
  final DateTime? plantingEnd;
  final DateTime? harvestingStart;
  final DateTime? harvestingEnd;
  final int? packingDurationDays;
  final double? expectedQuantityKg;
  final double? actualHarvestedKg;
  final int? preorderLeadTimeDays;
  final DateTime? deliveryDate;

  const ListingCalendar({
    this.calendarId,
    this.landPreparationStart,
    this.landPreparationEnd,
    this.plantingStart,
    this.plantingEnd,
    this.harvestingStart,
    this.harvestingEnd,
    this.packingDurationDays,
    this.expectedQuantityKg,
    this.actualHarvestedKg,
    this.preorderLeadTimeDays,
    this.deliveryDate,
  });

  /// The server's rule: a Crop with no stock takes Preorders when its
  /// calendar has an expected harvest above 0 and both harvesting dates.
  bool get setsUpPreorders =>
      (expectedQuantityKg ?? 0) > 0 && harvestingStart != null && harvestingEnd != null;

  /// Buyers may pre-order at most 80% of the expected harvest (before
  /// subtracting Preorders already accepted). Null when no Preorders.
  double? get preorderLimitKg => setsUpPreorders ? expectedQuantityKg! * 0.8 : null;

  factory ListingCalendar.fromJson(Map<String, dynamic> j) => ListingCalendar(
        calendarId: _int(j['calendar_id']),
        landPreparationStart: _date(j['land_preparation_start']),
        landPreparationEnd: _date(j['land_preparation_end']),
        plantingStart: _date(j['planting_start']),
        plantingEnd: _date(j['planting_end']),
        harvestingStart: _date(j['harvesting_start']),
        harvestingEnd: _date(j['harvesting_end']),
        packingDurationDays: _int(j['packing_duration_days']),
        expectedQuantityKg: _num(j['expected_quantity_kg']),
        actualHarvestedKg: _num(j['actual_harvested_kg']),
        preorderLeadTimeDays: _int(j['preorder_lead_time_days']),
        deliveryDate: _date(j['delivery_date']),
      );

  /// True when [other] has the same dates and amounts.
  bool sameAs(ListingCalendar? other) =>
      other != null &&
      calendarId == other.calendarId &&
      landPreparationStart == other.landPreparationStart &&
      landPreparationEnd == other.landPreparationEnd &&
      plantingStart == other.plantingStart &&
      plantingEnd == other.plantingEnd &&
      harvestingStart == other.harvestingStart &&
      harvestingEnd == other.harvestingEnd &&
      packingDurationDays == other.packingDurationDays &&
      expectedQuantityKg == other.expectedQuantityKg &&
      actualHarvestedKg == other.actualHarvestedKg &&
      preorderLeadTimeDays == other.preorderLeadTimeDays &&
      deliveryDate == other.deliveryDate;

  /// True when nothing has been filled in yet.
  bool get isEmpty =>
      plantingStart == null && harvestingStart == null && harvestingEnd == null && expectedQuantityKg == null;
}

class ListingPricing {
  final double markupPerKg;
  final double? totalExpenses;
  final double? expectedQuantityKg;
  final double? suggestedPricePerKg;

  /// Why there is no suggestion, e.g. "no_expenses" or "missing_quantity".
  final String? unavailableReason;

  /// Staff's latest Reference Price for the crop type (a reference, not a
  /// set price; capstone ticket 03), or null.
  final ReferencePrice? referencePrice;

  const ListingPricing({
    required this.markupPerKg,
    this.totalExpenses,
    this.expectedQuantityKg,
    this.suggestedPricePerKg,
    this.unavailableReason,
    this.referencePrice,
  });

  factory ListingPricing.fromJson(Map<String, dynamic> j) => ListingPricing(
        markupPerKg: _num(j['markup_per_kg']) ?? 0,
        totalExpenses: _num(j['total_expenses']),
        expectedQuantityKg: _num(j['expected_quantity_kg']),
        suggestedPricePerKg: _num(j['suggested_price_per_kg']),
        unavailableReason: j['unavailable_reason']?.toString(),
        referencePrice: ReferencePrice.tryParse(j['reference_price']),
      );

  /// Plain-language reason the suggested price is missing, or null.
  String? get unavailableExplanation {
    switch (unavailableReason) {
      case null:
        return null;
      case 'no_expenses':
        return 'Add your expenses for this crop to get a suggested price.';
      case 'missing_quantity':
        return 'Set the expected harvest (kg) in the crop calendar to get a suggested price.';
      default:
        return 'A suggested price is not available yet ($unavailableReason).';
    }
  }
}

class ListingExpense {
  final int id;
  final String tag;
  final double amount;
  final DateTime? expenseDate;

  const ListingExpense({required this.id, required this.tag, required this.amount, this.expenseDate});

  factory ListingExpense.fromJson(Map<String, dynamic> j) => ListingExpense(
        id: _int(j['expense_id'] ?? j['id']) ?? 0,
        tag: j['tag']?.toString() ?? '',
        amount: _num(j['amount']) ?? 0,
        expenseDate: _date(j['expense_date']),
      );
}

class ListingManagementService {
  ListingManagementService._();
  static final ListingManagementService instance = ListingManagementService._();
  factory ListingManagementService() => instance;

  static const Duration _timeout = Duration(seconds: 20);

  /// Longer wait for requests that add something: the free server needs up
  /// to a minute to wake, and giving up early invites a duplicate.
  static const Duration _createTimeout = Duration(seconds: 45);

  Uri _uri(String listingId, String suffix) =>
      Uri.parse('${ApiConstants.baseUrl}${ApiConstants.listingsEndpoint}$listingId/$suffix');

  /// The server's error text (detail / message / first field error), or [fallback].
  /// Same as [ApiErrors.fromResponse]; kept so older callers still work.
  static String errorFrom(http.Response r, String fallback) => ApiErrors.fromResponse(r, fallback);

  Future<ListingOpResult<T>> _run<T>(
    Future<http.Response> Function() send,
    T Function(dynamic decoded) parse,
    String failMessage, {
    String okMessage = 'Saved.',
    Duration timeout = _timeout,
  }) async {
    try {
      final r = await AuthService.sendAuthorized(send).timeout(timeout);
      if (r.statusCode >= 200 && r.statusCode < 300) {
        final decoded = r.body.isEmpty ? null : jsonDecode(r.body);
        return ListingOpResult(success: true, message: okMessage, data: parse(decoded));
      }
      return ListingOpResult(success: false, message: ApiErrors.fromResponse(r, failMessage));
    } on TimeoutException {
      return ListingOpResult(
        success: false,
        message: '$failMessage The server took too long to answer.',
        timedOut: true,
      );
    } catch (e) {
      debugPrint('ListingManagementService error: $e');
      if (e is FormatException || e is TypeError) {
        return ListingOpResult(success: false, message: '$failMessage ${ApiErrors.unexpectedAnswer}');
      }
      return ListingOpResult(success: false, message: '$failMessage Check your internet connection.');
    }
  }

  // --- Calendar ---------------------------------------------------------

  Future<ListingOpResult<ListingCalendar>> fetchCalendar(String listingId) => _run(
        () => http.get(_uri(listingId, 'calendar/'), headers: AuthService.authenticatedHeaders),
        (d) => ListingCalendar.fromJson(Map<String, dynamic>.from(d as Map)),
        'Couldn\'t load the crop calendar.',
        okMessage: '',
      );

  /// PATCH only the given keys. Use [apiDate] for dates and null to clear.
  /// Keys: land_preparation_start/_end, planting_start/_end,
  /// harvesting_start/_end, packing_duration_days, expected_quantity_kg,
  /// actual_harvested_kg, preorder_lead_time_days, delivery_date.
  Future<ListingOpResult<ListingCalendar>> updateCalendar(String listingId, Map<String, dynamic> changes) => _run(
        () => http.patch(
          _uri(listingId, 'calendar/'),
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode(changes),
        ),
        (d) => d is Map ? ListingCalendar.fromJson(Map<String, dynamic>.from(d)) : const ListingCalendar(),
        'Couldn\'t save the crop calendar.',
        okMessage: 'Crop calendar saved.',
      );

  // --- Pricing ----------------------------------------------------------

  Future<ListingOpResult<ListingPricing>> fetchPricing(String listingId) => _run(
        () => http.get(_uri(listingId, 'pricing/'), headers: AuthService.authenticatedHeaders),
        (d) => ListingPricing.fromJson(Map<String, dynamic>.from(d as Map)),
        'Couldn\'t load pricing.',
        okMessage: '',
      );

  Future<ListingOpResult<ListingPricing>> updateMarkup(String listingId, double markupPerKg) => _run(
        () => http.patch(
          _uri(listingId, 'pricing/'),
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode({'markup_per_kg': markupPerKg.toStringAsFixed(2)}),
        ),
        (d) => d is Map ? ListingPricing.fromJson(Map<String, dynamic>.from(d)) : ListingPricing(markupPerKg: markupPerKg),
        'Couldn\'t save your profit per kg.',
        okMessage: 'Profit per kg saved.',
      );

  // --- Expenses ---------------------------------------------------------

  Future<ListingOpResult<List<ListingExpense>>> fetchExpenses(String listingId) => _run(
        () => http.get(_uri(listingId, 'expenses/'), headers: AuthService.authenticatedHeaders),
        (d) {
          final list = d is List ? d : (d is Map ? (d['results'] ?? const []) : const []) as List;
          return list.whereType<Map>().map((e) => ListingExpense.fromJson(Map<String, dynamic>.from(e))).toList();
        },
        'Couldn\'t load expenses.',
        okMessage: '',
      );

  /// Adds one expense. If the server doesn't answer in time, the expenses
  /// are reloaded to see whether it was saved anyway, so the farmer is not
  /// asked to send it a second time (which would double it).
  ///
  /// [idsBefore] are the expense ids already on the listing (null when the
  /// list was never loaded; a timeout then can't be checked).
  Future<ListingOpResult<ListingExpense>> addExpense(
    String listingId, {
    required String tag,
    required double amount,
    DateTime? date,
    Set<int>? idsBefore,
  }) async {
    final result = await _run(
      () => http.post(
        _uri(listingId, 'expenses/'),
        headers: AuthService.authenticatedHeaders,
        body: jsonEncode({
          'tag': tag.trim(),
          'amount': amount.toStringAsFixed(2),
          if (date != null) 'expense_date': apiDate(date),
        }),
      ),
      (d) => ListingExpense.fromJson(Map<String, dynamic>.from(d as Map)),
      'Couldn\'t add the expense.',
      okMessage: 'Expense added.',
      timeout: _createTimeout,
    );
    if (!result.timedOut) return result;

    const notSure = ListingOpResult<ListingExpense>(
      success: false,
      message: ApiErrors.maybeNotSaved,
      timedOut: true,
    );
    if (idsBefore == null) return notSure;
    final reloaded = await fetchExpenses(listingId);
    final expenses = reloaded.data;
    if (!reloaded.success || expenses == null) return notSure;
    for (final e in expenses) {
      if (idsBefore.contains(e.id)) continue;
      final sameDate = date == null || (e.expenseDate != null && apiDate(e.expenseDate!) == apiDate(date));
      if (e.tag.trim() == tag.trim() && (e.amount - amount).abs() < 0.005 && sameDate) {
        return ListingOpResult(success: true, message: 'Expense added.', data: e);
      }
    }
    return notSure;
  }

  Future<ListingOpResult<ListingExpense>> updateExpense(
    String listingId,
    int expenseId, {
    String? tag,
    double? amount,
    DateTime? date,
  }) =>
      _run(
        () => http.patch(
          _uri(listingId, 'expenses/$expenseId/'),
          headers: AuthService.authenticatedHeaders,
          body: jsonEncode({
            if (tag != null) 'tag': tag.trim(),
            if (amount != null) 'amount': amount.toStringAsFixed(2),
            if (date != null) 'expense_date': apiDate(date),
          }),
        ),
        (d) => ListingExpense.fromJson(Map<String, dynamic>.from(d as Map)),
        'Couldn\'t update the expense.',
        okMessage: 'Expense updated.',
      );

  // --- Remove listing ---------------------------------------------------

  /// DELETE /api/farmers/listings/{id}/: takes the listing off sale for good.
  /// It leaves the farmer's list and the buyer marketplace; orders already
  /// placed and past sales are kept.
  Future<ListingOpResult<void>> deleteListing(String listingId) async {
    final result = await _run<void>(
      () => http.delete(_uri(listingId, ''), headers: AuthService.authenticatedHeaders),
      (_) {},
      'Couldn\'t remove the listing.',
      okMessage: 'Listing removed.',
    );
    // 404: it was already removed (for example on another phone).
    if (!result.success && result.message.contains('No MarketplaceListing matches')) {
      return const ListingOpResult(success: true, message: 'Listing removed.');
    }
    return result;
  }

  Future<ListingOpResult<void>> deleteExpense(String listingId, int expenseId) => _run(
        () => http.delete(_uri(listingId, 'expenses/$expenseId/'), headers: AuthService.authenticatedHeaders),
        (_) {},
        'Couldn\'t delete the expense.',
        okMessage: 'Expense deleted.',
      );

  // --- Crop photo -------------------------------------------------------
  // Uploading a new photo is FarmerService.uploadCropPhoto (slot, upload,
  // then PUT /api/farmers/v2/crops/{crop_id}/photo/).

  /// DELETE /api/farmers/v2/crops/{crop_id}/photo/ removes the crop's main
  /// photo (buyers then see the crop icon instead).
  Future<ListingOpResult<void>> deleteCropPhoto(String cropId) => _run(
        () => http.delete(
          Uri.parse('${ApiConstants.baseUrl}/api/farmers/v2/crops/$cropId/photo/'),
          headers: AuthService.authenticatedHeaders,
        ),
        (_) {},
        'Couldn\'t remove the photo.',
        okMessage: 'Photo removed.',
      );
}
