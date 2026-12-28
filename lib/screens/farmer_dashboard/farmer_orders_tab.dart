import 'dart:async';
import '../../utils/crop_photos.dart';
import '../../widgets/freshness_chip.dart';
import '../ratings/rate_orders_screen.dart' show RatingSummaryLine;
import 'package:farmm/theme/app_theme.dart';
import 'dart:convert';
import 'dart:math';
import '../../widgets/order_search_bar.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/farmer_listing_model.dart';
import '../../models/farmer_order_model.dart';
import '../../services/farmer_service.dart';
import '../../services/listing_management_service.dart' show ListingCalendar;
import '../../utils/delivery_estimate.dart' show DeliveryEstimate;
import 'farmer_chat_screen.dart';
import 'farmer_messages_screen.dart' show FarmerMessagesController;
import '../../localization/app_phrases.dart';
import '../../widgets/arrival_photo_dialog.dart';
import '../../widgets/delivery_qr.dart';
import '../../widgets/drop_section.dart' show keepDropdownInView;
import '../../widgets/order_timeline.dart';
import '../../models/order_history.dart';
import '../../widgets/order_action_note.dart';
import '../../widgets/chat/chat_widgets.dart' show ChatDirectory, ChatRoleStyle, RoleBadge;
import '../../services/farmer_order_auto_reply.dart';
import 'package:image_picker/image_picker.dart';
import '../../widgets/order_number_badge.dart';
import '../../widgets/order_filter_chip.dart';
import '../../widgets/app_header.dart';
import '../../utils/capitalize_input.dart';

const Color _primaryGreen = Color(0xFF2E7D32);
const Color _darkGreen = Color(0xFF2E7D32);
const Color _lightGreenBg = Color(0xFFE8F5E9);

final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);
final NumberFormat _kg = NumberFormat.decimalPattern('en_PH');
final DateFormat _dateTime = DateFormat('MMM d, y • h:mm a');
final DateFormat _date = DateFormat('EEE, MMM d, y');

/// Colours for an order status chip.
({Color fg, Color bg}) orderStatusColors(OrderStatusGroup group) {
  switch (group) {
    case OrderStatusGroup.open:
      return (fg: const Color(0xFF7A3E00), bg: const Color(0xFFFFEFD6));
    case OrderStatusGroup.delivered:
      return (fg: _darkGreen, bg: _lightGreenBg);
    case OrderStatusGroup.cancelled:
      return (fg: Colors.red.shade700, bg: Colors.red.shade50);
    case OrderStatusGroup.other:
      return (fg: AppColors.textMuted, bg: AppColors.line);
  }
}

/// The farmer's orders, shared by the Home summary and the Orders tab so
/// both always show the same data. Also remembers (per farmer, on the phone)
/// the newest order the farmer has seen, to tell which orders are new.
class FarmerOrdersController extends ChangeNotifier {
  /// The most recently made controller (the dashboard's), so a chat can
  /// show the orders the farmer has with the person they're talking to.
  static FarmerOrdersController? latest;

  FarmerOrdersController({FarmerService? service}) : _service = service ?? FarmerService() {
    latest = this;
    // Old orders carry only the buyer's id: their names come from the chats.
    FarmerMessagesController.instance.addListener(_onChatsChanged);
    _onChatsChanged();
  }

  /// Buyer names by user id, from the farmer's chats.
  Map<String, String> _chatNames = const {};

  /// Called when an order change moved stock on the server (the farmer
  /// accepted, or an accepted order was withdrawn or cancelled), so the
  /// crop cards can show the stock left. The dashboard reloads listings.
  VoidCallback? onStockChanged;

  /// Status of each v3 Order at the last load, to notice changes.
  Map<String, String> _lastV3Status = const {};

  /// Tells the dashboard to reload the stock.
  void stockMayHaveChanged() => onStockChanged?.call();

  /// Kg buyers have asked for on [cropId] that wait for the farmer's answer
  /// (v3 Orders hold no stock until accepted).
  double requestedKgFor(String? cropId) {
    if (cropId == null) return 0;
    var kg = 0.0;
    for (final o in _v3) {
      if (o.needsAnswer && o.cropId == cropId) kg += o.quantityKg ?? 0;
    }
    return kg;
  }

  /// Orders that ended (cancelled, declined, withdrawn, lapsed, unpaid).
  /// The main list hides them; their own tabs still show them.
  int get endedCount => _orders.where((o) => o.statusGroup == OrderStatusGroup.cancelled).length;

  void _onChatsChanged() {
    final names = <String, String>{
      for (final c in FarmerMessagesController.instance.conversations)
        if (c.participant.userId != null && c.participant.name.trim().isNotEmpty)
          c.participant.userId!: c.participant.name.trim(),
    };
    if (mapEquals(names, _chatNames)) return;
    _chatNames = names;
    _setOrders(_legacy, _v3);
    _notify();
  }

  static const int pageSize = 50;

  final FarmerService _service;

  /// Orders as the server sent them, and as shown (typed crops renamed).
  /// Old (v1/v2) orders, which come in pages, and v3 Orders are kept apart
  /// and shown together, newest first.
  List<FarmerOrderModel> _raw = const [];
  List<FarmerOrderModel> _legacy = const [];
  List<FarmerOrderModel> _v3 = const [];
  List<FarmerOrderModel> _orders = const [];

  /// Typed crops ("Other" type) by crop id: the type orders name, and the
  /// farmer's own name for the crop. Set from the listings.
  Map<String, ({String type, String name})> _typedCrops = const {};

  /// Crop calendars loaded on Home, by crop id: the harvest start (null
  /// when not set) and whether any season date is set. For the estimated
  /// delivery of open orders.
  Map<String, ({DateTime? harvestStart, DateTime? harvestEnd, bool scheduled})> _harvests = const {};
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _loadedOnce = false;
  String? _error;
  String? _next;
  int _skippedRows = 0;
  Future<void>? _reloadInFlight;
  int _generation = 0;
  bool _disposed = false;

  List<FarmerOrderModel> get orders => _orders;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;

  /// True once orders were loaded successfully at least once.
  bool get loadedOnce => _loadedOnce;

  /// Why the last load failed, or null. Orders already shown are kept.
  String? get error => _error;
  bool get hasMore => _next != null;

  /// Rows the server sent that could not be read.
  int get skippedRows => _skippedRows;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Keeps [_raw] and the shown [orders] in step. Order ids are shared by
  /// old and v3 orders, so one id is one order.
  void _setOrders(List<FarmerOrderModel> legacy, List<FarmerOrderModel> v3) {
    // Chats show a logistics company's name, not only its manager's.
    for (final o in v3) {
      ChatDirectory.rememberCompany(o.moverUserId, o.moverName);
    }
    _legacy = List.unmodifiable(legacy);
    _v3 = List.unmodifiable(v3);
    final v3Ids = {for (final o in v3) o.orderId};
    final all = [...v3, ...legacy.where((o) => !v3Ids.contains(o.orderId))];
    all.sort((a, b) => (b.numericId ?? 0).compareTo(a.numericId ?? 0));
    _raw = List.unmodifiable(all);
    _orders = List.unmodifiable(_raw.map(_named));
  }

