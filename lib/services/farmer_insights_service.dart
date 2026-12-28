import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'api_constants.dart';
import 'api_errors.dart';
import 'auth_service.dart';
import 'listing_management_service.dart' show ListingCalendar;

// Farmer routes from the API guide that work on their own:
//
//   GET  /api/farmers/analytics/?from=&to=     sales figures (v3 Orders)
//   GET  /api/farmers/crop-types/proposals/    crop types I proposed
//   POST /api/farmers/crop-types/proposals/    propose a new crop type

/// Figures of a period, a crop or a month (capstone tickets 04 and 26).
/// `kgSold` and `revenue` count on the day each Order was completed; the
/// order counts and `estimatedRevenue` on the day it was proposed.
class SalesFigures {
  final int orders;
  final double kgSold;
  final double revenue;
  final double estimatedRevenue;
  final Map<String, int> ordersByStatus;
  final int preorders;

  const SalesFigures({
    this.orders = 0,
    this.kgSold = 0,
    this.revenue = 0,
    this.estimatedRevenue = 0,
    this.ordersByStatus = const {},
    this.preorders = 0,
  });

  int get completed => ordersByStatus['completed'] ?? 0;

  static double _num(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);

  static SalesFigures fromJson(dynamic json) {
    if (json is! Map) return const SalesFigures();
    final byStatus = <String, int>{};
    final s = json['orders_by_status'];
    if (s is Map) s.forEach((k, v) => byStatus['$k'] = _num(v).toInt());
    final pre = json['preorders'];
    return SalesFigures(
      orders: _num(json['orders']).toInt(),
      kgSold: _num(json['kg_sold']),
      revenue: _num(json['revenue']),
      estimatedRevenue: _num(json['estimated_revenue']),
      ordersByStatus: byStatus,
      preorders: pre is Map ? _num(pre['orders']).toInt() : 0,
    );
  }
}

class CropSales {
  final String cropName;
  final String? farmName;
  final int activeListings;
  final SalesFigures figures;

  const CropSales({required this.cropName, this.farmName, this.activeListings = 0, this.figures = const SalesFigures()});
}

class MonthSales {
  /// `2026-10`.
  final String month;
  final SalesFigures figures;

  const MonthSales({required this.month, this.figures = const SalesFigures()});
}

class FarmerAnalytics {
  final DateTime? from;
  final DateTime? to;
  final int activeListings;
  final SalesFigures totals;
  final List<CropSales> byCrop;
  final List<MonthSales> byMonth;

  const FarmerAnalytics({
    this.from,
    this.to,
    this.activeListings = 0,
    this.totals = const SalesFigures(),
    this.byCrop = const [],
    this.byMonth = const [],
  });

  static FarmerAnalytics fromJson(dynamic json) {
    if (json is! Map) return const FarmerAnalytics();
    DateTime? day(dynamic v) => v is String ? DateTime.tryParse(v) : null;
    final crops = json['by_crop'];
    final months = json['by_month'];
    return FarmerAnalytics(
      from: day(json['from']),
      to: day(json['to']),
      activeListings: SalesFigures._num(json['active_listings']).toInt(),
      totals: SalesFigures.fromJson(json['totals']),
      byCrop: [
        if (crops is List)
          for (final c in crops)
            if (c is Map)
              CropSales(
                cropName: c['crop_name'] is String ? c['crop_name'] as String : 'produce',
                farmName: c['farm_name'] is String ? c['farm_name'] as String : null,
                activeListings: SalesFigures._num(c['active_listings']).toInt(),
                figures: SalesFigures.fromJson(c),
              ),
      ],
      byMonth: [
        if (months is List)
          for (final m in months)
            if (m is Map && m['month'] is String) MonthSales(month: m['month'] as String, figures: SalesFigures.fromJson(m)),
      ],
    );
  }
}

/// A crop type this Farmer proposed (capstone ticket 43).
class CropTypeProposal {
  final int cropTypeId;
  final String cropName;
  final String proposedName;
  final String? categoryName;

  /// `waiting`, `approved`, `rejected` or `matched`.
  final String status;
  final String? rejectionReason;
  final String? matchedTo;

  const CropTypeProposal({
    required this.cropTypeId,
    required this.cropName,
    required this.proposedName,
    required this.status,
    this.categoryName,
    this.rejectionReason,
    this.matchedTo,
  });

  static CropTypeProposal? tryParse(dynamic json) {
    if (json is! Map) return null;
    final id = json['crop_type_id'];
    if (id is! int) return null;
    String? text(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    final matched = json['matched_to'];
    return CropTypeProposal(
      cropTypeId: id,
      cropName: text(json['crop_name']) ?? '',
      proposedName: text(json['proposed_name']) ?? text(json['crop_name']) ?? '',
      categoryName: text(json['category_name']),
      status: text(json['status']) ?? 'waiting',
      rejectionReason: text(json['rejection_reason']),
      matchedTo: matched is Map ? text(matched['crop_name']) : null,
    );
  }
}

/// The answer to a proposal: sent ([proposal]), or the name already means
/// a crop type ([existingName], use it instead), or refused ([error]).
typedef ProposalOutcome = ({CropTypeProposal? proposal, String? existingName, String? error});

class FarmerInsightsService {
  FarmerInsightsService._();

