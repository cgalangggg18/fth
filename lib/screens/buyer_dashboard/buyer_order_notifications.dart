import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_order.dart';
import '../../models/notification_model.dart';
import '../../providers/order_provider.dart';
import '../../services/auth_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/notification_bell_button.dart';
import 'buyer_session.dart';
import 'harvest_alerts.dart' show openBuyerListing;
import 'marketplace_widgets.dart';
import 'order_tracking_screen.dart';
import 'buyer_header.dart';
import '../../localization/app_phrases.dart';

/// Orange and cream notification colours for bulk buyers.
const NotificationPalette buyerNotificationPalette = NotificationPalette(
  accent: BuyerColors.orange,
  dark: BuyerColors.orange,
  light: BuyerColors.cream,
  background: BuyerColors.cream,
);

/// The logged-in bulk buyer's account id, used to keep each account's
/// notifications apart on the phone: from the profile, or else from the
/// login token's `user_id` claim. Null when neither is known (then nothing
/// is stored on the phone).
String? buyerAccountId() {
  final user = AuthService.currentUserData;
  final id = user?['user_id'] ?? user?['id'];
  final text = id?.toString().trim();
  if (text != null && text.isNotEmpty) return text;
  return _userIdFromToken(AuthService.authenticatedHeaders['Authorization']);
}

/// Reads `user_id` from the middle part of a `Bearer <JWT>` header.
String? _userIdFromToken(String? header) {
  if (header == null || !header.startsWith('Bearer ')) return null;
  final parts = header.substring('Bearer '.length).split('.');
  if (parts.length != 3) return null;
  try {
    final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    final id = payload is Map ? payload['user_id'] : null;
    final text = id?.toString().trim();
    return (text == null || text.isEmpty) ? null : text;
  } catch (_) {
    return null;
  }
}

/// Opens what a notification is about: for an order update, the screens on
/// top of the dashboard close, the dashboard switches to the Orders tab and
/// the order opens in a sheet; an "On sale now" alert opens the crop's
/// listing.
Future<void> openBuyerOrderAlert(BuildContext context, NotificationModel alert) async {
  // The navigator's context stays mounted. The bell's own context may not:
  // the Browse tab's app bar goes away when the Orders tab is shown.
  final navigatorContext = Navigator.of(context, rootNavigator: true).context;
  // "On sale now" alerts open the crop's listing instead.
  if (alert.opensListing) {
    await openBuyerListing(navigatorContext, alert.listingId!);
    return;
  }
  // Back on the dashboard first, so closing the sheet ("See all orders")
  // shows the Orders tab, not the screen the buyer was on.
  BuyerSession.showDashboardTab(navigatorContext, BuyerSession.ordersTab);
  final id = int.tryParse(alert.orderId ?? '');
  if (id != null) await showBuyerOrderSheet(navigatorContext, id);
}

/// The bulk buyer's notification bell with its unread badge.
class BuyerNotificationBell extends StatelessWidget {
  const BuyerNotificationBell({super.key});

  @override
  Widget build(BuildContext context) {
    final service = NotificationService.buyer;
    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        final unread = service.unreadCount;
        return BuyerHeaderButton(
          icon: unread > 0 ? Icons.notifications_active_outlined : Icons.notifications_none_rounded,
          tooltip: context.tr('Notifications'),
          count: unread,
          onPressed: () => NotificationBellButton.openList(
            context,
            service: service,
            palette: buyerNotificationPalette,
            onAlertSelected: (alert) => openBuyerOrderAlert(context, alert),
          ),
        );
      },
    );
  }
}

/// Keeps the bulk buyer's order notifications up to date while the
/// dashboard is open: loads the orders when it opens, when the app comes
/// back to the foreground and every 60 seconds, turns order changes into
/// notifications and shows a SnackBar for new ones.
///
/// The backend has no notification feed, so changes are found by comparing
/// each order list with the statuses seen last time (see
/// [NotificationService.trackBuyerOrders]). Order lists loaded elsewhere
/// (pull to refresh, after placing or cancelling an order) are compared too.
class BuyerOrderWatcher extends StatefulWidget {
  final Widget child;

  const BuyerOrderWatcher({super.key, required this.child});

  @override
  State<BuyerOrderWatcher> createState() => _BuyerOrderWatcherState();
}

class _BuyerOrderWatcherState extends State<BuyerOrderWatcher> with WidgetsBindingObserver {
  static const Duration _refreshEvery = Duration(seconds: 60);

  final NotificationService _service = NotificationService.buyer;
  late final OrderProvider _orders;
  Timer? _timer;

  /// The order list compared last, so the same list isn't compared twice.
  List<BuyerOrder>? _lastTracked;

  @override
  void initState() {
    super.initState();
    _orders = Provider.of<OrderProvider>(context, listen: false);
    WidgetsBinding.instance.addObserver(this);
    _orders.addListener(_onOrdersChanged);
    _service.refreshHandler = _refresh;
    // Stored updates first, so the badge shows them before the orders load.
    _service.attachUser(buyerAccountId());
    // After the first frame: loading orders notifies the order screens,
    // which must not happen while they are being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onOrdersChanged(); // orders may already be loaded
      _refresh();
    });
    _startTimer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _orders.removeListener(_onOrdersChanged);
    _timer?.cancel();
    // Method tear-offs of the same object compare equal.
    if (_service.refreshHandler == _refresh) _service.refreshHandler = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _startTimer();
    } else if (state == AppLifecycleState.paused) {
      // Don't poll the server while the app is in the background.
      _timer?.cancel();
      _timer = null;
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_refreshEvery, (_) => _refresh());
  }

  /// Reloads the orders; [_onOrdersChanged] then looks for changes.
  Future<void> _refresh() async {
    // Nothing to load once the buyer has logged out.
    if (!mounted || !AuthService.isAuthenticated) return;
    await _orders.refresh();
  }

  void _onOrdersChanged() {
    if (!mounted || _orders.isLoading || !_orders.hasLoaded) return;
    if (_orders.error != null) {
      _service.setSourceError(NotificationService.sourceOrders, 'Couldn\'t load your orders.');
      return;
    }
    final orders = _orders.orders;
    if (identical(orders, _lastTracked)) return;
    _lastTracked = orders;
    _track(orders);
  }

  Future<void> _track(List<BuyerOrder> orders) async {
    final fresh = await _service.trackBuyerOrders(buyerAccountId(), orders);
    if (!mounted) return;
    showNewAlertsSnackBar(
      context,
      fresh,
      service: _service,
      palette: buyerNotificationPalette,
      onOpen: (alert) => openBuyerOrderAlert(context, alert),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