  /// Puts an Order the server just changed (accepted, declined…) in place,
  /// so the list updates before the next reload.
  void replaceOrder(FarmerOrderModel updated) {
    if (!updated.isV3) return;
    _lastV3Status = {..._lastV3Status, updated.orderId: updated.reservationStatus};
    _setOrders(_legacy, [
      for (final o in _v3) o.orderId == updated.orderId ? updated : o,
      if (!_v3.any((o) => o.orderId == updated.orderId)) updated,
    ]);
    _notify();
  }

  FarmerOrderModel _named(FarmerOrderModel order) {
    final typed = order.cropId == null ? null : _typedCrops[order.cropId];
    var named = typed == null ? order : order.withCropName(typed.type, typed.name);
    final chatName = named.buyerId == null ? null : _chatNames[named.buyerId];
    if (named.buyerDisplayName == null && chatName != null) named = named.withBuyerName(chatName);
    return named;
  }

  /// Orders name a crop the farmer typed in by its type ("Other"). Shows the
  /// name from the farmer's listing instead. Call whenever listings load.
  void useListingNames(Iterable<FarmerListingModel> listings) {
    final typed = {
      for (final l in listings)
        if (l.isCustomCrop && l.cropId != null && l.cropTypeName != null)
          l.cropId!: (type: l.cropTypeName!, name: l.cropName),
    };
    if (mapEquals(typed, _typedCrops)) return;
    _typedCrops = typed;
    _setOrders(_legacy, _v3);
    _notify();
  }

  /// Takes the harvest dates of the crop calendars loaded on Home (by
  /// listing id), for [deliveryEstimateFor]. Call whenever calendars load.
  void useCropCalendars(Iterable<FarmerListingModel> listings, Map<String, ListingCalendar> calendars) {
    final harvests = <String, ({DateTime? harvestStart, DateTime? harvestEnd, bool scheduled})>{};
    for (final l in listings) {
      final c = calendars[l.listingId];
      if (l.cropId == null || c == null) continue;
      harvests[l.cropId!] = (
        harvestStart: c.harvestingStart,
        harvestEnd: c.harvestingEnd,
        scheduled: c.landPreparationStart != null || c.plantingStart != null || c.harvestingStart != null,
      );
    }
    if (mapEquals(harvests, _harvests)) return;
    _harvests = harvests;
    _notify();
  }

  /// The harvesting dates of the order's crop, from its calendar. A
  /// Preorder's pickup date must fall inside them (the server checks it
  /// too). Null when the calendar isn't loaded or has no harvest dates.
  ({DateTime start, DateTime end})? harvestWindowFor(FarmerOrderModel order) {
    final crop = order.cropId == null ? null : _harvests[order.cropId];
    final start = crop?.harvestStart;
    final end = crop?.harvestEnd;
    if (start == null || end == null) return null;
    return (start: DateUtils.dateOnly(start), end: DateUtils.dateOnly(end));
  }

  /// When an open order with no delivery date should arrive, counted like
  /// the buyer's estimate: the harvest days of a crop not harvested yet,
  /// else 2–4 days after the order date. Null when the order isn't open, the buyer
  /// picked a date, the crop's calendar isn't loaded, or the crop is still
  /// growing with no harvest date (then nobody knows yet).
  DeliveryEstimate? deliveryEstimateFor(FarmerOrderModel order, {DateTime? now}) {
    if (order.statusGroup != OrderStatusGroup.open || order.deliveryDateRaw != null) return null;
    final crop = order.cropId == null ? null : _harvests[order.cropId];
    if (crop == null) return null;
    final harvest = crop.harvestStart == null ? null : DateUtils.dateOnly(crop.harvestStart!);
    if (harvest == null && crop.scheduled) return null;
    final placed = DateUtils.dateOnly(order.createdAt ?? now ?? DateTime.now());
    if (harvest != null && (order.isPreorder || harvest.isAfter(placed))) {
      final today = DateUtils.dateOnly(now ?? DateTime.now());
      return DeliveryEstimate.onHarvestDay(harvest, crop.harvestEnd ?? harvest, earliest: today.isAfter(placed) ? today : placed);
    }
    final fromHarvest = harvest != null && !harvest.isBefore(placed);
    return DeliveryEstimate.after(fromHarvest ? harvest : placed, harvestStart: fromHarvest ? harvest : null);
  }

  /// Reloads the first page (as many orders as are already shown). Calls made
  /// while a reload is running share it.
  Future<void> reload() => _reloadInFlight ??= _doReload().whenComplete(() => _reloadInFlight = null);

  Future<void> _doReload() async {
    final gen = ++_generation;
    _isLoading = true;
    _notify();

    final (result, v3) = await (
      _service.fetchFarmerOrdersResult(limit: max(pageSize, _legacy.length)),
      _service.fetchV3Orders(),
    ).wait;
    if (_disposed || gen != _generation) return;

    _isLoading = false;
    _isLoadingMore = false;
    _error = result.error ?? v3.error;
    if (v3.error == null) {
      // A v3 Order changing status (accepted on the web, withdrawn by the
      // buyer…) moves stock on the server: reload it.
      final statuses = {for (final o in v3.orders) o.orderId: o.reservationStatus};
      final changed = _lastV3Status.isNotEmpty && !mapEquals(statuses, _lastV3Status);
      _lastV3Status = statuses;
      if (changed) stockMayHaveChanged();
    }
    if (result.error == null || v3.error == null) {
      // Keep the half that failed as it was.
      _setOrders(
        result.error == null ? result.page.results : _legacy,
        v3.error == null ? v3.orders : _v3,
      );
      if (result.error == null) {
        _next = result.page.next;
        _skippedRows = result.skipped;
      }
      _loadedOnce = true;
      await _ensureSeenBaseline();
      // Thanks each new buyer in chat (when turned on in Profile).
      FarmerOrderAutoReply.instance.process(_raw).ignore();
    }
    _notify();
  }

  /// Loads the next page when the server reported one.
  Future<String?> loadMore() async {
    if (_isLoadingMore || _isLoading || _next == null) return null;
    final gen = _generation;
    _isLoadingMore = true;
    _notify();

    final next = _next!;
    final result = next.startsWith('http')
        ? await _service.fetchFarmerOrdersResult(pageUrl: next)
        : await _service.fetchFarmerOrdersResult(limit: pageSize, offset: _legacy.length);
    if (_disposed || gen != _generation) return null;

    _isLoadingMore = false;
    if (result.error == null) {
      final known = {for (final o in _legacy) if (o.orderId.isNotEmpty) o.orderId};
      _setOrders([
        ..._legacy,
        ...result.page.results.where((o) => o.orderId.isEmpty || !known.contains(o.orderId)),
      ], _v3);
      _next = result.page.next;
      _skippedRows += result.skipped;
    }
    _notify();
    return result.error;
  }