  static const Duration _timeout = Duration(seconds: 30);
  static Uri _url(String path) => Uri.parse('${ApiConstants.baseUrl}/api/farmers/$path');

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Figures from [from] to [to] (both included, at most 366 days). Left
  /// out, the last 90 days.
  static Future<({FarmerAnalytics? data, String? error})> analytics({DateTime? from, DateTime? to}) async {
    final query = [if (from != null) 'from=${_day(from)}', if (to != null) 'to=${_day(to)}'].join('&');
    final url = _url('analytics/${query.isEmpty ? '' : '?$query'}');
    try {
      final r = await AuthService.sendAuthorized(
        () => http.get(url, headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
      if (r.statusCode == 200) return (data: FarmerAnalytics.fromJson(jsonDecode(utf8.decode(r.bodyBytes))), error: null);
      return (data: null, error: ApiErrors.fromResponse(r, 'Couldn\'t load your sales.'));
    } catch (e) {
      debugPrint('GET analytics failed: ${e.runtimeType}');
      return (data: null, error: ApiErrors.fromException(e));
    }
  }

  static Future<({List<CropTypeProposal> data, String? error})> proposals() async {
    try {
      final r = await AuthService.sendAuthorized(
        () => http.get(_url('crop-types/proposals/'), headers: AuthService.authenticatedHeaders).timeout(_timeout),
      );
      if (r.statusCode == 200) {
        final rows = jsonDecode(utf8.decode(r.bodyBytes));
        return (
          data: rows is List ? rows.map(CropTypeProposal.tryParse).whereType<CropTypeProposal>().toList() : <CropTypeProposal>[],
          error: null,
        );
      }
      return (data: <CropTypeProposal>[], error: ApiErrors.fromResponse(r, 'Couldn\'t load your proposals.'));
    } catch (e) {
      return (data: <CropTypeProposal>[], error: ApiErrors.fromException(e));
    }
  }

  /// Proposes [name] in the Produce Category [category] (its key). Staff
  /// approve, reject or match it; it can't be listed until approved.
  static Future<ProposalOutcome> propose(String name, String category) async {
    try {
      final r = await AuthService.sendAuthorized(
        () => http
            .post(
              _url('crop-types/proposals/'),
              headers: AuthService.authenticatedHeaders,
              body: jsonEncode({'crop_name': name.trim(), 'category': category}),
            )
            .timeout(_timeout),
      );
      final decoded = (() {
        try {
          return jsonDecode(utf8.decode(r.bodyBytes));
        } catch (_) {
          return null;
        }
      })();
      if (r.statusCode == 201) return (proposal: CropTypeProposal.tryParse(decoded), existingName: null, error: null);
      // 409: the name already means a crop type: offer that one.
      if (r.statusCode == 409 && decoded is Map && decoded['crop_type'] is Map) {
        final existing = (decoded['crop_type'] as Map)['crop_name'];
        return (
          proposal: null,
          existingName: existing is String ? existing : null,
          error: decoded['detail'] is String ? decoded['detail'] as String : null,
        );
      }
      return (proposal: null, existingName: null, error: ApiErrors.fromResponse(r, 'Couldn\'t send your proposal.'));
    } catch (e) {
      return (proposal: null, existingName: null, error: ApiErrors.fromException(e));
    }
  }
}

/// One season of a crop type's Regional Crop Calendar (capstone ticket 08).
class RegionalSeason {
  final String? area;

  /// Ready-made sentences from the server.
  final String? summary;
  final String? availability;
  final String? source;

  const RegionalSeason({this.area, this.summary, this.availability, this.source});
}

class RegionalCalendar {
  final String disclaimer;
  final List<RegionalSeason> seasons;

  const RegionalCalendar({required this.disclaimer, this.seasons = const []});

  static RegionalCalendar fromJson(dynamic json) {
    if (json is! Map) return const RegionalCalendar(disclaimer: '');
    String? text(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    final rows = json['seasons'];
    return RegionalCalendar(
      disclaimer: text(json['disclaimer']) ?? 'Typical seasons in Central Luzon, for planning only: not a guarantee of yield.',
      seasons: [
        if (rows is List)
          for (final r in rows)
            if (r is Map)
              RegionalSeason(
                area: text(r['area']),
                summary: text(r['summary']),
                availability: text(r['availability']),
                source: text(r['source']),
              ),
      ],
    );
  }
}

/// A Crop of the Farmer (`GET/POST crops/`), listed or not.
class FarmerCrop {
  final int cropId;
  final int? farmId;
  final int? cropTypeId;
  final String cropName;
  final String? batchNumber;

  const FarmerCrop({required this.cropId, required this.cropName, this.farmId, this.cropTypeId, this.batchNumber});

  static FarmerCrop? tryParse(dynamic json) {
    if (json is! Map || json['crop_id'] is! int) return null;
    return FarmerCrop(
      cropId: json['crop_id'] as int,
      farmId: json['farm_id'] is int ? json['farm_id'] as int : null,
      cropTypeId: json['crop_type_id'] is int ? json['crop_type_id'] as int : null,
      cropName: json['crop_name'] is String ? json['crop_name'] as String : 'Crop',
      batchNumber: json['batch_number'] is String ? json['batch_number'] as String : null,
    );
  }
}

/// More farmer routes: phone change, Crops not listed yet, calendars.
class FarmerAccountService {
  FarmerAccountService._();

  static const Duration _timeout = Duration(seconds: 30);
  static Uri _url(String path) => Uri.parse('${ApiConstants.baseUrl}/api/farmers/$path');

  static Future<({dynamic data, int code, String? error})> _send(String method, String path, String failed, [Object? body]) async {
    try {
      final r = await AuthService.sendAuthorized(() {
        final headers = AuthService.authenticatedHeaders;
        final encoded = body == null ? null : jsonEncode(body);
        final Future<http.Response> request = switch (method) {
          'POST' => http.post(_url(path), headers: headers, body: encoded),
          'PATCH' => http.patch(_url(path), headers: headers, body: encoded),
          _ => http.get(_url(path), headers: headers),
        };
        return request.timeout(_timeout);
      });
      dynamic decoded;
      try {
        decoded = jsonDecode(utf8.decode(r.bodyBytes));
      } catch (_) {}
      if (r.statusCode >= 200 && r.statusCode < 300) return (data: decoded, code: r.statusCode, error: null);
      return (data: decoded, code: r.statusCode, error: ApiErrors.fromResponse(r, failed));
    } catch (e) {
      debugPrint('$method $path failed: ${e.runtimeType}');
      return (data: null, code: 0, error: ApiErrors.fromException(e));
    }
  }

  /// `POST v2/me/phone/`: the account goes back to Staff verification and
  /// can't sign in until Staff verify it again.
  static Future<String?> changePhone({required String currentPassword, required String phone}) async {
    final r = await _send('POST', 'v2/me/phone/', 'Couldn\'t change your phone number.', {
      'current_password': currentPassword,
      'phone_number': phone,
    });
    return r.error;
  }

  /// The crop type's typical seasons in Central Luzon (planning only).
  static Future<RegionalCalendar?> regionalCalendar(int cropTypeId) async {
    final r = await _send('GET', 'crop-types/$cropTypeId/calendar/', 'Couldn\'t load the regional calendar.');
    return r.error == null ? RegionalCalendar.fromJson(r.data) : null;
  }

  static Future<({List<FarmerCrop> crops, String? error})> crops() async {
    final r = await _send('GET', 'crops/', 'Couldn\'t load your crops.');
    final rows = r.data is List ? r.data as List : (r.data is Map && r.data['results'] is List ? r.data['results'] as List : const []);
    return (crops: rows.map(FarmerCrop.tryParse).whereType<FarmerCrop>().toList(), error: r.error);
  }

  /// Adds a Crop to a Farm without listing it, e.g. of a crop type still
  /// waiting for Staff (capstone ticket 43).
  static Future<({FarmerCrop? crop, String? error})> addCrop({required int farmId, required int cropTypeId, String batchNumber = ''}) async {
    final r = await _send('POST', 'crops/', 'Couldn\'t add the crop.', {
      'farm_id': farmId,
      'crop_type_id': cropTypeId,
      if (batchNumber.trim().isNotEmpty) 'batch_number': batchNumber.trim(),
    });
    return (crop: FarmerCrop.tryParse(r.data), error: r.error);
  }

  /// A Crop's own calendar (`crops/{id}/calendar/`), the one a new
  /// Listing of it starts from. Every field null when it has none.
  static Future<({ListingCalendar? calendar, String? error})> cropCalendar(int cropId) async {
    final r = await _send('GET', 'crops/$cropId/calendar/', 'Couldn\'t load the crop calendar.');
    return (
      calendar: r.data is Map ? ListingCalendar.fromJson(Map<String, dynamic>.from(r.data as Map)) : null,
      error: r.error,
    );
  }

  /// Updates the Crop's own calendar (created at the Farm's address when it
  /// has none). The server may copy it, so `calendar_id` can change.
  static Future<String?> updateCropCalendar(int cropId, Map<String, Object?> fields) async {
    final r = await _send('PATCH', 'crops/$cropId/calendar/', 'Couldn\'t save the crop calendar.', fields);
    return r.error;
  }

  /// Changes the crop type of a Crop never listed (e.g. away from a
  /// proposal Staff rejected).
  static Future<String?> changeCropType(int cropId, int cropTypeId) async {
    final r = await _send('PATCH', 'crops/$cropId/', 'Couldn\'t change the crop type.', {'crop_type_id': cropTypeId});
    return r.error;
  }
}
