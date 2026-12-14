import 'package:flutter/foundation.dart' show ValueListenable, mapEquals;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_order.dart';
import '../../providers/order_provider.dart';
import '../../services/buyer_order_service.dart';
import '../../services/crop_service.dart' show CropService, MarketplaceException;
import '../../utils/crop_icons.dart';
import 'buy_again.dart';
import 'buyer_order_notifications.dart';
import 'buyer_session.dart';
import 'marketplace_widgets.dart';

/// The buyer's real orders from the business order API.
class OrderTrackingScreen extends StatefulWidget {
  /// True while this tab is visible; orders load the first time it is.
  final bool active;

  const OrderTrackingScreen({super.key, this.active = true});

  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.active) _loadAfterFrame();
  }

  @override
  void didUpdateWidget(covariant OrderTrackingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _loadAfterFrame();
  }

  void _loadAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Provider.of<OrderProvider>(context, listen: false).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<OrderProvider>(context);

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text('My Orders', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        actions: [
          const BuyerNotificationBell(),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh, color: Colors.orange),
            onPressed: provider.isLoading ? null : provider.refresh,
          ),
        ],
      ),
      body: RefreshIndicator(
        color: Colors.orange,
        onRefresh: provider.refresh,
        child: _buildBody(provider),
      ),
    );
  }

  Widget _buildBody(OrderProvider provider) {
    final orders = provider.orders;

    if (orders.isEmpty) {
      if (provider.isLoading || !provider.hasLoaded) {
        return const MarketplaceLoading(label: 'Loading your orders...');
      }
      if (provider.error != null) {
        return MarketplaceError(
          error: MarketplaceException(provider.error!, needsLogin: provider.needsLogin),
          onRetry: provider.refresh,
          title: 'Couldn\'t load your orders',
        );
      }
      return MarketplaceMessage(
        icon: Icons.shopping_bag_outlined,
        title: 'No orders yet',
        message: 'Orders you place from your cart will appear here. Pull down to refresh.',
        action: TextButton(
          onPressed: () => BuyerSession.requestedTab.value = BuyerSession.browseTab,
          child: const Text('Browse crops', style: TextStyle(color: Colors.orange)),
        ),
      );
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        if (provider.error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Icon(Icons.cloud_off_rounded, color: Colors.red[700], size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Couldn\'t refresh: ${provider.error}',
                    style: TextStyle(color: Colors.red[800], fontSize: 12.5),
                  ),
                ),
                TextButton(onPressed: provider.refresh, child: const Text('Retry')),
              ],
            ),
          ),
        for (final order in orders)
          _OrderCard(
            order: order,
            cancelling: provider.isCancelling(order),
            onCancel: () => _confirmCancelOrder(context, order),
          ),
      ],
    );
  }
}

/// Asks the buyer to confirm, cancels [order] on the server and shows the
/// result. Returns true when it was cancelled.
Future<bool> _confirmCancelOrder(BuildContext context, BuyerOrder order) async {
  final provider = Provider.of<OrderProvider>(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Cancel this order?'),
      content: Text(
        'Order ${order.displayCode}'
        '${order.title != null ? ' for ${orderDisplayName(order)}' : ''}'
        '${order.quantityKg != null ? ' (${BuyerFormat.kg(order.quantityKg!)})' : ''}'
        ' will be cancelled and the reserved stock released.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep order')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade600, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Cancel order'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;

  final result = await provider.cancel(order);
  if (!context.mounted) return result.success;
  if (result.authExpired) {
    await BuyerSession.showSessionExpired(context, message: result.message);
    return false;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.success ? null : Colors.red[700],
      ),
    );
  return result.success;
}

