import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/farmer_listing_model.dart';
import '../../models/farmer_order_model.dart';
import '../../services/farmer_service.dart';
import '../../services/listing_management_service.dart' show ListingCalendar;
import '../../utils/crop_icons.dart';
import '../../utils/delivery_estimate.dart' show DeliveryEstimate;
import 'farmer_chat_screen.dart';
import '../../localization/app_phrases.dart';
import '../../services/farmer_order_auto_reply.dart';
import '../../services/order_decisions.dart';

const Color _primaryGreen = Color(0xFF4CAF50);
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
      return (fg: Colors.amber.shade900, bg: Colors.amber.shade50);
    case OrderStatusGroup.delivered:
      return (fg: _darkGreen, bg: _lightGreenBg);
    case OrderStatusGroup.cancelled:
      return (fg: Colors.red.shade700, bg: Colors.red.shade50);
    case OrderStatusGroup.other:
      return (fg: Colors.grey.shade700, bg: Colors.grey.shade200);
  }
}

/// The farmer's orders, shared by the Home summary and the Orders tab so
/// both always show the same data. Also remembers (per farmer, on the phone)
/// the newest order the farmer has seen, to tell which orders are new.
class FarmerOrdersController extends ChangeNotifier {
  FarmerOrdersController({FarmerService? service}) : _service = service ?? FarmerService();

  static const int pageSize = 50;

  final FarmerService _service;

  /// Orders as the server sent them, and as shown (typed crops renamed).
  List<FarmerOrderModel> _raw = const [];
  List<FarmerOrderModel> _orders = const [];

  /// Typed crops ("Other" type) by crop id: the type orders name, and the
  /// farmer's own name for the crop. Set from the listings.
  Map<String, ({String type, String name})> _typedCrops = const {};

  /// Crop calendars loaded on Home, by crop id: the harvest start (null
  /// when not set) and whether any season date is set. For the estimated
  /// delivery of open orders.
  Map<String, ({DateTime? harvestStart, bool scheduled})> _harvests = const {};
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

  /// Keeps [_raw] and the shown [orders] in step.
  void _setOrders(List<FarmerOrderModel> raw) {
    _raw = List.unmodifiable(raw);
    _orders = List.unmodifiable(_raw.map(_named));
  }

  FarmerOrderModel _named(FarmerOrderModel order) {
    final typed = order.cropId == null ? null : _typedCrops[order.cropId];
    return typed == null ? order : order.withCropName(typed.type, typed.name);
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
    _setOrders(_raw);
    _notify();
  }

  /// Takes the harvest dates of the crop calendars loaded on Home (by
  /// listing id), for [deliveryEstimateFor]. Call whenever calendars load.
  void useCropCalendars(Iterable<FarmerListingModel> listings, Map<String, ListingCalendar> calendars) {
    final harvests = <String, ({DateTime? harvestStart, bool scheduled})>{};
    for (final l in listings) {
      final c = calendars[l.listingId];
      if (l.cropId == null || c == null) continue;
      harvests[l.cropId!] = (
        harvestStart: c.harvestingStart,
        scheduled: c.landPreparationStart != null || c.plantingStart != null || c.harvestingStart != null,
      );
    }
    if (mapEquals(harvests, _harvests)) return;
    _harvests = harvests;
    _notify();
  }