  // --- "New since last seen" -----------------------------------------------

  String? _userId;
  bool _seenLoaded = false;
  bool _hasSeenRecord = false;
  int? _seenMaxId;
  DateTime? _seenLatestAt;

  /// Ids already seen, for orders that have neither a numeric id nor a date
  /// to compare (insertion ordered, oldest dropped first).
  final Set<String> _seenIds = {};
  static const int _maxSeenIds = 1000;

  static String _seenKey(String userId) => 'farmer_orders_seen_v1_$userId';

  /// Loads which orders [userId] has already seen.
  Future<void> attachUser(String? userId) async {
    if (_seenLoaded && userId == _userId) return;
    _userId = userId;
    _seenLoaded = false;
    _hasSeenRecord = false;
    _seenMaxId = null;
    _seenLatestAt = null;
    _seenIds.clear();
    if (userId != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (_disposed || userId != _userId) return;
        final raw = prefs.getString(_seenKey(userId));
        if (raw != null) {
          final map = jsonDecode(raw);
          if (map is Map) {
            _hasSeenRecord = true;
            _seenMaxId = map['max_id'] is int ? map['max_id'] as int : null;
            _seenLatestAt = DateTime.tryParse(map['latest_at']?.toString() ?? '');
            _seenIds
              ..clear()
              ..addAll(map['ids'] is List ? (map['ids'] as List).map((e) => e.toString()) : const <String>[]);
          }
        }
      } catch (e) {
        debugPrint('Couldn\'t read seen orders: $e');
      }
    }
    _seenLoaded = true;
    await _ensureSeenBaseline();
    _notify();
  }

  /// The first time orders load for a farmer, what is already there counts
  /// as seen, so only orders arriving afterwards are called new.
  Future<void> _ensureSeenBaseline() async {
    if (!_seenLoaded || !_loadedOnce || _hasSeenRecord) return;
    await markAllSeen();
  }

  bool _isNew(FarmerOrderModel o) {
    final id = o.numericId;
    if (id != null && _seenMaxId != null) return id > _seenMaxId!;
    final created = o.createdAt;
    if (created != null && _seenLatestAt != null) return created.isAfter(_seenLatestAt!);
    // Nothing to compare (e.g. the baseline was taken with no orders, or the
    // ids aren't numbers and there is no date): new until its id was seen.
    if (o.orderId.isNotEmpty) return !_seenIds.contains(o.orderId);
    // No id and no date: it could never be marked seen, so don't call it new.
    return false;
  }

  /// Non-cancelled orders the farmer hasn't seen yet.
  List<FarmerOrderModel> get newOrders {
    if (!_seenLoaded || !_loadedOnce || !_hasSeenRecord) return const [];
    return _orders.where((o) => !o.isCancelled && _isNew(o)).toList();
  }

  /// Marks every loaded order as seen.
  Future<void> markAllSeen() async {
    var maxId = _seenMaxId;
    var latest = _seenLatestAt;
    var idsAdded = false;
    for (final o in _orders) {
      final id = o.numericId;
      if (id != null && (maxId == null || id > maxId)) maxId = id;
      final created = o.createdAt;
      if (created != null && (latest == null || created.isAfter(latest))) latest = created;
      if (o.orderId.isNotEmpty && _seenIds.add(o.orderId)) idsAdded = true;
    }
    while (_seenIds.length > _maxSeenIds) {
      _seenIds.remove(_seenIds.first);
    }
    final changed = !_hasSeenRecord || idsAdded || maxId != _seenMaxId || latest != _seenLatestAt;
    _hasSeenRecord = true;
    _seenMaxId = maxId;
    _seenLatestAt = latest;
    if (!changed) return;
    _notify();

    final userId = _userId;
    if (userId == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _seenKey(userId),
        jsonEncode({
          'max_id': maxId,
          'latest_at': latest?.toUtc().toIso8601String(),
          'ids': _seenIds.toList(),
        }),
      );
    } catch (e) {
      debugPrint('Couldn\'t store seen orders: $e');
    }
  }

  /// Forgets the account's orders (logout).
  void reset() {
    _generation++;
    _raw = const [];
    _legacy = const [];
    _v3 = const [];
    _lastV3Status = const {};
    _orders = const [];
    _typedCrops = const {};
    _isLoading = false;
    _isLoadingMore = false;
    _loadedOnce = false;
    _error = null;
    _next = null;
    _skippedRows = 0;
    _userId = null;
    _seenLoaded = false;
    _hasSeenRecord = false;
    _seenMaxId = null;
    _seenLatestAt = null;
    _seenIds.clear();
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    FarmerMessagesController.instance.removeListener(_onChatsChanged);
    super.dispose();
  }
}

/// The tabs above the order list. Apart from All, every order is in one
/// tab. New and Declined are v3 Orders (the server's Accept / Decline); old
/// orders that are still open count as Accepted (their stock is held).
enum _OrderFilter {
  all('All', 'No current orders.'),
  fresh('New', 'No new orders. You have answered every order.'),
  accepted('Accepted', 'No accepted orders yet.'),
  declined('Declined', 'No declined orders.'),
  delivered('Delivered', 'No delivered orders yet.'),
  cancelled('Cancelled', 'No cancelled orders.');

  const _OrderFilter(this.label, this.emptyText);
  final String label;
  final String emptyText;

  bool matches(FarmerOrderModel o) {
    final group = o.statusGroup;
    switch (this) {
      case _OrderFilter.all:
        // Ended orders have their own tabs; keep the main list tidy.
        return group != OrderStatusGroup.cancelled;
      case _OrderFilter.fresh:
        return o.needsAnswer;
      case _OrderFilter.accepted:
        return group == OrderStatusGroup.open && !o.needsAnswer;
      case _OrderFilter.declined:
        return o.v3Status == 'declined';
      case _OrderFilter.delivered:
        return group == OrderStatusGroup.delivered;
      case _OrderFilter.cancelled:
        return group == OrderStatusGroup.cancelled && o.v3Status != 'declined';
    }
  }
}

/// Buyers' orders. v3 Orders are answered here (Accept with a Pickup Date,
/// or Decline) and, when the farmer carries them or the buyer collects,
/// marked Picked Up and Arrived. Old orders are view only.
class FarmerOrdersTab extends StatefulWidget {
  /// Shared with the dashboard, which reloads it when this tab is shown and
  /// when the app resumes. When null the tab loads its own orders.
  final FarmerOrdersController? controller;

  const FarmerOrdersTab({super.key, this.controller});

  @override
  State<FarmerOrdersTab> createState() => _FarmerOrdersTabState();
}

class _FarmerOrdersTabState extends State<FarmerOrdersTab> {
  late final FarmerOrdersController _ctl;
  late final bool _ownsController;
  _OrderFilter _filter = _OrderFilter.all;

