import 'package:flutter/material.dart';
import '../widgets/chat/chat_widgets.dart' show ChatDirectory;
import '../models/buyer_order.dart';
import '../services/buyer_order_service.dart';

/// The bulk buyer's real orders, loaded from the business order API.
class OrderProvider with ChangeNotifier {
  OrderProvider({BuyerOrderService? service}) : _service = service ?? BuyerOrderService.instance;

  final BuyerOrderService _service;

  List<BuyerOrder> _orders = const [];
  bool _isLoading = false;
  bool _hasLoaded = false;
  String? _error;
  bool _needsLogin = false;
  final Set<int> _cancelling = {};

  Future<void>? _inFlight;

  /// A forced reload waiting for [_inFlight] to finish.
  Future<void>? _queuedRefresh;

  /// Bumped by [clear] so a request started by a previous session cannot
  /// write its result into the next one.
  int _generation = 0;

  /// The same list object until the next successful load, so listeners can
  /// tell a new list from a plain notify (see BuyerOrderWatcher).
  List<BuyerOrder> get orders => _orders;
  bool get isLoading => _isLoading;

  /// The loaded order with this id, or null.
  BuyerOrder? orderById(int id) => _orders.where((o) => o.id == id).firstOrNull;

  /// True once a load finished (successfully or not).
  bool get hasLoaded => _hasLoaded;

  /// Message of the last failed load, null after a successful one.
  String? get error => _error;

  /// The last load failed because the session expired.
  bool get needsLogin => _needsLogin;

  bool isCancelling(BuyerOrder order) => order.id != null && _cancelling.contains(order.id);

  /// Loads orders once; later calls do nothing unless [force] is set.
  Future<void> load({bool force = false}) {
    final running = _inFlight;
    if (running != null) {
      if (!force) return running;
      // The running request may have started before an order was placed or
      // cancelled, so a forced refresh fetches again once it finishes.
      final queuedAlready = _queuedRefresh;
      if (queuedAlready != null) return queuedAlready;
      final generation = _generation;
      late final Future<void> queued;
      queued = running.then((_) async {
        if (identical(_queuedRefresh, queued)) _queuedRefresh = null;
        if (generation == _generation) await load(force: true);
      });
      _queuedRefresh = queued;
      return queued;
    }
    if (_hasLoaded && !force) return Future.value();
    late final Future<void> tracked;
    tracked = _fetch().whenComplete(() {
      if (identical(_inFlight, tracked)) _inFlight = null;
    });
    _inFlight = tracked;
    return tracked;
  }

  Future<void> refresh() => load(force: true);

  Future<void> _fetch() async {
    final generation = _generation;
    _isLoading = true;
    notifyListeners();

    BuyerResult<List<BuyerOrder>> result;
    try {
      result = await _service.fetchOrders();
    } catch (e) {
      debugPrint('Loading buyer orders failed: $e');
      result = const BuyerResult(success: false, message: 'Something went wrong while loading your orders.');
    }
    if (generation != _generation) return;

    if (result.success) {
      _orders = List.unmodifiable(result.data ?? const <BuyerOrder>[]);
      // Chats show a logistics company's name, not only its manager's.
      for (final o in _orders) {
        ChatDirectory.rememberCompany(o.moverUserId, o.moverName);
      }
      _error = null;
      _needsLogin = false;
    } else {
      _error = result.message;
      _needsLogin = result.authExpired;
    }
    _isLoading = false;
    _hasLoaded = true;
    notifyListeners();
  }

  /// Cancels [order] on the server and reloads the list. Returns the message
  /// to show (the server's on failure).
  Future<({bool success, bool authExpired, String message})> cancel(BuyerOrder order) async {
    final id = order.id;
    if (id == null) {
      return (success: false, authExpired: false, message: 'This order has no number the server can cancel.');
    }
    if (_cancelling.contains(id)) {
      return (success: false, authExpired: false, message: 'Cancellation already in progress.');
    }
    final generation = _generation;
    _cancelling.add(id);
    notifyListeners();

    // v3 Orders are withdrawn; old orders are cancelled.
    final result = order.isV3
        ? await _service.withdrawOrder(id).then(
              (r) => (success: r.success, authExpired: r.authExpired, message: r.message),
            )
        : await _service.cancelOrder(id).then(
              (r) => (success: r.success, authExpired: r.authExpired, message: r.message),
            );
    if (generation != _generation) {
      return (success: result.success, authExpired: result.authExpired, message: result.message);
    }
    _cancelling.remove(id);
    notifyListeners();

    if (result.success) await refresh();
    return (success: result.success, authExpired: result.authExpired, message: result.message);
  }

  /// Forgets everything (used on logout).
  void clear() {
    _generation++;
    _orders = const [];
    _isLoading = false;
    _hasLoaded = false;
    _error = null;
    _needsLogin = false;
    _cancelling.clear();
    _inFlight = null;
    _queuedRefresh = null;
    notifyListeners();
  }
}
