import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/farmer_listing_model.dart';
import '../models/farmer_order_model.dart';
import '../models/notification_model.dart';
import 'api_constants.dart';
import 'auth_service.dart';
import 'listing_management_service.dart';

/// Where a listing is in its harvest, worked out from its crop calendar.
enum HarvestPhase {
  /// Today is between harvesting_start and harvesting_end.
  now,

  /// harvesting_start has passed recently and no end date is set.
  started,

  /// harvesting_start is ahead.
  upcoming,

  /// Only harvesting_end is set and it is ahead.
  endsBy,
}

class HarvestTiming {
  final HarvestPhase phase;
  final DateTime? start;
  final DateTime? end;

  /// Whole days until the start (or the end for [HarvestPhase.endsBy]);
  /// 0 for phases already under way.
  final int days;

  const HarvestTiming({required this.phase, required this.days, this.start, this.end});

  static final DateFormat _day = DateFormat('MMM d');

  /// Short label, e.g. "Harvesting now", "Starts today", "In 5 days".
  String get label {
    switch (phase) {
      case HarvestPhase.now:
        return 'Harvesting now';
      case HarvestPhase.started:
        return 'Harvest started';
      case HarvestPhase.upcoming:
      case HarvestPhase.endsBy:
        if (days == 0) return phase == HarvestPhase.upcoming ? 'Starts today' : 'Ends today';
        return days == 1 ? 'In 1 day' : 'In $days days';
    }
  }

  /// The date line under [label], from the calendar's real dates.
  String get dateLine {
    switch (phase) {
      case HarvestPhase.now:
        return 'Until ${_day.format(end!)}';
      case HarvestPhase.started:
        return 'Since ${_day.format(start!)}';
      case HarvestPhase.upcoming:
        return end != null ? '${_day.format(start!)} – ${_day.format(end!)}' : 'From ${_day.format(start!)}';
      case HarvestPhase.endsBy:
        return 'By ${_day.format(end!)}';
    }
  }

  /// Lower sorts first: harvests under way, then the soonest.
  int get sortKey => phase == HarvestPhase.now || phase == HarvestPhase.started ? -1 : days;
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Whole days from [from] to [to] (date parts only, DST safe).
int _daysBetween(DateTime from, DateTime to) => (_dateOnly(to).difference(_dateOnly(from)).inHours / 24).round();

/// The harvest timing of [calendar] when it falls within [horizonDays] from
/// today or is under way; null when there are no harvest dates or they are
/// further away / long past. Only the calendar's own dates are used.
HarvestTiming? harvestTimingOf(ListingCalendar calendar, {int horizonDays = 60, DateTime? now}) {
  final today = _dateOnly(now ?? DateTime.now());
  final start = calendar.harvestingStart == null ? null : _dateOnly(calendar.harvestingStart!);
  final end = calendar.harvestingEnd == null ? null : _dateOnly(calendar.harvestingEnd!);
  if (start == null && end == null) return null;

  if (start != null) {
    final untilStart = _daysBetween(today, start);
    if (untilStart <= 0) {
      if (end != null) {
        return _daysBetween(today, end) >= 0
            ? HarvestTiming(phase: HarvestPhase.now, days: 0, start: start, end: end)
            : null;
      }
      // Start passed and no end date: only call it current for two weeks.
      return untilStart >= -14 ? HarvestTiming(phase: HarvestPhase.started, days: 0, start: start) : null;
    }
    return untilStart <= horizonDays
        ? HarvestTiming(phase: HarvestPhase.upcoming, days: untilStart, start: start, end: end)
        : null;
  }

  final untilEnd = _daysBetween(today, end!);
  return untilEnd >= 0 && untilEnd <= horizonDays
      ? HarvestTiming(phase: HarvestPhase.endsBy, days: untilEnd, end: end)
      : null;
}

/// Farmer alerts derived from real data.
///
/// There is no notifications route on the backend, so the dashboard pushes
/// the farmer's listings, orders and crop calendars in here (see the
/// `alertsFrom...` builders) and this service only keeps which alerts were
/// read, stored on the phone per farmer account. Nothing here is invented:
/// with no data there are no alerts.
class NotificationService extends ChangeNotifier {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  static NotificationService get instance => _instance;

  static const String sourceListings = 'listings';
  static const String sourceOrders = 'orders';
  static const String sourceHarvests = 'harvests';

  /// Visible listings with less than this many kg left get a low-stock alert.
  static const double lowStockThresholdKg = 50;

  /// Harvests starting within this many days get an alert.
  static const int harvestAlertDays = 7;

  /// Orders created within this many days get an alert.
  static const int orderAlertDays = 30;

  static const int _maxStoredReadIds = 500;