  /// Search words and the days the orders were placed.
  final TextEditingController _search = TextEditingController();
  String _query = '';
  DateTimeRange? _dates;
  bool get _searching => _query.isNotEmpty || _dates != null;

  /// Orders with a request on its way to the server.
  final Set<String> _busy = {};

  /// The one open order. Until the farmer taps an order, it is the first
  /// one that needs something from them.
  String? _openOrderId;
  bool _choseOrder = false;

  static bool _needsFarmer(FarmerOrderModel o) => o.needsAnswer || o.canMarkPickedUp || o.canMarkArrived;

  void _toggleOrder(BuildContext cardContext, FarmerOrderModel order, bool open) {
    setState(() {
      _choseOrder = true;
      _openOrderId = open ? null : order.orderId;
    });
    if (!open) keepDropdownInView(cardContext);
  }

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _ctl = widget.controller ?? FarmerOrdersController();
    if (_ownsController) _ctl.reload();
  }

  @override
  void dispose() {
    if (_ownsController) _ctl.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    final error = await _ctl.loadMore();
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: TrText(error), behavior: SnackBarBehavior.floating),
      );
    }
  }

  void _messageBuyer(FarmerOrderModel order) => _openBuyerChat(context, order);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: tabAppBar(title: 'My Orders', subtitle: 'Accept, track and get paid'),
      body: AnimatedBuilder(
        // The farmer's answers move orders between New, Accepted and Declined.
        animation: _ctl,
        builder: (context, _) {
          return Column(
            children: [
              if (_ctl.orders.isNotEmpty) _buildFilterChips(),
              Expanded(
                child: RefreshIndicator(
                  color: _primaryGreen,
                  onRefresh: _ctl.reload,
                  child: _buildList(),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFilterChips() {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        children: [
          for (final f in _OrderFilter.values) ...[
            OrderFilterChip(
              dot: f == _OrderFilter.fresh && _filter != f && _ctl.orders.any(f.matches) ? const Color(0xFFF57C00) : null,
              label: '${context.tr(f.label)} (${_ctl.orders.where(f.matches).length})',
              selected: _filter == f,
              onSelected: () => setState(() => _filter = f),
              color: _darkGreen,
              light: _lightGreenBg,
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  /// Always scrollable so pull-to-refresh works in every state.
  Widget _scrollableMessage(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(padding: const EdgeInsets.all(32), child: child),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    final orders = _ctl.orders;

    if (!_ctl.loadedOnce && _ctl.error == null) {
      return _scrollableMessage(const CircularProgressIndicator(color: _primaryGreen));
    }

    if (!_ctl.loadedOnce && _ctl.error != null) {
      return _scrollableMessage(Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off_rounded, color: Colors.red.shade400, size: 48),
          const SizedBox(height: 12),
          TrText(
            'Couldn\'t load your orders',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
          ),
          const SizedBox(height: 6),
          TrText(
            _ctl.error!,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _primaryGreen,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _ctl.isLoading ? null : _ctl.reload,
            icon: const Icon(Icons.refresh, color: Colors.white),
            label: TrText(
              _ctl.isLoading ? 'Loading…' : 'Try again',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ));
    }

    if (orders.isEmpty) {
      return _scrollableMessage(Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shopping_bag_outlined, color: AppColors.grey, size: 56),
          SizedBox(height: 12),
          TrText(
            'No buyer reservations yet',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text),
          ),
          SizedBox(height: 6),
          TrText(
            'When commercial buyers reserve your published produce, their orders will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.grey),
          ),
        ],
      ));
    }

    final visible = orders
        .where((o) => _filter.matches(o) && _farmerOrderMatches(o, _query) && inDateRange(o.createdAt, _dates))
        .toList();

    final openId = _choseOrder ? _openOrderId : visible.where(_needsFarmer).firstOrNull?.orderId;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        if (orders.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OrderSearchBar(
              controller: _search,
              hint: 'Search crop, buyer or order #',
              accent: _darkGreen,
              onChanged: (value) => setState(() => _query = value),
              dates: _dates,
              onDatesChanged: (range) => setState(() => _dates = range),
            ),
          ),
        if (_ctl.error != null) _buildStaleBanner(_ctl.error!),
        if (_ctl.skippedRows > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TrText(
              '${_ctl.skippedRows} order(s) from the server couldn\'t be read and are not shown.',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ),
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Column(
              children: [
                Icon(Icons.filter_alt_off_outlined, color: Colors.grey.shade400, size: 40),
                const SizedBox(height: 8),
                TrText(
                  _searching ? 'No orders match your search.' : _filter.emptyText,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textMuted),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _filter = _OrderFilter.all;
                    _search.clear();
                    _query = '';
                    _dates = null;
                  }),
                  child: const TrText('Show all orders', style: TextStyle(color: _darkGreen)),
                ),
              ],
            ),
          )
        else
          for (final o in visible)
            Builder(
              key: ValueKey('order-${o.orderId}'),
              builder: (cardContext) => _buildOrderCard(cardContext, o, open: o.orderId == openId),
            ),
        // Ended orders are kept out of All; say where they are.
        if (_filter == _OrderFilter.all && _ctl.endedCount > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _filter = _OrderFilter.cancelled),
                icon: Icon(Icons.inventory_2_outlined, size: 18, color: AppColors.textMuted),
                label: TrText(
                  '{count} ended orders (cancelled or declined) are hidden. See them in their tabs.',
                  values: {'count': _ctl.endedCount},
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
              ),
            ),
          ),
        if (_ctl.hasMore)
          Center(
            child: _ctl.isLoadingMore
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(color: _primaryGreen, strokeWidth: 2),
                  )
                : OutlinedButton(
                    onPressed: _loadMore,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _darkGreen,
                      side: const BorderSide(color: _primaryGreen),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const TrText('Load more orders', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
          ),
      ],
    );
  }

  Widget _buildStaleBanner(String message) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: AppColors.pale(Colors.amber.shade50), borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: AppColors.ink(Colors.amber.shade900)),
          const SizedBox(width: 8),
          Expanded(
            child: TrText(
              '$message Showing your last loaded orders.',
              style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.amber.shade900)),
            ),
          ),
          TextButton(onPressed: _ctl.isLoading ? null : _ctl.reload, child: const TrText('Retry')),
        ],
      ),
    );
  }

  String _itemLine(FarmerOrderItem item) {
    final parts = <String>[
      item.cropName == null ? context.tr('Crop not specified') : context.cropName(item.cropName),
      if (item.quantityKg != null) '${_kg.format(item.quantityKg)} kg',
    ];
    return parts.join(' — ');
  }

  void _snack(String text, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: TrText(text), backgroundColor: error ? Colors.red.shade700 : null));
  }

  /// Runs a request for [order] and puts the updated Order in the list.
  Future<void> _run(
    FarmerOrderModel order,
    Future<({FarmerOrderModel? order, String? error})> Function() request,
    String done,
  ) async {
    if (_busy.contains(order.orderId)) return;
    setState(() => _busy.add(order.orderId));
    final result = await request();
    if (!mounted) return;
    setState(() => _busy.remove(order.orderId));
    if (result.error != null) {
      _snack(result.error!, error: true);
      // The Order may have changed (e.g. the buyer withdrew it): reload.
      _ctl.reload();
      return;
    }
    if (result.order != null) _ctl.replaceOrder(result.order!);
    // Accepting holds stock; show the stock left on the crop cards.
    _ctl.stockMayHaveChanged();
    _snack(done);
  }

  Future<void> _setSharedPickup(FarmerOrderModel order, bool open) => _run(
        order,
        () => FarmerService().setSharedPickup(order.orderId, open),
        open ? 'You are open to a shared pickup for this order.' : 'Shared pickup turned off for this order.',
      );

  /// Shared pickup (capstone tickets 12 and 28). Never promises a faster or
  /// certain pickup; counts only, never which Farms.
  Widget _sharedPickupPanel(FarmerOrderModel order) {
    final farms = order.poolingFarms;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.pale(const Color(0xFFE8F5E9)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: _primaryGreen,
            value: order.openToSharedPickup,
            onChanged: _busy.contains(order.orderId) ? null : (on) => _setSharedPickup(order, on),
            title: const TrText('Open to shared pickup', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            subtitle: const TrText(
              'Orders open to shared pickup are shown to Movers first, so yours may be picked up sooner.',
              style: TextStyle(fontSize: 12.5),
            ),
          ),
          if (farms != null && farms > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                context.trf('{farms} other farms in your town ship {kg} to the same area around this pickup date (estimate).', {
                  'farms': farms,
                  'kg': '${(order.poolingKg ?? 0).toStringAsFixed(0)} kg',
                }),
                style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _accept(FarmerOrderModel order) async {
    final pickup = await showDialog<DateTime>(
      context: context,
      builder: (_) => _AcceptOrderDialog(
        order: order,
        harvest: order.isPreorder ? _ctl.harvestWindowFor(order) : null,
        estimate: _ctl.deliveryEstimateFor(order),
      ),
    );
    if (pickup == null || !mounted) return;
    await _run(
      order,
      () => FarmerService().acceptV3Order(order.orderId, pickup),
      'Order accepted. The buyer was told, and the stock is held for them.',
    );
  }

  Future<void> _decline(FarmerOrderModel order) async {
    final reason = await showDialog<String>(context: context, builder: (_) => const _DeclineOrderDialog());
    if (reason == null || !mounted) return;
    await _run(
      order,
      () => FarmerService().declineV3Order(order.orderId, reason: reason),
      'Order declined. The buyer was told why.',
    );
  }

  Future<void> _pickedUp(FarmerOrderModel order) async {
    final pickup = order.isBuyerPickup;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: TrText(pickup ? 'Did the buyer collect this order?' : 'Are you leaving with this order now?'),
        content: TrText(
          pickup
              ? 'The buyer is then asked to pay for the produce in the app. They have 24 hours to pay.'
              : 'The buyer is told the order is on its way. When you get there, mark it Arrived with a photo.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const TrText('Not yet')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _primaryGreen, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: TrText(pickup ? 'Yes, collected' : 'Yes, on my way'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
      order,
      () => FarmerService().markV3PickedUp(order.orderId),
      pickup ? 'Marked as collected. The buyer was asked to pay.' : 'Marked as picked up. The buyer was told it is on its way.',
    );
  }

  Future<void> _arrived(FarmerOrderModel order) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TrText(
                'Take a photo of the produce at the buyer\'s place. The buyer sees it, then pays in the app.',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: _primaryGreen),
              title: const TrText('Take a photo'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: _primaryGreen),
              title: const TrText('Choose from gallery'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    XFile? photo;
    try {
      photo = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 80);
    } catch (_) {
      if (mounted) _snack('Couldn\'t open the camera or photos. Check the app\'s permissions.', error: true);
      return;
    }
    if (photo == null || !mounted) return;
    final path = photo.path;
    await _run(
      order,
      () => FarmerService().markV3Arrived(order.orderId, path),
      'Marked as arrived. The buyer was asked to pay.',
    );
  }

  /// The v3 deal (Agreed Price, Pickup Date, who carries it) and the next
  /// step: Accept / Decline, Picked Up, Arrived, or waiting for payment.
  Widget _v3Section(FarmerOrderModel order) {
    final busy = _busy.contains(order.orderId);
    final lines = <String>[
      if (order.agreedPricePerKg != null)
        order.listingPricePerKg != null && order.listingPricePerKg != order.agreedPricePerKg
            ? context.trf('Agreed price {price}/kg (your price {listing})', {
                'price': _peso.format(order.agreedPricePerKg),
                'listing': _peso.format(order.listingPricePerKg),
              })
            : context.trf('Agreed price {price}/kg', {'price': _peso.format(order.agreedPricePerKg)}),
      if (order.deliveryFee != null && order.deliveryFee! > 0)
        context.trf('Delivery fee {fee}', {'fee': _peso.format(order.deliveryFee)}),
      if (order.pickupDate != null)
        context.trf('Delivery date: {date}', {'date': DateFormat('EEE, MMM d').format(order.pickupDate!)}),
      if (order.isPreorder) context.tr('Preorder: picked up during the harvest'),
    ];
    Widget note(IconData icon, String text, Color color) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color)),
              ),
            ],
          ),
        );
    Widget wideButton(String label, IconData icon, VoidCallback onPressed) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: busy ? null : onPressed,
              icon: busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Icon(icon),
              label: TrText(label, style: const TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: _primaryGreen,
                foregroundColor: Colors.white,
                elevation: 0,
                minimumSize: const Size(48, 46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (lines.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(lines.join(' • '), style: TextStyle(fontSize: 12, color: AppColors.text)),
          ),
        if (order.eta != null) ...[
          const SizedBox(height: 6),
          EtaLine(eta: order.eta),
        ],
        if (order.canSharePickup) _sharedPickupPanel(order),
        if (order.freshness != null) ...[
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerLeft, child: FreshnessChip(freshness: order.freshness)),
        ],
        if (order.needsAnswer) ...[
          _buyerRecordLine(order),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy || order.actions?['decline']?.available == false ? null : () => _decline(order),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.ink(Colors.red.shade700),
                      side: BorderSide(color: Colors.red.shade200),
                      minimumSize: const Size(48, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const TrText('Decline', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: busy || order.actions?['accept']?.available == false ? null : () => _accept(order),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primaryGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size(48, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const TrText('Accept', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ],
        OrderActionNote(order.actions?['accept']),
        if (order.v3Status == 'declined')
          note(
            Icons.cancel,
            order.declineReason == null || order.declineReason!.isEmpty
                ? context.tr('You declined this order.')
                : context.trf('You declined this order: {reason}', {'reason': order.declineReason}),
            Colors.red.shade700,
          ),
        if (order.v3Status == 'accepted' && order.fulfilment == 'mover')
          order.moverName == null
              ? note(Icons.local_shipping_outlined, context.tr('Waiting for a delivery company to choose this order.'), _darkGreen)
              : Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const RoleBadge(style: ChatRoleStyle.logistics),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TrText(
                          '{mover} will collect it from your farm on the delivery date.',
                          values: {'mover': order.moverName},
                          style: const TextStyle(fontSize: 12.5, color: Color(0xFF0277BD), fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
        // Pickup QR: the driver scans it at the farm before "Picked up".
        if (order.v3Status == 'accepted' && order.fulfilment == 'mover' && order.moverName != null && order.numericId != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => showPickupQr(
                context,
                orderId: order.numericId!,
                orderLabel: context.trf('Order #{id}', {'id': order.numericId}),
                accent: _darkGreen,
              ),
              icon: const Icon(Icons.qr_code_2_rounded, color: _darkGreen),
              label: const TrText('Show pickup QR', style: TextStyle(color: _darkGreen, fontWeight: FontWeight.bold)),
            ),
          ),
        if (order.canMarkPickedUp)
          order.isBuyerPickup
              ? wideButton('The buyer collected it', Icons.inventory_2_outlined, () => _pickedUp(order))
              : wideButton('I\'m on my way with it', Icons.local_shipping_outlined, () => _pickedUp(order)),
        if (order.canMarkArrived) wideButton('Mark arrived (photo)', Icons.photo_camera_outlined, () => _arrived(order)),
        if (order.v3Status == 'arrived' || (order.v3Status == 'picked_up' && order.isBuyerPickup))
          note(
            Icons.hourglass_bottom,
            order.payBy == null
                ? context.tr('Waiting for the buyer to pay in the app.')
                : context.trf('Waiting for the buyer to pay (by {time}).', {
                    'time': DateFormat('MMM d, h:mm a').format(order.payBy!),
                  }),
            Colors.orange.shade800,
          ),
        if (order.v3Status == 'completed')
          note(Icons.verified, context.tr('Paid. Your payout goes to your GCash number.'), _darkGreen),
        if (order.hasArrivalPhoto)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : () => _showArrivalPhoto(order),
              icon: const Icon(Icons.photo_outlined, size: 18),
              label: const TrText('See arrival photo'),
              style: TextButton.styleFrom(foregroundColor: _darkGreen, padding: EdgeInsets.zero),
            ),
          ),
        OrderTimeline(
          steps: OrderHistoryStep.withMover(order.history, order.fulfilment == 'mover' ? order.moverName : null),
          accent: _darkGreen,
        ),
      ],
    );
  }

  Future<void> _showArrivalPhoto(FarmerOrderModel order) async {
    final result = await FarmerService().arrivalPhotoUrl(order.orderId);
    if (!mounted) return;
    final url = result.url;
    if (url == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: TrText(result.error ?? 'Couldn\'t load the arrival photo.'), backgroundColor: Colors.red.shade700));
      return;
    }
    await showArrivalPhotoDialog(context, orderId: int.tryParse(order.orderId) ?? 0, url: url, accent: _darkGreen);
  }

  /// The buyer's record: they pay only on receipt, so this shows whether
  /// they usually pay.
  Widget _buyerRecordLine(FarmerOrderModel order) {
    final strikes = order.buyerStrikes;
    final completed = order.buyerCompletedOrders;
    if (strikes == null && completed == null) return const SizedBox.shrink();
    final warn = (strikes ?? 0) > 0;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
        children: [
          Icon(warn ? Icons.warning_amber_rounded : Icons.person_outline, size: 17, color: warn ? Colors.orange.shade800 : AppColors.textMuted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              context.trf('Buyer record: {completed} completed orders • {strikes} violations', {
                'completed': completed ?? 0,
                'strikes': strikes ?? 0,
              }),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: warn ? Colors.orange.shade900 : AppColors.textMuted,
              ),
            ),
          ),
        ],
          ),
          const SizedBox(height: 4),
          RatingSummaryLine(summary: order.buyerRating, who: 'Buyer rating'),
        ],
      ),
    );
  }

  /// One order as a dropdown: number, status, crop, buyer and total always
  /// show; delivery, chat and the next steps show when open.
  Widget _buildOrderCard(BuildContext cardContext, FarmerOrderModel order, {required bool open}) {
    final buyer = order.buyerDisplayName;
    final estimate = _ctl.deliveryEstimateFor(order);
    // A full-size (48 px) button. With a large Font Size it gets its own line.
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final messageButton = TextButton.icon(
      onPressed: () => _messageBuyer(order),
      icon: const Icon(Icons.chat_bubble_outline, size: 18, color: _primaryGreen),
      label: const TrText(
        'Message buyer',
        style: TextStyle(fontSize: 13, color: _primaryGreen, fontWeight: FontWeight.bold),
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: AppTheme.cardBox(),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _toggleOrder(cardContext, order, open),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: OrderNumberBadge(label: order.displayId, color: _darkGreen),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 3,
                      child: Align(alignment: Alignment.centerRight, child: _statusChip(order)),
                    ),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(Icons.expand_more, color: _darkGreen),
                    ),
                  ],
                ),
                if (order.createdAt != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TrText(
                      _dateTime.format(order.createdAt!),
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                  ),
                const SizedBox(height: 8),
                if (order.items.isEmpty)
                  TrText(
                    'Crop not specified',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textMuted),
                  )
                else
                  for (final item in order.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Row(
                        children: [
                          // Same crop icon as the crop list and the marketplace.
                          if (item.cropName != null) ...[
                            CropPicture(names: [item.cropName!], size: 48, radius: 14),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: TrText(
                              _itemLine(item),
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text),
                            ),
                          ),
                        ],
                      ),
                    ),
                if (open && order.farmName != null)
                  TrText('Farm: ${order.farmName}', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                if (open) const Divider(height: 20) else const SizedBox(height: 6),
                Row(
                  children: [
                    const RoleBadge(style: ChatRoleStyle.buyer),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TrText(
                        buyer ?? 'Buyer name not provided',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: buyer != null ? AppColors.text : AppColors.grey,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TrText(
                      order.totalPayment != null ? _peso.format(order.totalPayment) : 'Total not set',
                      style: TextStyle(
                        fontSize: order.totalPayment != null ? 17 : 12,
                        fontWeight: FontWeight.w900,
                        color: order.totalPayment != null ? _primaryGreen : AppColors.grey,
                      ),
                    ),
                  ],
                ),
                // A closed order still says when it waits for the farmer.
                if (!open && _needsFarmer(order)) ...[
                  const SizedBox(height: 6),
                  const Row(
                    children: [
                      Icon(Icons.touch_app_outlined, size: 16, color: Color(0xFFA33B00)),
                      SizedBox(width: 6),
                      Expanded(
                        child: TrText(
                          'Needs your action. Tap to open.',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFFA33B00)),
                        ),
                      ),
                    ],
                  ),
                ],
                if (open) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.local_shipping_outlined, size: 14, color: AppColors.grey),
                    const SizedBox(width: 4),
                    Expanded(
                      child: TrText(
                        [
                          order.deliveryStatusLabel,
                          if (order.deliveryDate != null)
                            DateFormat('MMM d').format(order.deliveryDate!)
                          else if (order.deliveryDateRaw != null)
                            order.deliveryDateRaw!,
                        ].join(' • '),
                        style: TextStyle(fontSize: 12, color: AppColors.text),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (order.canMessageBuyer && !largeText) messageButton,
                  ],
                ),
                if (order.canMessageBuyer && largeText) Align(alignment: Alignment.centerRight, child: messageButton),
                // v3: the deal, and what the farmer can do next.
                if (order.isV3) _v3Section(order),
                // No delivery date picked: the same kind of estimate the buyer sees.
                if (estimate != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 18, top: 2),
                    child: TrText(
                      'Estimated delivery: ${estimate.label}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _darkGreen),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => showFarmerOrderDetailSheet(context, order, estimate: estimate),
                      child: const TrText('Full details', style: TextStyle(color: _darkGreen, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// True when the farmer's [order] mentions every word of [query]: order
/// number, crop, buyer, business, farm or delivery company.
bool _farmerOrderMatches(FarmerOrderModel order, String query) {
  if (query.trim().isEmpty) return true;
  return matchesAllWords(query, [
    order.displayId,
    '#${order.orderId}',
    order.listingTitle,
    for (final item in order.items) item.cropName,
    order.buyerName,
    order.businessName,
    order.farmName,
    order.moverName,
    order.statusLabel,
  ]);
}

Widget _statusChip(FarmerOrderModel order) {
  final colors = orderStatusColors(order.statusGroup);
  return OrderStatusTag(label: order.statusLabel, color: colors.fg, background: colors.bg);
}

/// Opens the chat with the buyer of [order] (only when the server sent the
/// buyer's account).
void _openBuyerChat(BuildContext context, FarmerOrderModel order) {
  final id = order.buyerId;
  if (id == null || id.isEmpty) return;
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => FarmerChatScreen(
        recipientId: id,
        recipientName: order.buyerDisplayName ?? 'Buyer',
      ),
    ),
  );
}

Widget _detailRow(String label, String value, {bool muted = false}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: TrText(label, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
        ),
        Expanded(
          child: TrText(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: muted ? AppColors.grey : AppColors.text,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Opens the details of [order] in a bottom sheet. Used by the order cards
/// and when the farmer taps an order notification. [estimate] is shown when
/// the buyer picked no delivery date (see
/// [FarmerOrdersController.deliveryEstimateFor]).
Future<void> showFarmerOrderDetailSheet(BuildContext context, FarmerOrderModel order, {DeliveryEstimate? estimate}) {
  final buyer = order.buyerDisplayName;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: OrderNumberBadge(label: order.displayId, color: _darkGreen),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 3,
                      child: Align(alignment: Alignment.centerRight, child: _statusChip(order)),
                    ),
                  ],
                ),
                if (order.createdAt != null) ...[
                  const SizedBox(height: 4),
                  TrText(
                    'Placed ${_dateTime.format(order.createdAt!)}',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ],
                const Divider(height: 24),
                const TrText(
                  'ITEMS',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.grey, letterSpacing: 0.8),
                ),
                const SizedBox(height: 8),
                if (order.items.isEmpty)
                  const TrText('The server sent no crop details for this order.', style: TextStyle(color: AppColors.grey))
                else
                  for (final item in order.items) _buildItemRow(context, item),
                const Divider(height: 24),
                _detailRow(
                  'Total quantity',
                  order.quantityKg != null ? '${_kg.format(order.quantityKg)} kg' : 'Not set',
                  muted: order.quantityKg == null,
                ),
                _detailRow(
                  'Order total',
                  order.totalPayment != null ? _peso.format(order.totalPayment) : 'Not set',
                  muted: order.totalPayment == null,
                ),
                _detailRow('Buyer', buyer ?? 'Not provided', muted: buyer == null),
                if (order.farmName != null) _detailRow('Farm', order.farmName!),
                _detailRow('Delivery', order.deliveryStatusLabel, muted: order.deliveryStatus == null && !order.isV3),
                if (order.deliveryDateRaw == null && estimate != null) ...[
                  _detailRow('Estimated delivery', estimate.label),
                  Padding(
                    padding: const EdgeInsets.only(left: 110, bottom: 6),
                    child: Text(
                      [
                        context.tr(estimate.basis),
                        if (order.isV3 && estimate.onHarvestDay)
                          context.tr('You pick the exact day when you accept the order.'),
                      ].join(' '),
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                  ),
                ] else
                  _detailRow(
                    'Delivery date',
                    order.deliveryDate != null ? _date.format(order.deliveryDate!) : (order.deliveryDateRaw ?? 'Not set'),
                    muted: order.deliveryDateRaw == null,
                  ),
                const SizedBox(height: 12),

                // VIEW-ONLY NOTICE
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.soft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.edge),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, color: AppColors.grey, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TrText(
                          order.isV3
                              ? 'Answer new orders with Accept or Decline on the order card. The buyer pays when they receive the produce.'
                              : 'This order was placed the old way, before Accept and Decline. Its stock is already held for the buyer, '
                                  'so there is nothing to answer.',
                          style: TextStyle(fontSize: 12, color: AppColors.text, height: 1.3),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                if (order.canMessageBuyer)
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _primaryGreen,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        if (context.mounted) _openBuyerChat(context, order);
                      },
                      icon: const Icon(Icons.chat_bubble_outline),
                      label: const TrText('Message Buyer', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                  )
                else
                  TrText(
                    'Messaging isn\'t available for this order because the server didn\'t send the buyer\'s account.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget _buildItemRow(BuildContext context, FarmerOrderItem item) {
  final details = <String>[
    if (item.quantityKg != null) '${_kg.format(item.quantityKg)} kg',
    if (item.pricePerKg != null) '${_peso.format(item.pricePerKg)}/kg',
  ];
  final total = item.lineTotal;
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.cropName != null) ...[
          CropPicture(names: [item.cropName!], size: 44, radius: 13),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.cropName == null ? context.tr('Crop not specified') : context.cropName(item.cropName),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: item.cropName != null ? AppColors.text : AppColors.grey,
                ),
              ),
              TrText(
                details.isEmpty ? 'Quantity not set' : details.join(' × '),
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
        if (total != null)
          TrText(
            _peso.format(total),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _primaryGreen),
          ),
      ],
    ),
  );
}