/// Opens one order in a bottom sheet, e.g. when the buyer taps an order
/// notification. Reloads the orders first when it isn't loaded yet.
Future<void> showBuyerOrderSheet(BuildContext context, int orderId) async {
  final provider = Provider.of<OrderProvider>(context, listen: false);
  if (provider.orderById(orderId) == null) await provider.refresh();
  if (!context.mounted) return;
  if (provider.orderById(orderId) == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(provider.error ?? 'Order #$orderId is no longer in your orders.')),
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: BuyerColors.cream,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheetContext) => SafeArea(
      child: Consumer<OrderProvider>(
        // Rebuilds when the order changes, e.g. after cancelling it here.
        builder: (sheetContext, provider, _) {
          final order = provider.orderById(orderId);
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 16),
                if (order == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('This order is no longer in your list.', textAlign: TextAlign.center),
                  )
                else
                  _OrderCard(
                    order: order,
                    cancelling: provider.isCancelling(order),
                    inSheet: true,
                    onCancel: () async {
                      final cancelled = await _confirmCancelOrder(sheetContext, order);
                      if (cancelled && sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('See all orders', style: TextStyle(color: BuyerColors.orange)),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _OrderCard extends StatelessWidget {
  final BuyerOrder order;
  final bool cancelling;
  final VoidCallback onCancel;

  /// Shown in the order sheet: "Buy again" closes the sheet first.
  final bool inSheet;

  const _OrderCard({required this.order, required this.cancelling, required this.onCancel, this.inSheet = false});

  static (Color, Color) _statusColors(String status) {
    const green = (Color(0xFF2E7D32), Color(0xFFE8F5E9));
    const orange = (Color(0xFFF57C00), Color(0xFFFFF3E0));
    const blue = (Color(0xFF1565C0), Color(0xFFE3F2FD));
    final red = (Colors.red.shade700, Colors.red.shade50);
    final grey = (Colors.grey.shade700, Colors.grey.shade200);

    if (const {'delivered', 'completed', 'fulfilled', 'received'}.contains(status)) return green;
    if (const {'reserved', 'pending', 'pending_confirmation', 'awaiting_confirmation', 'placed'}.contains(status)) {
      return orange;
    }
    if (status.contains('cancel') || const {'rejected', 'expired', 'failed', 'declined'}.contains(status)) return red;
    if (const {'confirmed', 'accepted', 'scheduled', 'packed', 'in_transit', 'shipped', 'out_for_delivery', 'dispatched'}
        .contains(status)) {
      return blue;
    }
    return grey;
  }

  @override
  Widget build(BuildContext context) {
    final (statusColor, statusBg) = _statusColors(order.status);
    // Orders carry no farmer name today: use the order's listing in the feed.
    final listing = findOrderListing(order, CropService.lastMarketplaceListings);
    final seller = [order.farmerName ?? listing?.farmerName, order.farmName ?? listing?.farmName]
        .whereType<String>()
        .toSet()
        .join(' • ');
    // "Onion" as the title and "White" under it, like the marketplace.
    final names = buyerOrderNames(order);

    final String deliveryDate;
    if (order.deliveryDate != null) {
      deliveryDate = BuyerFormat.date(order.deliveryDate!);
    } else {
      deliveryDate = order.deliveryDateText ?? 'Not set';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border(left: BorderSide(color: statusColor, width: 4)),
        boxShadow: [BoxShadow(color: Colors.grey.withValues(alpha: 0.1), spreadRadius: 1, blurRadius: 5)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Order ${order.displayCode}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: statusBg, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  order.statusLabel.toUpperCase(),
                  style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          if (order.createdAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Placed ${DateFormat('MMM d, yyyy • h:mm a').format(order.createdAt!)}',
                style: TextStyle(color: Colors.grey[600], fontSize: 12),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The crop's icon, the same one the marketplace and cart show.
              if (order.title != null || order.cropTypeName != null) ...[
                CropIconBox(icon: CropIcons.cropIconForAny([names.title, names.description]), size: 32, radius: 8),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      names.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    if (names.description != null)
                      Text(
                        names.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.grey[700], fontSize: 13),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (seller.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  Icon(Icons.person_outline, size: 14, color: Colors.grey[600]),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(seller, style: TextStyle(color: Colors.grey[600], fontSize: 12.5)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Flexible: with very large text the two sides wrap instead of overflowing.
              Flexible(
                child: Text(
                  order.quantityKg != null ? BuyerFormat.kg(order.quantityKg!) : 'Quantity not provided',
                  style: const TextStyle(fontSize: 14, color: Colors.black87),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  order.total != null ? BuyerFormat.peso(order.total!) : 'Total not provided',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: order.total != null ? 18 : 13,
                    fontWeight: FontWeight.bold,
                    color: order.total != null ? Colors.orange : Colors.grey[600],
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 22),
          _InfoRow(icon: Icons.event_outlined, label: 'Delivery date', value: deliveryDate),
          _DeliveryCompanyRow(order: order),
          if (order.deliveryStatus != null)
            _InfoRow(
              icon: Icons.route_outlined,
              label: 'Delivery status',
              value: BuyerOrder.humanize(order.deliveryStatus!),
            ),
          if (canBuyAgain(order)) ...[
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: BuyAgainButton(order: order, closeSheetFirst: inSheet)),
          ],
          if (order.canCancel) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 40,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: Colors.red.shade400),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: cancelling ? null : onCancel,
                child: cancelling
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.red),
                      )
                    : Text(
                        'Cancel order',
                        style: TextStyle(color: Colors.red.shade600, fontWeight: FontWeight.bold),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Names of the delivery companies, by id. Orders from the live server
/// carry only `delivery_company_id`, so the names come from the delivery
/// company list: the one the cart loaded, or one loaded here.
class DeliveryCompanyNames {
  DeliveryCompanyNames._();

  static final ValueNotifier<Map<int, String>> _names = ValueNotifier<Map<int, String>>(const {});
  static Future<void>? _loading;
  static DateTime? _lastTry;

  static ValueListenable<Map<int, String>> get names => _names;

  /// Remembers [companies], e.g. the list the cart loaded.
  static void remember(Iterable<BuyerDeliveryCompany> companies) {
    final merged = {..._names.value, for (final c in companies) c.id: c.name};
    if (!mapEquals(merged, _names.value)) _names.value = Map.unmodifiable(merged);
  }

  /// Loads the list when company [id] has no name yet. At most one request
  /// every 2 minutes, so a company missing from the list (or a failing
  /// server) is not asked for on every rebuild.
  static void load(int id) {
    if (_names.value.containsKey(id) || _loading != null) return;
    final last = _lastTry;
    if (last != null && DateTime.now().difference(last) < const Duration(minutes: 2)) return;
    _lastTry = DateTime.now();
    _loading = BuyerOrderService.instance.fetchDeliveryCompanies().then((result) {
      if (result.success) remember(result.data ?? const []);
    }).whenComplete(() => _loading = null);
  }
}

/// "Delivery company: ABC Logistics", with the name looked up by id when
/// the order has only the id.
class _DeliveryCompanyRow extends StatefulWidget {
  final BuyerOrder order;
  const _DeliveryCompanyRow({required this.order});

  @override
  State<_DeliveryCompanyRow> createState() => _DeliveryCompanyRowState();
}

class _DeliveryCompanyRowState extends State<_DeliveryCompanyRow> {
  @override
  void initState() {
    super.initState();
    _lookUpName();
  }

  @override
  void didUpdateWidget(covariant _DeliveryCompanyRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _lookUpName();
  }

  void _lookUpName() {
    final id = widget.order.deliveryCompanyId;
    if (widget.order.deliveryCompany == null && id != null) DeliveryCompanyNames.load(id);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<int, String>>(
      valueListenable: DeliveryCompanyNames.names,
      builder: (context, names, _) {
        final id = widget.order.deliveryCompanyId;
        final value = widget.order.deliveryCompany ??
            (id == null ? 'Not set' : (names[id] ?? 'Requested (company #$id)'));
        return _InfoRow(icon: Icons.local_shipping_outlined, label: 'Delivery company', value: value);
      },
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey[600]),
          const SizedBox(width: 8),
          // One text, so a long label wraps with large text instead of overflowing.
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '$label: ', style: TextStyle(fontSize: 12.5, color: Colors.grey[700])),
                  TextSpan(text: value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
