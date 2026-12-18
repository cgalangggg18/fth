import 'dart:async' show unawaited;
import 'package:flutter/foundation.dart' show ValueListenable, mapEquals;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_order.dart';
import '../../providers/order_provider.dart';
import '../../services/buyer_order_service.dart';
import '../../services/conversation_service.dart';
import '../../services/crop_service.dart' show CropData, CropService, MarketplaceException;
import '../../utils/crop_icons.dart';
import '../../utils/delivery_estimate.dart';
import 'buy_again.dart';
import 'buyer_order_notifications.dart';
import 'buyer_messages.dart' show MessageFarmerButton;
import 'buyer_session.dart';
import 'marketplace_widgets.dart';
import 'order_extras.dart';
import 'buyer_header.dart';
import '../../localization/app_phrases.dart';
import '../../services/order_decisions.dart';
import 'buyer_messages.dart' show BuyerMessagesController;

/// Which orders the Orders tab shows. Apart from All, every order is in
/// exactly one tab. Confirmed and Declined are the farmer's answers sent by
/// chat (the server has no accept/decline yet).
enum _OrderFilter {
  all('All', 'No orders here.'),
  placed('Waiting', 'No orders waiting for the farmer\'s answer.'),
  confirmed('Confirmed', 'No confirmed orders waiting for delivery.'),
  declined('Declined', 'No declined orders. If a farmer declines, cancel the order to get the stock released.'),
  onTheWay('On the way', 'No orders on the way right now.'),
  delivered('Delivered', 'No delivered orders yet.'),
  cancelled('Cancelled', 'No cancelled orders.');

  const _OrderFilter(this.label, this.emptyText);
  final String label;
  final String emptyText;

  bool matches(BuyerOrder order) => this == _OrderFilter.all || this == of(order);

  /// The one tab (other than All) that [order] belongs to.
  static _OrderFilter of(BuyerOrder order) {
    if (orderStopped(order)) return _OrderFilter.cancelled;
    if (orderDelivered(order)) return _OrderFilter.delivered;
    if (orderOnTheWay(order)) return _OrderFilter.onTheWay;
    switch (BuyerOrderDecisions.instance.forOrder(order.id)?.decision) {
      case OrderDecision.declined:
        return _OrderFilter.declined;
      case OrderDecision.accepted:
        return _OrderFilter.confirmed;
      case null:
        return _OrderFilter.placed;
    }
  }
}

/// True when [order] mentions every word of [query]: crop, farmer, farm,
/// order number or delivery company. Case is ignored.
bool _orderMatchesSearch(BuyerOrder order, String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return true;
  final listing = knownListingForOrder(order);
  final names = buyerOrderNames(order);
  final text = [
    orderDisplayName(order),
    names.title,
    names.description,
    order.title,
    order.cropTypeName,
    order.listingTitle,
    order.farmerName ?? listing?.farmerName,
    order.farmName ?? listing?.farmName,
    order.displayCode,
    '#${order.id ?? ''}',
    order.deliveryCompany,
  ].whereType<String>().join(' ').toLowerCase();
  return words.every(text.contains);
}

/// The buyer's real orders from the business order API.
class OrderTrackingScreen extends StatefulWidget {
  /// True while this tab is visible; orders load the first time it is.
  final bool active;