  /// When an open order with no delivery date should arrive, counted like
  /// the buyer's estimate: 2–4 days after the later of the order date and
  /// the crop's harvest start. Null when the order isn't open, the buyer
  /// picked a date, the crop's calendar isn't loaded, or the crop is still
  /// growing with no harvest date (then nobody knows yet).
  DeliveryEstimate? deliveryEstimateFor(FarmerOrderModel order, {DateTime? now}) {
    if (order.statusGroup != OrderStatusGroup.open || order.deliveryDateRaw != null) return null;
    final crop = order.cropId == null ? null : _harvests[order.cropId];
    if (crop == null) return null;
    final harvest = crop.harvestStart == null ? null : DateUtils.dateOnly(crop.harvestStart!);
    if (harvest == null && crop.scheduled) return null;
    final placed = DateUtils.dateOnly(order.createdAt ?? now ?? DateTime.now());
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

    final result = await _service.fetchFarmerOrdersResult(limit: max(pageSize, _orders.length));
    if (_disposed || gen != _generation) return;

    _isLoading = false;
    _isLoadingMore = false;
    _error = result.error;
    if (result.error == null) {
      _setOrders(result.page.results);
      _next = result.page.next;
      _skippedRows = result.skipped;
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
        : await _service.fetchFarmerOrdersResult(limit: pageSize, offset: _orders.length);
    if (_disposed || gen != _generation) return null;

    _isLoadingMore = false;
    if (result.error == null) {
      final known = {for (final o in _raw) if (o.orderId.isNotEmpty) o.orderId};
      _setOrders([
        ..._raw,
        ...result.page.results.where((o) => o.orderId.isEmpty || !known.contains(o.orderId)),
      ]);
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
    super.dispose();
  }
}

/// The tabs above the order list. New, Accepted and Declined use the
/// farmer's answers saved on this phone (the server has no accept/decline).
enum _OrderFilter {
  all('All', 'No orders here.'),
  fresh('New', 'No new orders. Every open order has your answer.'),
  accepted('Accepted', 'No accepted orders yet.'),
  declined('Declined', 'No declined orders waiting for the buyer to cancel.'),
  delivered('Delivered', 'No delivered orders yet.'),
  cancelled('Cancelled', 'No cancelled orders.');

  const _OrderFilter(this.label, this.emptyText);
  final String label;
  final String emptyText;

  bool matches(FarmerOrderModel o) {
    final group = o.statusGroup;
    final decision = FarmerOrderDecisions.instance.forOrder(o.orderId)?.decision;
    switch (this) {
      case _OrderFilter.all:
        return true;
      case _OrderFilter.fresh:
        return group == OrderStatusGroup.open && decision == null && !_onATrip(o);
      case _OrderFilter.accepted:
        // A trip planned by the delivery company means the order goes ahead.
        return group == OrderStatusGroup.open &&
            (decision == OrderDecision.accepted || (decision == null && _onATrip(o)));
      case _OrderFilter.declined:
        return group == OrderStatusGroup.open && decision == OrderDecision.declined;
      case _OrderFilter.delivered:
        return group == OrderStatusGroup.delivered;
      case _OrderFilter.cancelled:
        return group == OrderStatusGroup.cancelled;
    }
  }

  /// Already on a delivery trip (planned or on the road).
  static bool _onATrip(FarmerOrderModel o) {
    final delivery = (o.deliveryStatus ?? '').toLowerCase();
    return delivery.isNotEmpty && delivery != 'awaiting_trip' && delivery != 'reserved';
  }
}

/// Buyer reservations and orders, view only: the backend gives farmers no
/// way to accept, reject or fulfil orders.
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
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const TrText(
          'Buyer Reservations & Orders',
          style: TextStyle(color: Colors.black87, fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      body: AnimatedBuilder(
        // The farmer's answers move orders between New, Accepted and Declined.
        animation: Listenable.merge([_ctl, FarmerOrderDecisions.instance]),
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
            ChoiceChip(
              avatar: f == _OrderFilter.fresh && _filter != f && _ctl.orders.any(f.matches)
                  ? const Icon(Icons.circle, size: 10, color: Color(0xFFF57C00))
                  : null,
              label: Text('${context.tr(f.label)} (${_ctl.orders.where(f.matches).length})'),
              selected: _filter == f,
              onSelected: (_) => setState(() => _filter = f),
              selectedColor: _lightGreenBg,
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: _filter == f ? _darkGreen : Colors.black54,
              ),
              side: BorderSide(color: _filter == f ? _primaryGreen : Colors.grey.shade300),
              showCheckmark: false,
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
          const TrText(
            'Couldn\'t load your orders',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
          ),
          const SizedBox(height: 6),
          TrText(
            _ctl.error!,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _primaryGreen,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
      return _scrollableMessage(const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shopping_bag_outlined, color: Colors.grey, size: 56),
          SizedBox(height: 12),
          TrText(
            'No buyer reservations yet',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
          ),
          SizedBox(height: 6),
          TrText(
            'When commercial buyers reserve your published produce, their orders will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
        ],
      ));
    }

    final visible = orders.where(_filter.matches).toList();

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
      children: [
        if (_ctl.error != null) _buildStaleBanner(_ctl.error!),
        if (_ctl.skippedRows > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TrText(
              '${_ctl.skippedRows} order(s) from the server couldn\'t be read and are not shown.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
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
                  _filter.emptyText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.black54),
                ),
                TextButton(
                  onPressed: () => setState(() => _filter = _OrderFilter.all),
                  child: const TrText('Show all orders', style: TextStyle(color: _darkGreen)),
                ),
              ],
            ),
          )
        else
          ...visible.map(_buildOrderCard),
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
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
      decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: Colors.amber.shade900),
          const SizedBox(width: 8),
          Expanded(
            child: TrText(
              '$message Showing your last loaded orders.',
              style: TextStyle(fontSize: 12, color: Colors.amber.shade900),
            ),
          ),
          TextButton(onPressed: _ctl.isLoading ? null : _ctl.reload, child: const TrText('Retry')),
        ],
      ),
    );
  }

  String _itemLine(FarmerOrderItem item) {
    final parts = <String>[
      item.cropName ?? 'Crop not specified',
      if (item.quantityKg != null) '${_kg.format(item.quantityKg)} kg',
    ];
    return parts.join(' — ');
  }

  /// Open, not yet on a delivery trip, and the buyer can be messaged.
  bool _canDecide(FarmerOrderModel order) {
    final delivery = (order.deliveryStatus ?? '').toLowerCase();
    return order.statusGroup == OrderStatusGroup.open &&
        order.canMessageBuyer &&
        (delivery.isEmpty || delivery == 'awaiting_trip' || delivery == 'reserved');
  }

  /// Accept / Decline buttons, or what the farmer already answered.
  Widget _decisionRow(FarmerOrderModel order) {
    final decisions = FarmerOrderDecisions.instance;
    return ListenableBuilder(
      listenable: decisions,
      builder: (context, _) {
        final info = decisions.forOrder(order.orderId);
        if (info != null) {
          final accepted = info.decision == OrderDecision.accepted;
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(accepted ? Icons.check_circle : Icons.cancel, size: 18, color: accepted ? _primaryGreen : Colors.red.shade600),
                const SizedBox(width: 6),
                Expanded(
                  child: TrText(
                    accepted ? 'You accepted this order. The buyer was told.' : 'You declined this order. The buyer was asked to cancel it.',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: accepted ? _darkGreen : Colors.red.shade700),
                  ),
                ),
              ],
            ),
          );
        }
        final busy = decisions.isSending(order.orderId);
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : () => _decline(order),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red.shade700,
                    side: BorderSide(color: Colors.red.shade200),
                    minimumSize: const Size(48, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const TrText('Decline', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: busy ? null : () => _accept(order),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primaryGreen,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size(48, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const TrText('Accept', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _decisionSnack(String text, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: TrText(text), backgroundColor: error ? Colors.red.shade700 : null));
  }

  Future<void> _accept(FarmerOrderModel order) async {
    final problem = await FarmerOrderDecisions.instance.decide(order, OrderDecision.accepted);
    if (!mounted) return;
    _decisionSnack(problem ?? 'Order accepted. The buyer was told in chat.', error: problem != null);
  }

  Future<void> _decline(FarmerOrderModel order) async {
    final reason = await showDialog<String>(context: context, builder: (_) => const _DeclineOrderDialog());
    if (reason == null || !mounted) return;
    final problem = await FarmerOrderDecisions.instance.decide(order, OrderDecision.declined, reason: reason);
    if (!mounted) return;
    _decisionSnack(
      problem ?? 'Order declined. The buyer was asked to cancel it, which returns the stock to your listing.',
      error: problem != null,
    );
  }

  Widget _buildOrderCard(FarmerOrderModel order) {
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
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 6, offset: const Offset(0, 2)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => showFarmerOrderDetailSheet(context, order, estimate: estimate),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TrText(
                        [
                          order.displayId,
                          if (order.createdAt != null) _dateTime.format(order.createdAt!),
                        ].join(' • '),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _statusChip(order),
                  ],
                ),
                const SizedBox(height: 8),
                if (order.items.isEmpty)
                  const TrText(
                    'Crop not specified',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.black54),
                  )
                else
                  for (final item in order.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Row(
                        children: [
                          // Same crop icon as the crop list and the marketplace.
                          if (item.cropName != null) ...[
                            CropIconBox(icon: CropIcons.cropIconFor(item.cropName!), size: 26, radius: 7),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: TrText(
                              _itemLine(item),
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.black87),
                            ),
                          ),
                        ],
                      ),
                    ),
                if (order.farmName != null)
                  TrText('Farm: ${order.farmName}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                const Divider(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: TrText(
                        buyer ?? 'Buyer name not provided',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: buyer != null ? Colors.black87 : Colors.grey,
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
                        color: order.totalPayment != null ? _primaryGreen : Colors.grey,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.local_shipping_outlined, size: 14, color: Colors.grey),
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
                        style: const TextStyle(fontSize: 12, color: Colors.black87),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (order.canMessageBuyer && !largeText) messageButton,
                  ],
                ),
                if (order.canMessageBuyer && largeText) Align(alignment: Alignment.centerRight, child: messageButton),
                // Accept / Decline while the order waits for a delivery trip.
                if (_canDecide(order)) _decisionRow(order),
                // No delivery date picked: the same kind of estimate the buyer sees.
                if (estimate != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 18, top: 2),
                    child: TrText(
                      'Estimated delivery: ${estimate.label}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _darkGreen),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _statusChip(FarmerOrderModel order, {double fontSize = 10}) {
  final colors = orderStatusColors(order.statusGroup);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: colors.bg, borderRadius: BorderRadius.circular(8)),
    child: TrText(
      order.statusLabel.toUpperCase(),
      style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.bold, color: colors.fg),
    ),
  );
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
          child: TrText(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        ),
        Expanded(
          child: TrText(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: muted ? Colors.grey : Colors.black87,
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
                      child: TrText(
                        order.displayId,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    _statusChip(order, fontSize: 12),
                  ],
                ),
                if (order.createdAt != null) ...[
                  const SizedBox(height: 4),
                  TrText(
                    'Placed ${_dateTime.format(order.createdAt!)}',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                ],
                const Divider(height: 24),
                const TrText(
                  'ITEMS',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.8),
                ),
                const SizedBox(height: 8),
                if (order.items.isEmpty)
                  const TrText('The server sent no crop details for this order.', style: TextStyle(color: Colors.grey))
                else
                  for (final item in order.items) _buildItemRow(item),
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
                _detailRow('Delivery', order.deliveryStatusLabel, muted: order.deliveryStatus == null),
                if (order.deliveryDateRaw == null && estimate != null) ...[
                  _detailRow('Estimated delivery', estimate.label),
                  Padding(
                    padding: const EdgeInsets.only(left: 110, bottom: 6),
                    child: TrText(
                      '${estimate.basis} The buyer picked no delivery date.',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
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
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline, color: Colors.grey, size: 20),
                      SizedBox(width: 10),
                      Expanded(
                        child: TrText(
                          'Orders are reserved directly by buyers. There is no manual accept/reject step: '
                          'this screen is view only.',
                          style: TextStyle(fontSize: 12, color: Colors.black87, height: 1.3),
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
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget _buildItemRow(FarmerOrderItem item) {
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
          CropIconBox(icon: CropIcons.cropIconFor(item.cropName!), size: 36),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TrText(
                item.cropName ?? 'Crop not specified',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: item.cropName != null ? Colors.black87 : Colors.grey,
                ),
              ),
              TrText(
                details.isEmpty ? 'Quantity not set' : details.join(' × '),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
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
          const TrText(
            'The buyer gets a chat message asking them to cancel the order. Only the buyer can cancel it, '
            'and cancelling returns the stock to your listing.',
          ),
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
            controller: _note,
            maxLength: 200,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: context.tr('Add a note for the buyer'),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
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
