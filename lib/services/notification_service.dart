import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/buyer_order.dart';
import '../models/farmer_listing_model.dart';
import '../models/farmer_order_model.dart';
import '../models/notification_model.dart';
import '../screens/buyer_dashboard/listing_names.dart';
import '../utils/custom_crop.dart';
import '../utils/delivery_estimate.dart' show knownListingForOrder;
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

/// In-app alerts for one role, derived from real data.
///
/// The backend has no notifications route and creates no notifications on
/// order events, so everything is worked out on the phone:
/// - the farmer dashboard pushes listings and crop calendars in here (see
///   the `alertsFrom...` builders);
/// - both dashboards pass their latest order list to [trackFarmerOrders] or
///   [trackBuyerOrders], which compare it with the order statuses seen last
///   time (stored on the phone per account) and add an alert for each new
///   order or status change.
/// Which alerts were read is stored on the phone per account as well.
/// Nothing here is invented: with no data there are no alerts.
///
/// There is one service per role, [instance] for farmers and [buyer] for
/// bulk buyers, so the two never mix.
class NotificationService extends ChangeNotifier {
  NotificationService._(this.role);

  static const String roleFarmer = 'farmer';
  static const String roleBuyer = 'buyer';

  static final NotificationService _farmer = NotificationService._(roleFarmer);
  static final NotificationService _buyer = NotificationService._(roleBuyer);

  /// The farmer service.
  factory NotificationService() => _farmer;

  /// Farmer alerts.
  static NotificationService get instance => _farmer;

  /// Bulk buyer alerts.
  static NotificationService get buyer => _buyer;

  /// [roleFarmer] or [roleBuyer]. Part of every key stored on the phone.
  final String role;

  static const String sourceListings = 'listings';
  static const String sourceOrders = 'orders';
  static const String sourceHarvests = 'harvests';

  /// Visible listings with less than this many kg left get a low-stock alert.
  static const double lowStockThresholdKg = 50;

  /// Harvests starting within this many days get an alert.
  static const int harvestAlertDays = 7;

  /// Order updates older than this many days are dropped.
  static const int orderAlertDays = 30;

  /// At most this many order updates are kept.
  static const int _maxOrderAlerts = 50;

  /// At most this many order statuses are remembered.
  static const int _maxRememberedOrders = 1000;

  static const int _maxStoredReadIds = 500;

  final Map<String, List<NotificationModel>> _bySource = {};
  final Map<String, String> _sourceErrors = {};
  final List<String> _readIds = [];
  final Set<String> _readSet = {};
  String? _userId;
  bool _readLoaded = false;
  int _session = 0;
  Future<void>? _attachInFlight;

  /// Last seen status key of each order, by order id (oldest first).
  final Map<String, String> _lastStatuses = {};

  /// Order updates, newest first. Stored on the phone with [_lastStatuses].
  final List<NotificationModel> _orderAlerts = [];

  /// False until the account's order statuses were recorded once.
  bool _hasStatusRecord = false;

  /// Order comparisons run one after another (see [_trackOrders]).
  Future<void> _trackQueue = Future.value();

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

  // The farmer keys are the same as before, so earlier read marks carry over.
  String _readKey(String userId) => '${role}_alert_read_ids_v1_$userId';
  String _ordersKey(String userId) => '${role}_order_updates_v1_$userId';

  /// Loads the stored read state and order updates of [userId]. Call it
  /// before pushing alerts; calls for the same account share one load.
  Future<void> attachUser(String? userId) {
    if (_readLoaded && userId == _userId) return Future.value();
    final running = _attachInFlight;
    if (running != null && userId == _userId) return running;
    late final Future<void> load;
    load = _loadUser(userId).whenComplete(() {
      if (identical(_attachInFlight, load)) _attachInFlight = null;
    });
    _attachInFlight = load;
    return load;
  }