  const OrderTrackingScreen({super.key, this.active = true});

  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen> {
  DateTime? _lastAnswerScan;

  /// Reads the farmers' Accept / Decline answers (sent by chat) for orders
  /// still waiting, at most every 30 seconds.
  void _scanFarmerAnswers(List<BuyerOrder> orders) {
    final now = DateTime.now();
    if (_lastAnswerScan != null && now.difference(_lastAnswerScan!) < const Duration(seconds: 30)) return;
    _lastAnswerScan = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      BuyerOrderDecisions.instance.scan(orders, BuyerMessagesController.instance);
    });
  }

  _OrderFilter _filter = _OrderFilter.all;
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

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
      appBar: buyerAppBar(
        title: 'My Orders',
        subtitle: 'Track, rate and buy again',
        actions: [
          BuyerHeaderButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Refresh orders',
            onPressed: provider.isLoading ? null : provider.refresh,
          ),
          const BuyerNotificationBell(),
        ],
      ),
      body: RefreshIndicator(
        color: Colors.orange,
        onRefresh: provider.refresh,
        // Order cards take crop and farmer names from the listings, so they
        // update when the listings are reloaded too.
        // The farmers' answers move orders between Waiting, Confirmed and
        // Declined, so the tabs listen to them too.
        child: ListenableBuilder(
          listenable: Listenable.merge([CropService.marketplaceFeedVersion, BuyerOrderDecisions.instance]),
          builder: (context, _) => _buildBody(provider),
        ),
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
          child: const TrText('Browse crops', style: TextStyle(color: Colors.orange)),
        ),
      );
    }

    final shown = orders.where((o) => _filter.matches(o) && _orderMatchesSearch(o, _query)).toList();
    _scanFarmerAnswers(orders);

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
                  child: TrText(
                    'Couldn\'t refresh: ${provider.error}',
                    style: TextStyle(color: Colors.red[800], fontSize: 12.5),
                  ),
                ),
                TextButton(onPressed: provider.refresh, child: const TrText('Retry')),
              ],
            ),
          ),
        _buildFilterChips(orders),
        const SizedBox(height: 8),
        if (orders.length > 1) ...[
          _buildSearchBox(),
          const SizedBox(height: 10),
        ],
        if (shown.isEmpty)
          _buildNothingInFilter()
        else
          for (final order in shown)
            _OrderCard(
              order: order,
              cancelling: provider.isCancelling(order),
              onCancel: () => _confirmCancelOrder(context, order),
            ),
      ],
    );
  }

  /// All / Active / Delivered / Cancelled, each with its number of orders.
  /// The row scrolls sideways when the chips don't fit (large text).
  Widget _buildFilterChips(List<BuyerOrder> orders) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final f in _OrderFilter.values) ...[
            ChoiceChip(
              // A dot on Declined: those orders need the buyer to cancel.
              avatar: f == _OrderFilter.declined && _filter != f && orders.any(f.matches)
                  ? Icon(Icons.circle, size: 10, color: Colors.red.shade600)
                  : null,
              label: Text('${context.tr(f.label)} (${orders.where(f.matches).length})', maxLines: 1),
              selected: _filter == f,
              onSelected: (_) => setState(() => _filter = f),
              selectedColor: BuyerColors.orange,
              backgroundColor: Colors.grey[100],
              showCheckmark: false,
              labelStyle: TextStyle(
                color: _filter == f ? Colors.white : Colors.black87,
                fontWeight: _filter == f ? FontWeight.bold : FontWeight.normal,
                fontSize: 13,
              ),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  /// Search by crop, farmer, farm, order number or delivery company.
  Widget _buildSearchBox() {
    return TextField(
      controller: _search,
      onChanged: (value) => setState(() => _query = value.trim()),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: context.tr('Search crop, farmer or order #'),
        prefixIcon: const Icon(Icons.search, color: BuyerColors.orange),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: context.tr('Clear search'),
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  _search.clear();
                  _query = '';
                }),
              ),
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Colors.grey.shade300)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: BuyerColors.orange, width: 1.5),
        ),
      ),
    );
  }

  /// Shown when there are orders, but none of the chosen kind.
  Widget _buildNothingInFilter() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
      child: Column(
        children: [
          Icon(Icons.shopping_bag_outlined, size: 56, color: Colors.grey[350]),
          const SizedBox(height: 12),
          TrText(
            _query.isEmpty ? _filter.emptyText : 'No orders match your search.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => setState(() {
              _filter = _OrderFilter.all;
              _search.clear();
              _query = '';
            }),
            child: const TrText('Show all orders', style: TextStyle(color: Colors.orange)),
          ),
        ],
      ),
    );
  }
}

/// Asks the buyer to confirm (with an optional reason), cancels [order] on
/// the server and shows the result. Returns true when it was cancelled.
///
/// The backend has no field for a cancel reason, so a reason the buyer
/// gives is sent to the farmer as a chat message after the cancel worked.
Future<bool> _confirmCancelOrder(BuildContext context, BuyerOrder order) async {
  final provider = Provider.of<OrderProvider>(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  final reason = await showDialog<String>(
    context: context,
    builder: (_) => _CancelOrderDialog(order: order),
  );
  // null: the buyer kept the order. '' : cancel without a reason.
  if (reason == null || !context.mounted) return false;

  final result = await provider.cancel(order);
  // The stock went back to the farmer's listing: show it everywhere.
  if (result.success) unawaited(reloadFeedAfterStockChange());
  if (!context.mounted) return result.success;
  if (result.authExpired) {
    await BuyerSession.showSessionExpired(context, message: result.message);
    return false;
  }

  var message = result.message;
  if (result.success && reason.isNotEmpty) {
    final problem = await _sendCancelReason(order, reason);
    message = problem == null
        ? '$message The farmer was told why.'
        : '$message $problem';
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: TrText(message),
        backgroundColor: result.success ? null : Colors.red[700],
      ),
    );
  return result.success;
}