  final Map<String, List<NotificationModel>> _bySource = {};
  final Map<String, String> _sourceErrors = {};
  final List<String> _readIds = [];
  final Set<String> _readSet = {};
  String? _userId;
  bool _readLoaded = false;
  int _session = 0;

  /// Set by the dashboard so the notifications screen can refresh the data
  /// the alerts come from. Cleared on [reset].
  Future<void> Function()? refreshHandler;

  /// All alerts, unread first, then newest first.
  List<NotificationModel> get notifications {
    final all = <NotificationModel>[for (final list in _bySource.values) ...list];
    for (final n in all) {
      n.isRead = _readSet.contains(n.id);
    }
    all.sort((a, b) {
      if (a.isRead != b.isRead) return a.isRead ? 1 : -1;
      final at = a.createdAt;
      final bt = b.createdAt;
      if (at == null && bt == null) return 0;
      if (at == null) return -1; // current conditions (no date) first
      if (bt == null) return 1;
      return bt.compareTo(at);
    });
    return List.unmodifiable(all);
  }

  /// 0 until the stored read state is loaded, so the badge never flickers.
  int get unreadCount {
    if (!_readLoaded) return 0;
    var count = 0;
    for (final list in _bySource.values) {
      for (final n in list) {
        if (!_readSet.contains(n.id)) count++;
      }
    }
    return count;
  }

  /// True once at least one data source was pushed in.
  bool get hasData => _bySource.isNotEmpty;

  /// Why some sources could not be loaded (alerts may be missing).
  List<String> get sourceErrors => List.unmodifiable(_sourceErrors.values);

  static String _prefsKey(String userId) => 'farmer_alert_read_ids_v1_$userId';

  /// Loads the stored read state of [userId]. Call before pushing alerts.
  Future<void> attachUser(String? userId) async {
    if (_readLoaded && userId == _userId) return;
    final session = _session;
    _userId = userId;
    _readIds.clear();
    _readSet.clear();
    _readLoaded = false;
    if (userId != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (session != _session || userId != _userId) return;
        final stored = prefs.getStringList(_prefsKey(userId)) ?? const [];
        // Overwrite (not add) so overlapping calls can't duplicate entries.
        _readIds
          ..clear()
          ..addAll(stored);
        _readSet
          ..clear()
          ..addAll(stored);
      } catch (e) {
        debugPrint('Couldn\'t read stored alert state: $e');
      }
    }
    if (session != _session) return;
    _readLoaded = true;
    notifyListeners();
  }

  /// Replaces the alerts that came from [source]. With [forgetResolved],
  /// alerts that disappeared since the last push lose their read mark, so
  /// the same problem coming back later (e.g. sold out again) shows as new.
  void replaceAlerts(String source, List<NotificationModel> alerts, {bool forgetResolved = false}) {
    if (forgetResolved) {
      final newIds = alerts.map((a) => a.id).toSet();
      final resolved = (_bySource[source] ?? const <NotificationModel>[])
          .map((a) => a.id)
          .where((id) => !newIds.contains(id) && _readSet.contains(id))
          .toSet();
      if (resolved.isNotEmpty) {
        _readIds.removeWhere(resolved.contains);
        _readSet.removeAll(resolved);
        _saveRead();
      }
    }
    _bySource[source] = List.unmodifiable(alerts);
    _sourceErrors.remove(source);
    notifyListeners();
  }

  /// Records that [source] failed to load (null clears it). Existing alerts
  /// from that source are kept.
  void setSourceError(String source, String? error) {
    final changed = error == null ? _sourceErrors.remove(source) != null : _sourceErrors[source] != error;
    if (error != null) _sourceErrors[source] = error;
    if (changed) notifyListeners();
  }

  Future<void> markAsRead(String id) => _markRead([id]);

  Future<void> markAllAsRead() => _markRead([for (final list in _bySource.values) ...list.map((n) => n.id)]);

  Future<void> markReadWhere(bool Function(NotificationModel alert) test) => _markRead([
        for (final list in _bySource.values) ...list.where(test).map((n) => n.id),
      ]);

  Future<void> _markRead(Iterable<String> ids) async {
    var changed = false;
    for (final id in ids) {
      if (_readSet.add(id)) {
        _readIds.add(id);
        changed = true;
      }
    }
    if (!changed) return;
    notifyListeners();
    await _saveRead();
  }