/// "Decline this order?" with common reasons and an optional note. Pops the
/// reason ('' for none), or null to keep the order.
class _DeclineOrderDialog extends StatefulWidget {
  const _DeclineOrderDialog();

  @override
  State<_DeclineOrderDialog> createState() => _DeclineOrderDialogState();
}

class _DeclineOrderDialogState extends State<_DeclineOrderDialog> {
  static const List<String> _reasons = [
    'Not enough stock',
    'Crop is not ready yet',
    'Can\'t meet the delivery date',
    'Quality is not good enough',
  ];
  String? _picked;
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String get _reason {
    final note = _note.text.trim();
    if (_picked != null && note.isNotEmpty) return '$_picked. $note';
    return _picked ?? note;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const TrText('Decline this order?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TrText('The buyer is told the order was declined, with your reason. Nothing was held, so your stock stays the same.'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final r in _reasons)
                ChoiceChip(
                  label: TrText(r),
                  selected: _picked == r,
                  showCheckmark: false,
                  onSelected: (on) => setState(() => _picked = on ? r : null),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            inputFormatters: [CapitalizeInput.sentences],
            controller: _note,
            maxLength: 200,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: context.tr('Add a note for the buyer'),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const TrText('Keep order')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade600, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(context, _reason),
          child: const TrText('Decline'),
        ),
      ],
    );
  }
}