/// Tells the farmer by chat why [order] was cancelled. Returns null when it
/// was sent, else a short line for the buyer.
Future<String?> _sendCancelReason(BuyerOrder order, String reason) async {
  final farmerId = order.farmerId?.trim();
  if (farmerId == null || farmerId.isEmpty) {
    return 'The reason was not sent: this farmer can\'t receive messages.';
  }
  final what = [
    if (order.title != null) orderDisplayName(order),
    if (order.quantityKg != null) BuyerFormat.kg(order.quantityKg!),
  ].join(', ');
  var body = 'I cancelled order ${order.displayCode}${what.isEmpty ? '' : ' ($what)'}. Reason: $reason';
  if (body.length > ConversationService.maxBodyLength) {
    body = body.substring(0, ConversationService.maxBodyLength);
  }
  try {
    final conversation = await ConversationService.buyer.startConversation(farmerId);
    await ConversationService.buyer.sendMessage(conversation.id, body: body);
    return null;
  } on ConversationException catch (e) {
    return 'The reason was not sent to the farmer: ${e.message}';
  } catch (_) {
    return 'The reason was not sent to the farmer.';
  }
}

/// "Cancel this order?" with common reasons to tap and an optional note.
/// Pops the reason text ('' for none), or null to keep the order.
class _CancelOrderDialog extends StatefulWidget {
  final BuyerOrder order;
  const _CancelOrderDialog({required this.order});

  @override
  State<_CancelOrderDialog> createState() => _CancelOrderDialogState();
}

class _CancelOrderDialogState extends State<_CancelOrderDialog> {
  static const List<String> _reasons = [
    'Found the crop elsewhere',
    'Ordered by mistake',
    'Wrong quantity',
    'Delivery date doesn\'t work',
    'No longer needed',
  ];

  String? _picked;
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String get _reasonText {
    final note = _note.text.trim();
    if (_picked != null && note.isNotEmpty) return '$_picked. $note';
    return _picked ?? note;
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    return AlertDialog(
      title: const TrText('Cancel this order?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(
            'Order ${order.displayCode}'
            '${order.title != null ? ' for ${orderDisplayName(order)}' : ''}'
            '${order.quantityKg != null ? ' (${BuyerFormat.kg(order.quantityKg!)})' : ''}'
            ' will be cancelled and the reserved stock released.',
          ),
          const SizedBox(height: 14),
          const TrText('Why are you cancelling? (optional)', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final reason in _reasons)
                ChoiceChip(
                  label: TrText(reason),
                  selected: _picked == reason,
                  showCheckmark: false,
                  selectedColor: BuyerColors.cream,
                  side: BorderSide(color: _picked == reason ? BuyerColors.orange : Colors.grey.shade300),
                  labelStyle: TextStyle(
                    fontSize: 13,
                    color: _picked == reason ? BuyerColors.orange : Colors.black87,
                    fontWeight: _picked == reason ? FontWeight.bold : FontWeight.normal,
                  ),
                  onSelected: (on) => setState(() => _picked = on ? reason : null),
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
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Add a note for the farmer',
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: BuyerColors.orange),
              ),
            ),
          ),
          TrText(
            _reasonText.isEmpty
                ? 'The farmer will see that the order was cancelled.'
                : 'The farmer will get your reason as a chat message.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const TrText('Keep order')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade600, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(context, _reasonText),
          child: const TrText('Cancel order'),
        ),
      ],
    );
  }
}