  Future<void> _saveRead() async {
    final userId = _userId;
    if (userId == null) return; // unknown account: keep it in memory only
    if (_readIds.length > _maxStoredReadIds) {
      final drop = _readIds.sublist(0, _readIds.length - _maxStoredReadIds);
      _readIds.removeRange(0, drop.length);
      _readSet.removeAll(drop);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey(userId), List.of(_readIds));
    } catch (e) {
      debugPrint('Couldn\'t store alert state: $e');
    }
  }

  /// Forgets everything for the current account (call on logout). Stored
  /// read state stays on the phone for when the same farmer logs in again.
  void reset() {
    _session++;
    _bySource.clear();
    _sourceErrors.clear();
    _readIds.clear();
    _readSet.clear();
    _userId = null;
    _readLoaded = false;
    refreshHandler = null;
    notifyListeners();
  }

  // --- Builders: real data in, alerts out -----------------------------------

  static final NumberFormat _kg = NumberFormat.decimalPattern('en_PH');
  static final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);

  /// Sold-out listings and visible listings running low.
  static List<NotificationModel> alertsFromListings(List<FarmerListingModel> listings) {
    final alerts = <NotificationModel>[];
    for (final l in listings) {
      if (l.listingId.isEmpty) continue;
      if (l.isSoldOut) {
        alerts.add(NotificationModel(
          id: '${AlertType.soldOut}:${l.listingId}',
          type: AlertType.soldOut,
          title: 'Sold out: ${l.title}',
          message: 'Buyers can\'t order it until you add stock.',
          listingId: l.listingId,
        ));
      } else if (l.isActive && l.availableStockKg < lowStockThresholdKg) {
        alerts.add(NotificationModel(
          id: '${AlertType.lowStock}:${l.listingId}',
          type: AlertType.lowStock,
          title: 'Low stock: ${l.title}',
          message: 'Only ${_kg.format(l.availableStockKg)} kg left for buyers.',
          listingId: l.listingId,
        ));
      }
    }
    return alerts;
  }

  /// One alert per recent order, re-raised when its status group changes
  /// (e.g. reserved -> cancelled).
  static List<NotificationModel> alertsFromOrders(List<FarmerOrderModel> orders, {DateTime? now}) {
    final cutoff = (now ?? DateTime.now()).subtract(const Duration(days: orderAlertDays));
    final alerts = <NotificationModel>[];
    for (final o in orders) {
      if (o.orderId.isEmpty) continue;
      final group = o.statusGroup;
      final created = o.createdAt;
      final recent = created != null ? created.isAfter(cutoff) : group == OrderStatusGroup.open;
      if (!recent) continue;

      final buyer = o.buyerDisplayName;
      final details = <String>[
        o.cropName,
        if (o.quantityKg != null) '${_kg.format(o.quantityKg)} kg',
        if (o.totalPayment != null) _peso.format(o.totalPayment),
      ].join(' • ');

      final String title;
      switch (group) {
        case OrderStatusGroup.open:
          title = buyer != null ? 'New order from $buyer' : 'New order (${o.displayId})';
        case OrderStatusGroup.delivered:
          title = '${o.displayId} delivered';
        case OrderStatusGroup.cancelled:
          title = '${o.displayId} was cancelled';
        case OrderStatusGroup.other:
          title = '${o.displayId}: ${o.statusLabel}';
      }

      alerts.add(NotificationModel(
        id: '${AlertType.order}:${o.orderId}:${group.name}',
        type: AlertType.order,
        title: title,
        message: details,
        orderId: o.orderId,
        createdAt: created,
      ));
    }
    return alerts;
  }

  /// Harvests starting within [harvestAlertDays] days, from crop calendars.
  static List<NotificationModel> alertsFromCalendars(
    List<FarmerListingModel> listings,
    Map<String, ListingCalendar> calendars, {
    DateTime? now,
  }) {
    final alerts = <NotificationModel>[];
    for (final l in listings) {
      final calendar = calendars[l.listingId];
      if (calendar == null) continue;
      final timing = harvestTimingOf(calendar, horizonDays: harvestAlertDays, now: now);
      if (timing == null || timing.phase != HarvestPhase.upcoming) continue;
      final start = timing.start!;
      alerts.add(NotificationModel(
        id: '${AlertType.harvest}:${l.listingId}:${apiDate(start)}',
        type: AlertType.harvest,
        title: 'Harvest soon: ${l.title}',
        message: '${timing.label} (${DateFormat('EEE, MMM d').format(start)}). Get packing and delivery ready.',
        listingId: l.listingId,
      ));
    }
    return alerts;
  }

  /// Register FCM Device Token with backend: POST /api/devices/
  static Future<bool> registerDeviceToken(String fcmToken) async {
    if (fcmToken.isEmpty) return false;

    try {
      final url = Uri.parse('${ApiConstants.baseUrl}/api/devices/');
      final payload = {
        'fcm_token': fcmToken,
        'registration_id': fcmToken,
        'device_type': 'android',
        'type': 'android',
      };

      final response = await AuthService.sendAuthorized(
        () => http.post(url, headers: AuthService.authenticatedHeaders, body: jsonEncode(payload)),
      ).timeout(const Duration(seconds: 10));

      debugPrint('POST /api/devices/ Status Code: ${response.statusCode}');
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('Device registration failed: $e');
      return false;
    }
  }
}