  Future<void> _loadUser(String? userId) async {
    final session = _session;
    _userId = userId;
    _readIds.clear();
    _readSet.clear();
    _readLoaded = false;
    _clearOrderState();
    if (userId != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (session != _session || userId != _userId) return;
        final stored = prefs.getStringList(_readKey(userId)) ?? const [];
        // Overwrite (not add) so overlapping calls can't duplicate entries.
        _readIds
          ..clear()
          ..addAll(stored);
        _readSet
          ..clear()
          ..addAll(stored);
        _loadOrderRecord(prefs.getString(_ordersKey(userId)));
      } catch (e) {
        debugPrint('Couldn\'t read stored alert state: $e');
      }
    }
    if (session != _session || userId != _userId) return;
    _readLoaded = true;
    notifyListeners();
  }

  /// Reads what [_saveOrderRecord] stored. An unreadable record is ignored,
  /// so the next check just records the current statuses again.
  void _loadOrderRecord(String? raw) {
    if (raw == null) return;
    try {
      final record = jsonDecode(raw);
      if (record is! Map) return;
      final statuses = record['statuses'];
      if (statuses is Map) {
        statuses.forEach((id, key) => _lastStatuses['$id'] = '$key');
      }
      final alerts = record['alerts'];
      if (alerts is List) {
        _orderAlerts.addAll(alerts.map(NotificationModel.fromJson).whereType<NotificationModel>());
      }
      // Only a record with statuses counts: one saved by [addBuyerAlerts]
      // before the first order check must not make every order look new.
      _hasStatusRecord = statuses is Map;
      if (_orderAlerts.isNotEmpty) _bySource[sourceOrders] = List.unmodifiable(_orderAlerts);
    } catch (e) {
      debugPrint('Couldn\'t read stored order updates: $e');
      _clearOrderState();
    }
  }

  void _clearOrderState() {
    _lastStatuses.clear();
    _orderAlerts.clear();
    _hasStatusRecord = false;
    _bySource.remove(sourceOrders);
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
      await prefs.setStringList(_readKey(userId), List.of(_readIds));
    } catch (e) {
      debugPrint('Couldn\'t store alert state: $e');
    }
  }

  /// Forgets everything of the current account in memory (call on logout),
  /// so the next account never sees it. What is stored on the phone is kept
  /// under this account's own id, so when the same account logs in again it
  /// isn't flooded with old orders and still hears about changes made while
  /// it was logged out.
  void reset() {
    _session++;
    _attachInFlight = null;
    _bySource.clear();
    _sourceErrors.clear();
    _readIds.clear();
    _readSet.clear();
    _clearOrderState();
    _userId = null;
    _readLoaded = false;
    refreshHandler = null;
    notifyListeners();
  }

  // --- Alerts made on the phone (e.g. "ready for harvest") -----------------

  /// Adds alerts worked out on the phone, e.g. "ready for harvest" alerts
  /// for crops the buyer watches (see HarvestAlerts), to the stored order
  /// updates. An alert with the same id replaces the old one and shows as
  /// unread again. Returns the alerts that were added (for a SnackBar).
  Future<List<NotificationModel>> addBuyerAlerts(String? userId, List<NotificationModel> alerts) {
    if (alerts.isEmpty) return Future.value(const <NotificationModel>[]);
    final session = _session;
    // Same queue as the order checks, so the two never save over each other.
    final run = _trackQueue.then((_) => _addAlerts(session, userId, alerts));
    _trackQueue = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<List<NotificationModel>> _addAlerts(int session, String? userId, List<NotificationModel> alerts) async {
    if (session != _session) return const []; // logged out meanwhile
    await attachUser(userId);
    if (session != _session || userId != _userId || !_readLoaded) return const [];

    // Newest first; an old alert with the same id is replaced.
    final ids = alerts.map((a) => a.id).toSet();
    _orderAlerts
      ..removeWhere((a) => ids.contains(a.id))
      ..insertAll(0, alerts);
    if (_orderAlerts.length > _maxOrderAlerts) _orderAlerts.removeRange(_maxOrderAlerts, _orderAlerts.length);

    // The same id coming back is news again, so it shows as unread.
    final readBefore = ids.where(_readSet.contains).toSet();
    if (readBefore.isNotEmpty) {
      _readIds.removeWhere(readBefore.contains);
      _readSet.removeAll(readBefore);
    }

    _bySource[sourceOrders] = List.unmodifiable(_orderAlerts);
    notifyListeners();
    if (readBefore.isNotEmpty) await _saveRead();
    await _saveOrderRecord();
    return alerts.where(_orderAlerts.contains).toList();
  }

  // --- Order updates: latest order list in, new alerts out -----------------

  /// Compares the farmer's latest [orders] with the statuses seen last time
  /// and adds an alert for each new order, cancellation or delivery.
  /// Returns only the alerts that are new now (e.g. for a SnackBar).
  Future<List<NotificationModel>> trackFarmerOrders(String? userId, List<FarmerOrderModel> orders) {
    return _trackOrders(userId, [
      for (final o in orders)
        if (o.orderId.isNotEmpty)
          _TrackedOrder(o.orderId, o.statusGroup.name, (isNew, now) => _farmerOrderAlert(o, isNew: isNew, now: now)),
    ]);
  }

  /// Same as [trackFarmerOrders] for a bulk buyer: order placed, scheduled
  /// for delivery (trip assigned), delivered and cancelled.
  Future<List<NotificationModel>> trackBuyerOrders(String? userId, List<BuyerOrder> orders) {
    return _trackOrders(userId, [
      for (final o in orders)
        if (o.id != null)
          _TrackedOrder('${o.id}', buyerStatusKey(o), (isNew, now) => _buyerOrderAlert(o, isNew: isNew, now: now)),
    ]);
  }

  /// Runs one comparison at a time, so two quick refreshes can't both
  /// report the same change.
  Future<List<NotificationModel>> _trackOrders(String? userId, List<_TrackedOrder> orders) {
    final session = _session;
    final run = _trackQueue.then((_) => _compareOrders(session, userId, orders));
    _trackQueue = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<List<NotificationModel>> _compareOrders(int session, String? userId, List<_TrackedOrder> orders) async {
    if (session != _session) return const []; // logged out meanwhile
    await attachUser(userId);
    if (session != _session || userId != _userId || !_readLoaded) return const [];

    final now = DateTime.now();
    // The first check for an account only records the current statuses, so
    // existing orders don't all show up as new (e.g. right after install).
    final firstCheck = !_hasStatusRecord;
    var changed = firstCheck;
    final fresh = <NotificationModel>[];
    for (final o in orders) {
      final before = _lastStatuses[o.id];
      if (before == o.statusKey) continue;
      changed = true;
      _lastStatuses.remove(o.id); // re-added last, so it is kept longest
      _lastStatuses[o.id] = o.statusKey;
      if (firstCheck) continue;
      final alert = o.describe(before == null, now);
      final known = _readSet.contains(alert.id) || _orderAlerts.any((a) => a.id == alert.id);
      if (!known) fresh.add(alert);
    }
    _hasStatusRecord = true;
    while (_lastStatuses.length > _maxRememberedOrders) {
      _lastStatuses.remove(_lastStatuses.keys.first);
    }

    // Newest first; drop old updates and keep the list short.
    _orderAlerts.insertAll(0, fresh);
    final countBefore = _orderAlerts.length;
    final cutoff = now.subtract(const Duration(days: orderAlertDays));
    _orderAlerts.removeWhere((a) => a.createdAt != null && a.createdAt!.isBefore(cutoff));
    if (_orderAlerts.length > _maxOrderAlerts) _orderAlerts.removeRange(_maxOrderAlerts, _orderAlerts.length);
    if (_orderAlerts.length != countBefore) changed = true;

    _bySource[sourceOrders] = List.unmodifiable(_orderAlerts);
    _sourceErrors.remove(sourceOrders);
    notifyListeners();
    if (changed) await _saveOrderRecord();
    return fresh.where(_orderAlerts.contains).toList();
  }

  Future<void> _saveOrderRecord() async {
    final userId = _userId;
    if (userId == null) return; // unknown account: keep it in memory only
    final record = jsonEncode({
      if (_hasStatusRecord) 'statuses': _lastStatuses,
      'alerts': [for (final a in _orderAlerts) a.toJson()],
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_ordersKey(userId), record);
    } catch (e) {
      debugPrint('Couldn\'t store order updates: $e');
    }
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

  /// A farmer's order update: new order, cancelled by the buyer, delivered,
  /// or any other status the server sends. The id ends with the status
  /// group, so each change is its own alert (same ids as before).
  static NotificationModel _farmerOrderAlert(FarmerOrderModel o, {required bool isNew, required DateTime now}) {
    final group = o.statusGroup;
    final buyer = o.buyerDisplayName;
    final details = <String>[
      o.cropName,
      if (o.quantityKg != null) '${_kg.format(o.quantityKg)} kg',
      if (o.totalPayment != null) _peso.format(o.totalPayment),
    ].join(' • ');

    final String title;
    var message = details;
    switch (group) {
      case OrderStatusGroup.open:
        if (isNew) {
          title = buyer != null ? 'New order from $buyer' : 'New order (${o.displayId})';
        } else {
          title = '${o.displayId}: ${o.statusLabel}';
        }
      case OrderStatusGroup.delivered:
        title = '${o.displayId} delivered';
        if (buyer != null) message = '$details • to $buyer';
      case OrderStatusGroup.cancelled:
        title = '${o.displayId} cancelled by the buyer';
        message = '$details. The stock went back to your listing.';
      case OrderStatusGroup.other:
        title = '${o.displayId}: ${o.statusLabel}';
    }

    return NotificationModel(
      id: '${AlertType.order}:${o.orderId}:${group.name}',
      type: AlertType.order,
      title: title,
      message: message,
      orderId: o.orderId,
      // A new order has its real date; a status change is dated when the
      // app noticed it (the server doesn't send when it changed).
      createdAt: isNew ? (o.createdAt ?? now) : now,
    );
  }

  /// The part of a bulk buyer order the buyer is told about when it
  /// changes. The server sends `reservation_status` (reserved, cancelled,
  /// delivered) and `trip_id` (set once a delivery trip is assigned).
  static String buyerStatusKey(BuyerOrder o) {
    final s = o.status;
    if (s.contains('cancel') || const {'rejected', 'declined', 'expired', 'failed'}.contains(s)) return 'cancelled';
    if (const {'delivered', 'completed', 'fulfilled', 'received'}.contains(s)) return 'delivered';
    // Not sent to buyers today; used if the server adds it later.
    final delivery = o.deliveryStatus?.trim().toLowerCase().replaceAll(' ', '_');
    if (delivery != null && delivery.isNotEmpty && !const {'not_assigned', 'unknown'}.contains(delivery)) {
      return 'delivery_$delivery';
    }
    if (o.tripId != null && o.tripId!.isNotEmpty) return 'trip_assigned';
    return s;
  }

  static NotificationModel _buyerOrderAlert(BuyerOrder o, {required bool isNew, required DateTime now}) {
    final key = buyerStatusKey(o);
    final code = o.displayCode;
    // The order's listing (in the feed, or seen earlier this session) names
    // the crop as the Orders tab does: "Dragon fruit (Red)", not the "Other"
    // crop type that the order list sends for a crop the farmer typed in.
    final listing = knownListingForOrder(o);
    final details = <String>[
      listing?.buyerDisplayName ??
          CustomCrop.displayName(o.cropTypeName, o.listingTitle ?? o.title) ??
          'Crop not specified',
      if (o.quantityKg != null) '${_kg.format(o.quantityKg)} kg',
      if (o.total != null) _peso.format(o.total),
    ].join(' • ');

    final String title;
    var message = details;
    if (key == 'cancelled') {
      title = 'Order $code was cancelled';
    } else if (key == 'delivered') {
      title = 'Order $code delivered';
    } else if (key == 'trip_assigned') {
      title = 'Order $code scheduled for delivery';
      final date = o.deliveryDate;
      message = 'A delivery trip was assigned${date != null ? ' for ${DateFormat('MMM d').format(date)}' : ''}. $details';
    } else if (isNew) {
      title = 'Order $code placed';
      // The farmer's name first, as on the other buyer screens; orders carry
      // none today, so it may come from the order's listing.
      final seller = o.farmerName ?? listing?.farmerName ?? o.farmName ?? listing?.farmName;
      if (seller != null) message = '$details • from $seller';
    } else if (key.startsWith('delivery_')) {
      title = 'Order $code: ${BuyerOrder.humanize(key.substring('delivery_'.length))}';
    } else {
      title = 'Order $code: ${o.statusLabel}';
    }

    return NotificationModel(
      id: '${AlertType.order}:${o.id}:$key',
      type: AlertType.order,
      title: title,
      message: message,
      orderId: '${o.id}',
      createdAt: isNew ? (o.createdAt ?? now) : now,
    );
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

  /// Register an FCM device token with the backend: POST /api/devices/.
  /// Not called anywhere: Firebase isn't set up in this app and the backend
  /// (fth-web-v2) has no /api/devices/ route yet.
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

/// One order as [NotificationService] compares it: its id, a short status
/// key, and how to describe it when that key is new.
class _TrackedOrder {
  final String id;
  final String statusKey;
  final NotificationModel Function(bool isNew, DateTime now) describe;

  const _TrackedOrder(this.id, this.statusKey, this.describe);
}