/// Opens one order in a bottom sheet, e.g. when the buyer taps an order
/// notification. Reloads the orders first when it isn't loaded yet.
Future<void> showBuyerOrderSheet(BuildContext context, int orderId) async {
  final provider = Provider.of<OrderProvider>(context, listen: false);
  if (provider.orderById(orderId) == null) await provider.refresh();
  if (!context.mounted) return;
  if (provider.orderById(orderId) == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: TrText(provider.error ?? 'Order #$orderId is no longer in your orders.')),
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
                    child: TrText('This order is no longer in your list.', textAlign: TextAlign.center),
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
                  child: const TrText('See all orders', style: TextStyle(color: BuyerColors.orange)),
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

  /// Chip and border colours from where the order really is (see
  /// [buyerOrderStep]): red when stopped, green when delivered, blue while a
  /// delivery is scheduled or on the road, orange while only reserved.
  static (Color, Color) _statusColors(BuyerOrder order) {
    const green = (Color(0xFF2E7D32), Color(0xFFE8F5E9));
    const orange = (Color(0xFFF57C00), Color(0xFFFFF3E0));
    const blue = (Color(0xFF1565C0), Color(0xFFE3F2FD));
    final red = (Colors.red.shade700, Colors.red.shade50);
    final grey = (Colors.grey.shade700, Colors.grey.shade200);

    if (orderStopped(order)) return red;
    switch (buyerOrderStep(order)) {
      case 4:
        return green;
      case 3:
      case 2:
        return blue;
      case 1:
        return orange;
      default:
        return grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final (statusColor, statusBg) = _statusColors(order);
    // Orders carry no farmer name today: use the order's listing in the feed
    // (or the copy seen earlier, when the order bought its last kg).
    final listing = knownListingForOrder(order);
    final seller = [order.farmerName ?? listing?.farmerName, order.farmName ?? listing?.farmName]
        .whereType<String>()
        .toSet()
        .join(' • ');
    // "Onion" as the title and "White" under it, like the marketplace.
    final names = buyerOrderNames(order);
    // Who to message about this order (null hides the button).
    final farmerIdText = (order.farmerId ?? listing?.farmerId ?? '').trim();
    final String? farmerId = farmerIdText.isEmpty ? null : farmerIdText;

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
                child: TrText(
                  'Order ${order.displayCode}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: statusBg, borderRadius: BorderRadius.circular(20)),
                child: TrText(
                  context.tr(buyerOrderStatusLabel(order)).toUpperCase(),
                  style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          if (order.createdAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TrText(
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
                    TrText(
                      names.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    if (names.description != null)
                      TrText(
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
                    child: TrText(seller, style: TextStyle(color: Colors.grey[600], fontSize: 12.5)),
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
                child: TrText(
                  order.quantityKg != null ? BuyerFormat.kg(order.quantityKg!) : 'Quantity not provided',
                  style: const TextStyle(fontSize: 14, color: Colors.black87),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: TrText(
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
          // Where the order is now (cancelled orders have no steps to show).
          if (!orderStopped(order)) ...[
            const SizedBox(height: 12),
            _OrderProgress(order: order),
          ],
          const Divider(height: 22),
          _DeliveryDateRow(order: order, listing: listing, showBasis: inSheet),
          _DeliveryCompanyRow(order: order),
          if (order.deliveryStatus != null)
            _InfoRow(
              icon: Icons.route_outlined,
              label: 'Delivery status',
              value: BuyerOrder.humanize(order.deliveryStatus!),
            ),
          // Ask about a late delivery or a change, straight from the order.
          if (farmerId != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: MessageFarmerButton(
                farmerId: farmerId,
                farmerName: order.farmerName ?? listing?.farmerName,
                label: 'Message farmer',
                closeSheetFirst: inSheet,
                minHeight: 48,
              ),
            ),
          ],
          if (canBuyAgain(order)) ...[
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: BuyAgainButton(order: order, closeSheetFirst: inSheet)),
          ],
          // After delivery: rate the farmer (kept on this phone for now).
          if (orderDelivered(order)) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: RateFarmerButton(
                order: order,
                farmerId: farmerId,
                farmerName: order.farmerName ?? listing?.farmerName,
              ),
            ),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: OrderSummaryButton(order: order, title: names.title, seller: seller),
          ),
          // The farmer's Accept / Decline answer, for orders still waiting.
          if (!orderStopped(order) && !orderDelivered(order)) _FarmerAnswer(order: order),
          if (order.canCancel) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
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
                    : TrText(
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

/// Order Placed -> Stock Reserved -> Delivery Scheduled -> In Transit ->
/// Delivered ([buyerOrderSteps]): a dot per step with its name under it.
/// Steps already reached are orange, the others grey.
class _OrderProgress extends StatelessWidget {
  final BuyerOrder order;
  const _OrderProgress({required this.order});

  static const List<String> _steps = buyerOrderSteps;

  static int _currentStep(BuyerOrder order) => buyerOrderStep(order);

  @override
  Widget build(BuildContext context) {
    // The step the order is at now: 0 to 4.
    final int current = _currentStep(order);
    Color colorOf(int step) => step <= current ? BuyerColors.orange : Colors.grey.shade300;

    return Semantics(
      container: true,
      label: 'Order progress: step ${current + 1} of ${_steps.length}, ${context.tr(_steps[current])}',
      child: ExcludeSemantics(
        child: Column(
          children: [
            Row(
              children: [
                for (var i = 0; i < _steps.length; i++)
                  Expanded(
                    child: Row(
                      children: [
                        // The line from the step before (hidden on the first).
                        Expanded(child: Container(height: 3, color: i == 0 ? Colors.transparent : colorOf(i))),
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(color: colorOf(i), shape: BoxShape.circle),
                          child: Icon(
                            i < current || current == _steps.length - 1 ? Icons.check : Icons.circle,
                            size: i < current || current == _steps.length - 1 ? 15 : 8,
                            color: Colors.white,
                          ),
                        ),
                        // The line to the next step (hidden on the last).
                        Expanded(
                          child: Container(
                            height: 3,
                            color: i == _steps.length - 1 ? Colors.transparent : colorOf(i + 1),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                for (var i = 0; i < _steps.length; i++)
                  Expanded(
                    // Shrinks a little at large text sizes instead of wrapping
                    // in the middle of a word.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: TrText(
                        // Two short lines so five steps fit side by side.
                        context.tr(_steps[i]).replaceFirst(' ', '\n'),
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: i == current ? FontWeight.bold : FontWeight.normal,
                          color: i <= current ? Colors.black87 : Colors.grey[600],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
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

/// When the order arrives: the date the buyer picked, or an estimated
/// window while it is on its way. Delivered and cancelled orders show that
/// instead of a date.
class _DeliveryDateRow extends StatelessWidget {
  final BuyerOrder order;

  /// The order's listing, from the feed or seen earlier (for its harvest
  /// date). Null when unknown.
  final CropData? listing;

  /// Also say where the estimate comes from (in the order sheet).
  final bool showBasis;

  const _DeliveryDateRow({required this.order, required this.listing, this.showBasis = false});

  @override
  Widget build(BuildContext context) {
    if (orderStopped(order)) {
      return _InfoRow(
        icon: Icons.event_busy_outlined,
        label: 'Delivery',
        value: 'None, this order was ${order.statusLabel.toLowerCase()}',
      );
    }
    if (orderDelivered(order)) {
      return const _InfoRow(icon: Icons.check_circle_outline, label: 'Delivery', value: 'Delivered');
    }
    // A date the app couldn't read: show the server's text as it is.
    if (order.deliveryDate == null && order.deliveryDateText != null) {
      return _InfoRow(icon: Icons.event_outlined, label: 'Delivery date', value: order.deliveryDateText!);
    }

    final estimate = estimateForOrder(order, listings: listing == null ? const [] : [listing!]);
    final String label;
    String value;
    if (estimate == null) {
      label = 'Estimated delivery';
      // A listing with no estimate is a growing crop with no harvest date.
      value = listing != null ? 'After the harvest (no harvest date yet)' : 'Not known yet';
    } else {
      label = estimate.chosenByBuyer ? 'Delivery date' : 'Estimated delivery';
      value = estimate.label;
      if (estimate.isPastDue()) value = '$value · not delivered yet';
    }

    final row = _InfoRow(icon: Icons.event_outlined, label: label, value: value);
    if (!showBasis || estimate == null || estimate.chosenByBuyer) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row,
        Padding(
          padding: const EdgeInsets.only(left: 24, bottom: 3),
          child: TrText(estimate.basis, style: TextStyle(color: Colors.grey[600], fontSize: 12)),
        ),
      ],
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


/// "Confirmed by farmer", or "The farmer declined this order" with their
/// reason, from the farmer's Accept / Decline message in chat.
class _FarmerAnswer extends StatelessWidget {
  final BuyerOrder order;
  const _FarmerAnswer({required this.order});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: BuyerOrderDecisions.instance,
      builder: (context, _) {
        final info = BuyerOrderDecisions.instance.forOrder(order.id);
        if (info == null) return const SizedBox.shrink();
        final accepted = info.decision == OrderDecision.accepted;
        final color = accepted ? const Color(0xFF2E7D32) : Colors.red.shade700;
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: accepted ? const Color(0xFFE8F5E9) : Colors.red.shade50,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(accepted ? Icons.verified_outlined : Icons.cancel_outlined, size: 20, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrText(
                      accepted ? 'Confirmed by farmer' : 'The farmer declined this order',
                      style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 13.5),
                    ),
                    if (!accepted && info.reason != null && info.reason != 'No reason given')
                      Text('${context.tr('Reason')}: ${info.reason}', style: TextStyle(fontSize: 12.5, color: color)),
                    if (!accepted && order.canCancel)
                      TrText(
                        'Cancel it below to release the reservation.',
                        style: TextStyle(fontSize: 12.5, color: color),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