/// Asks for the Pickup Date before accepting, and shows the deal and the
/// buyer's record. Returns the chosen date, or null.
class _AcceptOrderDialog extends StatefulWidget {
  final FarmerOrderModel order;

  /// A Preorder's harvesting dates: the pickup date must be one of them.
  final ({DateTime start, DateTime end})? harvest;

  /// The estimated delivery the buyer sees; only its days can be picked.
  final DeliveryEstimate? estimate;

  const _AcceptOrderDialog({required this.order, this.harvest, this.estimate});

  @override
  State<_AcceptOrderDialog> createState() => _AcceptOrderDialogState();
}

class _AcceptOrderDialogState extends State<_AcceptOrderDialog> {
  /// Starts with the first day of the estimated delivery. Only a crop not
  /// harvested yet lets the farmer pick another one ([_picks]).
  late DateTime? _date = _harvestOver || (widget.order.isPreorder && widget.harvest == null) ? null : _range.first;

  /// The farmer picks the day of a Preorder, from its harvest days. A crop on
  /// sale is already harvested: its day is set by itself, 2–4 days after the
  /// order. (Also pickable while the crop's calendar isn't loaded.)
  bool get _picks =>
      widget.order.isPreorder || widget.harvest != null || widget.estimate == null || widget.estimate!.onHarvestDay;

  /// The only days that can be picked: a Preorder's harvest days still ahead,
  /// else the estimated delivery days. When those have passed (the order
  /// waited long), they are counted again from today.
  late final ({DateTime first, DateTime last}) _range = _daysToPick();

  ({DateTime first, DateTime last}) _daysToPick() {
    final today = DateUtils.dateOnly(DateTime.now());
    final harvest = widget.harvest;
    if (harvest != null) {
      return (first: harvest.start.isAfter(today) ? harvest.start : today, last: harvest.end);
    }
    // A Preorder whose harvest dates aren't loaded: the server checks the day.
    if (widget.order.isPreorder) return (first: today, last: today.add(const Duration(days: 365)));
    var days = widget.estimate ?? DeliveryEstimate.after(widget.order.createdAt ?? today);
    if (days.isPastDue(now: today)) days = DeliveryEstimate.after(today);
    return (first: days.from.isBefore(today) ? today : days.from, last: days.to);
  }

  /// The harvest is over: no day is left to pick.
  bool get _harvestOver => widget.harvest != null && _range.last.isBefore(_range.first);

  Future<void> _pickDate() async {
    if (_harvestOver) return;
    final range = _range;
    final current = _date;
    final initial = current != null && !current.isBefore(range.first) && !current.isAfter(range.last) ? current : range.first;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: range.first,
      lastDate: range.last,
      helpText: context.tr(widget.harvest == null ? 'Estimated delivery' : 'Delivery date (harvest days)'),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final who = switch (o.fulfilment) {
      'buyer_pickup' => 'The buyer collects it at your farm on this day.',
      'farmer_delivers' => 'You deliver it to the buyer on this day.',
      _ => 'On this day a logistics company collects it at your farm and delivers it to the buyer.',
    };
    return AlertDialog(
      title: const TrText('Accept this order?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              if (o.quantityKg != null) '${o.quantityKg!.toStringAsFixed(o.quantityKg! % 1 == 0 ? 0 : 1)} kg',
              if (o.agreedPricePerKg != null) '${_peso.format(o.agreedPricePerKg)}/kg',
              if (o.produceTotal != null) '= ${_peso.format(o.produceTotal)}',
            ].join(' '),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          TrText(
            'The stock is held for this buyer once you accept. They pay when they receive it.',
            style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
          if (o.buyerStrikes != null || o.buyerCompletedOrders != null) ...[
            const SizedBox(height: 10),
            Text(
              context.trf('Buyer record: {completed} completed orders • {strikes} violations', {
                'completed': o.buyerCompletedOrders ?? 0,
                'strikes': o.buyerStrikes ?? 0,
              }),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: (o.buyerStrikes ?? 0) > 0 ? Colors.orange.shade900 : AppColors.text,
              ),
            ),
          ],
          const SizedBox(height: 14),
          const TrText('Delivery date', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          TrText(who, style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
          if (o.isPreorder)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TrText(
                widget.harvest == null
                    ? 'This is a Preorder: choose a day inside your harvesting dates.'
                    : _harvestOver
                        ? 'The harvesting dates ({start} – {end}) have passed. Update the crop calendar, or decline this order.'
                        : 'This is a Preorder: choose a delivery date between {start} and {end}, your harvesting dates.',
                values: {
                  if (widget.harvest != null) 'start': DateFormat('MMM d').format(widget.harvest!.start),
                  if (widget.harvest != null) 'end': DateFormat('MMM d, y').format(widget.harvest!.end),
                },
                style: TextStyle(fontSize: 12.5, color: _harvestOver ? Colors.red.shade700 : AppColors.ink(Colors.orange.shade800)),
              ),
            ),
          if (!o.isPreorder && _picks)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TrText(
                'Choose one of the estimated delivery days: {days}',
                values: {'days': context.tr(DeliveryEstimate(from: _range.first, to: _range.last).label)},
                style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.orange.shade800)),
              ),
            ),
          const SizedBox(height: 8),
          if (!_picks) ...[
            Row(
              children: [
                const Icon(Icons.event_available_outlined, size: 20, color: _darkGreen),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    DateFormat('EEE, MMM d, y').format(_date!),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            TrText(
              'Set automatically, because this crop is already harvested.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
          ] else
          OutlinedButton.icon(
            onPressed: _harvestOver ? null : _pickDate,
            icon: const Icon(Icons.event_outlined),
            label: Text(
              _date == null ? context.tr('Choose the delivery date') : DateFormat('EEE, MMM d, y').format(_date!),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: _darkGreen,
              minimumSize: const Size(48, 46),
              side: const BorderSide(color: _primaryGreen),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const TrText('Cancel')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: _primaryGreen, foregroundColor: Colors.white),
          onPressed: _date == null ? null : () => Navigator.pop(context, _date),
          child: const TrText('Accept'),
        ),
      ],
    );
  }
}
