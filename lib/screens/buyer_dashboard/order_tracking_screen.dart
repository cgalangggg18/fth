import 'dart:async' show unawaited;
import '../../widgets/freshness_chip.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/foundation.dart' show ValueListenable, mapEquals;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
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
import 'package:printing/printing.dart';
import '../../widgets/delivery_qr.dart';
import '../../widgets/drop_section.dart' show DropArrow, DropCard;
import 'buyer_header.dart';
import '../../localization/app_phrases.dart';
import '../../widgets/arrival_photo_dialog.dart';
import '../../widgets/order_timeline.dart';
import '../../widgets/order_search_bar.dart';
import '../../models/order_history.dart';
import '../../widgets/order_action_note.dart';
import '../../widgets/chat/chat_widgets.dart' show ChatRoleStyle, RoleBadge;
import '../../widgets/order_number_badge.dart';
import '../../widgets/order_filter_chip.dart';
import '../../utils/capitalize_input.dart';

/// Which orders the Orders tab shows. Apart from All, every order is in
/// exactly one tab. Waiting, Confirmed and Declined are the farmer's answers
/// to v3 Orders; old orders that are still open count as Confirmed (their
/// stock is already held).
enum _OrderFilter {
  all('All', 'No current orders.'),
  placed('Waiting', 'No orders waiting for the farmer\'s answer.'),
  confirmed('Confirmed', 'No confirmed orders waiting for delivery.'),
  declined('Declined', 'No declined orders.'),
  onTheWay('On the way', 'No orders on the way right now.'),
  delivered('Delivered', 'No delivered orders yet.'),
  cancelled('Cancelled', 'No cancelled orders.');

  const _OrderFilter(this.label, this.emptyText);
  final String label;
  final String emptyText;

  /// All leaves out ended orders (cancelled, declined, withdrawn…): they
  /// keep their own tabs, so the main list stays tidy.
  bool matches(BuyerOrder order) => this == _OrderFilter.all ? !orderStopped(order) : this == of(order);

  /// The one tab (other than All) that [order] belongs to.
  static _OrderFilter of(BuyerOrder order) {
    if (order.isV3 && order.status == 'declined') return _OrderFilter.declined;
    if (orderStopped(order)) return _OrderFilter.cancelled;
    if (orderDelivered(order)) return _OrderFilter.delivered;
    if (orderOnTheWay(order)) return _OrderFilter.onTheWay;
    if (order.isV3 && order.status == 'proposed') return _OrderFilter.placed;
    return _OrderFilter.confirmed;
  }
}

/// True when [order] mentions every word of [query]: crop, farmer, farm,
/// order number or delivery company. Case is ignored.
bool _orderMatchesSearch(BuyerOrder order, String query) {
  if (query.trim().isEmpty) return true;
  final listing = knownListingForOrder(order);
  final names = buyerOrderNames(order);
  return matchesAllWords(query, [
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
  ]);
}

/// True when [order] waits for the buyer: to pay, or to answer about a
/// delivery no Mover chose.
bool _orderNeedsBuyer(BuyerOrder order) =>
    order.isV3 &&
    order.id != null &&
    (orderAwaitsPayment(order) || (order.status == 'accepted' && order.unchosenChoiceOpen));

/// The buyer's real orders from the business order API.
class OrderTrackingScreen extends StatefulWidget {
  /// True while this tab is visible; orders load the first time it is.
  final bool active;

  const OrderTrackingScreen({super.key, this.active = true});

  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen> {
  _OrderFilter _filter = _OrderFilter.all;
  final TextEditingController _search = TextEditingController();
  String _query = '';
  DateTimeRange? _dates;

  /// The one open order. Until the buyer taps an order, it is the first one
  /// that needs something from them (paying, or an answer).
  String? _openOrder;
  bool _choseOrder = false;

  static String _keyOf(BuyerOrder o) => '${o.id ?? o.displayCode}';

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
      backgroundColor: AppColors.page,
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
        color: BuyerColors.orange,
        onRefresh: provider.refresh,
        // Order cards take crop and farmer names from the listings, so they
        // update when the listings are reloaded too.
        // The farmers' answers move orders between Waiting, Confirmed and
        // Declined, so the tabs listen to them too.
        child: ListenableBuilder(
          listenable: CropService.marketplaceFeedVersion,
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
          child: const TrText('Browse crops', style: TextStyle(color: BuyerColors.orange)),
        ),
      );
    }

    final shown = orders
        .where((o) => _filter.matches(o) && _orderMatchesSearch(o, _query) && inDateRange(o.createdAt, _dates))
        .toList();
    final firstToDo = shown.where(_orderNeedsBuyer).firstOrNull;
    final openKey = _choseOrder ? _openOrder : (firstToDo == null ? null : _keyOf(firstToDo));

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        if (provider.error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.pale(Colors.red.shade50), borderRadius: BorderRadius.circular(12)),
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
            DropCard(
              key: ValueKey('order-${_keyOf(order)}'),
              open: _keyOf(order) == openKey,
              onToggle: () => setState(() {
                _choseOrder = true;
                _openOrder = _keyOf(order) == openKey ? null : _keyOf(order);
              }),
              child: _OrderCard(
                order: order,
                cancelling: provider.isCancelling(order),
                onCancel: () => _confirmCancelOrder(context, order),
                open: _keyOf(order) == openKey,
              ),
            ),
        // Ended orders are kept out of All; say where they are.
        if (_filter == _OrderFilter.all && _query.isEmpty && _dates == null && orders.any(orderStopped))
          Center(
            child: TextButton.icon(
              onPressed: () => setState(() => _filter = _OrderFilter.cancelled),
              icon: Icon(Icons.inventory_2_outlined, size: 18, color: AppColors.ink(Colors.grey.shade600)),
              label: TrText(
                '{count} ended orders (cancelled or declined) are hidden. See them in their tabs.',
                values: {'count': orders.where(orderStopped).length},
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.grey.shade700)),
              ),
            ),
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
            OrderFilterChip(
              // A dot on Declined: those orders need the buyer to cancel.
              dot: f == _OrderFilter.declined && _filter != f && orders.any(f.matches) ? Colors.red.shade600 : null,
              label: '${context.tr(f.label)} (${orders.where(f.matches).length})',
              selected: _filter == f,
              onSelected: () => setState(() => _filter = f),
              color: BuyerColors.dark,
              light: BuyerColors.cream,
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  /// Search by crop, farmer, farm, order number or delivery company, and
  /// the calendar button for the days the order was placed.
  Widget _buildSearchBox() {
    return OrderSearchBar(
      controller: _search,
      hint: 'Search crop, farmer or order #',
      accent: BuyerColors.orange,
      onChanged: (value) => setState(() => _query = value),
      dates: _dates,
      onDatesChanged: (range) => setState(() => _dates = range),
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
            _query.isEmpty && _dates == null ? _filter.emptyText : 'No orders match your search.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => setState(() {
              _filter = _OrderFilter.all;
              _search.clear();
              _query = '';
              _dates = null;
            }),
            child: const TrText('Show all orders', style: TextStyle(color: BuyerColors.orange)),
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
    final v3 = order.isV3;
    final strike = order.withdrawGivesStrike();
    final what = [
      order.displayCode,
      if (order.title != null) context.cropName(orderDisplayName(order)),
      if (order.quantityKg != null) BuyerFormat.kg(order.quantityKg!),
    ].join(' • ');
    return AlertDialog(
      title: TrText(v3 ? 'Withdraw this order?' : 'Cancel this order?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(what, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          TrText(
            v3
                ? (order.status == 'proposed'
                    ? 'The farmer hasn\'t answered yet, so withdrawing is free.'
                    : 'The farmer is told and the held stock goes back to their listing.')
                : 'It will be cancelled and the reserved stock released.',
          ),
          if (strike) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.pale(Colors.red.shade50), borderRadius: BorderRadius.circular(10)),
              child: TrText(
                'It is less than 24 hours before the delivery date, so withdrawing now adds a Strike to your account.',
                style: TextStyle(color: AppColors.ink(Colors.red.shade800), fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
          ],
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
                    color: _picked == reason ? BuyerColors.orange : AppColors.text,
                    fontWeight: _picked == reason ? FontWeight.bold : FontWeight.normal,
                  ),
                  onSelected: (on) => setState(() => _picked = on ? reason : null),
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
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: context.tr('Add a note for the farmer'),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: BuyerColors.orange),
              ),
            ),
          ),
          TrText(
            _reasonText.isEmpty
                ? (v3 ? 'The farmer will see that the order was withdrawn.' : 'The farmer will see that the order was cancelled.')
                : 'The farmer will get your reason as a chat message.',
            style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const TrText('Keep order')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade600, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(context, _reasonText),
          child: TrText(v3 ? 'Withdraw order' : 'Cancel order'),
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
    backgroundColor: AppColors.pale(BuyerColors.cream),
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

  /// Closed, only the number, status, crop, kg and total show.
  final bool open;

  const _OrderCard({
    required this.order,
    required this.cancelling,
    required this.onCancel,
    this.inSheet = false,
    this.open = true,
  });

  /// Status tag colours from where the order really is (see
  /// [buyerOrderStep]): the buyer's orange, red when stopped.
  static (Color, Color) _statusColors(BuyerOrder order) {
    const orange = (BuyerColors.dark, BuyerColors.cream);
    final red = (Colors.red.shade700, Colors.red.shade50);
    final grey = (Colors.grey.shade700, Colors.grey.shade200);

    if (orderStopped(order)) return red;
    switch (buyerOrderStep(order)) {
      case 4:
      case 3:
      case 2:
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
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.cardBox(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OrderNumberBadge(label: 'Order ${order.displayCode}', color: BuyerColors.orange),
                ),
              ),
              const SizedBox(width: 8),
              OrderStatusTag(label: buyerOrderStatusLabel(order), color: statusColor, background: statusBg),
              if (!inSheet) DropArrow(open: open, color: BuyerColors.orange),
            ],
          ),
          if (order.createdAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TrText(
                DateFormat('MMM d, y • h:mm a').format(order.createdAt!),
                style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              // The crop's icon, the same one the marketplace and cart show.
              if (order.title != null || order.cropTypeName != null) ...[
                CropIconBox(icon: CropIcons.cropIconForAny([names.title, names.description]), size: 26, radius: 7),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // "Mango — 10 kg", as on the farmer's card.
                    Text(
                      [context.cropName(names.title), if (order.quantityKg != null) BuyerFormat.kg(order.quantityKg!)].join(' — '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text),
                    ),
                    if (names.description != null)
                      TrText(
                        names.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppColors.ink(Colors.grey.shade700), fontSize: 13),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const RoleBadge(style: ChatRoleStyle.farmer),
              const SizedBox(width: 6),
              Expanded(
                child: TrText(
                  seller.isNotEmpty ? seller : 'Name not shown',
                  maxLines: open ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: seller.isNotEmpty ? AppColors.text : Colors.grey,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TrText(
                order.total != null ? BuyerFormat.peso(order.total!) : 'Total not provided',
                style: TextStyle(
                  fontSize: order.total != null ? 17 : 12,
                  fontWeight: FontWeight.w900,
                  color: order.total != null ? BuyerColors.orange : Colors.grey,
                ),
              ),
            ],
          ),
          // Closed: still say when it waits for the buyer.
          if (!open && _orderNeedsBuyer(order))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  const Icon(Icons.touch_app_outlined, size: 16, color: Color(0xFFE65100)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      !orderAwaitsPayment(order)
                          ? context.tr('No Mover chose this delivery yet')
                          : order.payBy != null && order.paymentOverdueAt == null
                              ? context.trf('Pay by {time}, or you get a Strike.', {
                                  'time': DateFormat('MMM d, h:mm a').format(order.payBy!),
                                })
                              : context.tr('Please pay for this order. Tap to open.'),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFFE65100)),
                    ),
                  ),
                ],
              ),
            ),
          if (open) ...[
          // Where the order is now (cancelled orders have no steps to show).
          if (!orderStopped(order)) ...[
            const SizedBox(height: 12),
            _OrderProgress(order: order),
          ],
          const Divider(height: 22),
          _DeliveryDateRow(order: order, listing: listing, showBasis: inSheet),
          if (order.eta != null) ...[
            const SizedBox(height: 6),
            EtaLine(eta: order.eta),
          ],
          if (order.freshness != null) ...[
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerLeft, child: FreshnessChip(freshness: order.freshness)),
          ],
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
          // Completed: rate the Farmer (and the Mover) on the server.
          if (order.isV3 && order.id != null && order.status == 'completed') ...[
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: RateOrderButton(orderId: order.id!)),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: OrderSummaryButton(order: order, title: names.title, seller: seller),
          ),
          // Order receipt QR: shown to the driver when the order arrives.
          if (order.isV3 && order.id != null && const {'accepted', 'picked_up'}.contains(order.status))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => showDeliveryQr(
                  context,
                  orderId: order.id!,
                  orderLabel: '${context.tr('Order')} ${order.displayCode}',
                  accent: BuyerColors.orange,
                ),
                icon: const Icon(Icons.qr_code_2_rounded, color: BuyerColors.orange),
                label: const TrText('Show delivery QR', style: TextStyle(color: BuyerColors.orange)),
              ),
            ),
          // v3: what happens next (the farmer's answer, pickup, paying).
          if (order.isV3) _V3StatusNote(order: order),
          if (order.isV3 && order.id != null) _V3OrderActions(order: order),
          if (order.isV3)
            OrderTimeline(
              steps: OrderHistoryStep.withMover(order.history, order.fulfilment == 'mover' ? order.moverName : null),
              accent: BuyerColors.orange,
            ),
          if (order.canCancel || order.canWithdraw) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  side: BorderSide(color: Colors.red.shade400),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: cancelling ? null : onCancel,
                child: cancelling
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.red),
                      )
                    : TrText(
                        order.isV3 ? 'Withdraw order' : 'Cancel order',
                        style: TextStyle(color: AppColors.ink(Colors.red.shade600), fontWeight: FontWeight.bold),
                      ),
              ),
            ),
          ],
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

  static int _currentStep(BuyerOrder order) => buyerOrderStep(order);

  @override
  Widget build(BuildContext context) {
    final steps = buyerOrderStepsFor(order);
    // The step the order is at now: 0 to 4.
    final int current = _currentStep(order);
    Color colorOf(int step) => step <= current ? BuyerColors.orange : Colors.grey.shade300;

    return Semantics(
      container: true,
      label: 'Order progress: step ${current + 1} of ${steps.length}, ${context.tr(steps[current])}',
      child: ExcludeSemantics(
        child: Column(
          children: [
            Row(
              children: [
                for (var i = 0; i < steps.length; i++)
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
                            i < current || current == steps.length - 1 ? Icons.check : Icons.circle,
                            size: i < current || current == steps.length - 1 ? 15 : 8,
                            color: Colors.white,
                          ),
                        ),
                        // The line to the next step (hidden on the last).
                        Expanded(
                          child: Container(
                            height: 3,
                            color: i == steps.length - 1 ? Colors.transparent : colorOf(i + 1),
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
                for (var i = 0; i < steps.length; i++)
                  Expanded(
                    // Shrinks a little at large text sizes instead of wrapping
                    // in the middle of a word.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: TrText(
                        // Two short lines so five steps fit side by side.
                        context.tr(steps[i]).replaceFirst(' ', '\n'),
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: i == current ? FontWeight.bold : FontWeight.normal,
                          color: i <= current ? AppColors.text : AppColors.ink(Colors.grey.shade600),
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
    final order = widget.order;
    if (order.isV3) {
      // v3: nobody picks a company; the Order says who carries it.
      final String how = switch (order.fulfilment) {
        'buyer_pickup' => context.tr('You pick it up at the farm'),
        'farmer_delivers' => context.tr('The farmer delivers'),
        _ => context.tr('A delivery company will choose this order soon'),
      };
      final fee = order.deliveryFee;
      final mover = order.fulfilment == 'mover' ? order.moverName : null;
      return Column(
        children: [
          if (mover != null)
            // The company carrying it, with the blue Logistics badge.
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(Icons.local_shipping_outlined, size: 16, color: AppColors.ink(Colors.grey.shade600)),
                  const SizedBox(width: 8),
                  TrText('Delivery company:', style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.grey.shade700))),
                  const SizedBox(width: 6),
                  const RoleBadge(style: ChatRoleStyle.logistics),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      mover,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            )
          else
            _InfoRow(icon: Icons.local_shipping_outlined, label: 'Delivery', value: how),
          if (fee != null && fee > 0)
            _InfoRow(
              icon: Icons.payments_outlined,
              label: 'Delivery fee',
              value: [
                BuyerFormat.peso(fee),
                if (order.distanceKm != null) '${order.distanceKm!.toStringAsFixed(1)} km',
                if (order.distanceKm != null) order.routeAttribution ?? '© OpenStreetMap contributors',
              ].join(' • '),
            ),
        ],
      );
    }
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
          child: TrText(estimate.basis, style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12)),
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
          Icon(icon, size: 16, color: AppColors.ink(Colors.grey.shade600)),
          const SizedBox(width: 8),
          // One text, so a long label wraps with large text instead of overflowing.
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '$label: ', style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.grey.shade700))),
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


/// What is happening with a v3 Order and what the buyer does next: waiting
/// for the farmer, accepted (with the pickup date and the free-withdraw
/// cut-off), declined (with the reason), no Mover yet, or pay now.
class _V3StatusNote extends StatelessWidget {
  final BuyerOrder order;
  const _V3StatusNote({required this.order});

  static final DateFormat _when = DateFormat('MMM d, h:mm a');
  static final DateFormat _day = DateFormat('EEE, MMM d');
  static final NumberFormat _peso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);

  Widget _note(IconData icon, Color color, Color background, String title, List<String> lines) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(10)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 13.5)),
                for (final line in lines) Text(line, style: TextStyle(fontSize: 12.5, color: color)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = order;
    switch (o.status) {
      case 'proposed':
        return _note(
          Icons.hourglass_top,
          Colors.orange.shade900,
          BuyerColors.cream,
          context.tr('Waiting for the farmer to accept'),
          [context.tr('Nothing is held yet. You can withdraw it for free.')],
        );
      case 'declined':
        return _note(
          Icons.cancel_outlined,
          Colors.red.shade700,
          Colors.red.shade50,
          context.tr('The farmer declined this order'),
          [
            if (o.declineReason != null && o.declineReason!.isNotEmpty) '${context.tr('Reason')}: ${o.declineReason}',
            context.tr('Nothing was held or paid.'),
          ],
        );
      case 'accepted':
        if (o.unchosenChoiceOpen) {
          return _note(
            Icons.info_outline,
            Colors.orange.shade900,
            BuyerColors.cream,
            context.tr('No Mover chose this delivery yet'),
            [
              context.tr('The delivery is still open for the logistics companies. You can cancel it for free if you no longer need it.'),
              if (o.unchosenChoiceUntil != null)
                context.trf('If you don\'t answer by {time}, it is cancelled for free.', {'time': _when.format(o.unchosenChoiceUntil!)}),
            ],
          );
        }
        final free = o.withdrawFreeUntil;
        return _note(
          Icons.verified_outlined,
          BuyerColors.dark,
          BuyerColors.cream,
          context.tr('Accepted by the farmer'),
          [
            if (o.deliveryDate != null) context.trf('Delivery date: {date}', {'date': _day.format(o.deliveryDate!)}),
            if (free != null)
              DateTime.now().isBefore(free)
                  ? context.trf('Free to withdraw until {time}.', {'time': _when.format(free)})
                  : context.tr('Withdrawing now adds a Strike to your account.'),
          ],
        );
    }
    if (orderAwaitsPayment(o)) {
      return _note(
        Icons.payments_outlined,
        Colors.orange.shade900,
        BuyerColors.cream,
        o.status == 'arrived' ? context.tr('Your order has arrived. Please pay.') : context.tr('You collected it. Please pay.'),
        [
          if (o.total != null) context.trf('Amount to pay: {amount}', {'amount': _peso.format(o.total)}),
          if (o.paymentOverdueAt != null)
            context.tr('The 24 hours to pay have passed and a Strike was added. You can still pay now.')
          else if (o.payBy != null)
            context.trf('Pay by {time}, or you get a Strike.', {'time': _when.format(o.payBy!)}),
          if (o.problemSettledAt != null) context.tr('The FTH team settled your reported problem.'),
          context.tr('Paying with GCash confirms you received the order.'),
        ],
      );
    }
    if (o.paymentSucceeded && o.status != 'completed') {
      return _note(
        Icons.hourglass_bottom,
        BuyerColors.dark,
        BuyerColors.cream,
        context.tr('Payment received'),
        [context.tr('GCash confirmed it. The order shows Completed in a moment.')],
      );
    }
    if (o.problemWaiting) {
      return _note(
        Icons.report_outlined,
        Colors.orange.shade900,
        BuyerColors.cream,
        context.tr('You reported a problem'),
        [context.tr('The FTH team will settle what you pay.')],
      );
    }
    if (o.status == 'completed') {
      return _note(Icons.check_circle_outline, BuyerColors.dark, BuyerColors.cream, context.tr('Paid. Thank you!'), const []);
    }
    return const SizedBox.shrink();
  }
}

/// v3 buttons under the status note: pay with GCash, see the arrival photo,
/// report a problem instead of paying, and cancel a delivery no Mover chose.
/// Each reloads the orders when it is done.
class _V3OrderActions extends StatefulWidget {
  final BuyerOrder order;
  const _V3OrderActions({required this.order});

  @override
  State<_V3OrderActions> createState() => _V3OrderActionsState();
}

class _V3OrderActionsState extends State<_V3OrderActions> with WidgetsBindingObserver {
  final BuyerOrderService _service = BuyerOrderService.instance;

  /// True after the GCash page was opened, until the app hears how the
  /// payment ended (checked each time the buyer comes back to the app).
  bool _awaitingPayment = false;
  bool _checkingPayment = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingPayment) unawaited(_checkPayment());
  }

  /// Back from the GCash page: reloads the order a few times, as the
  /// gateway's confirmation can reach the server a moment later.
  Future<void> _checkPayment() async {
    if (_checkingPayment) return;
    _checkingPayment = true;
    final messenger = ScaffoldMessenger.of(context);
    final provider = Provider.of<OrderProvider>(context, listen: false);
    // Kept: the card may close (and this widget go) while waiting.
    final id = _id;
    void say(String text, {bool error = false}) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: TrText(text),
        backgroundColor: error ? Colors.red.shade700 : BuyerColors.dark,
      ));
    try {
      for (var attempt = 0; attempt < 5; attempt++) {
        if (attempt > 0) await Future<void>.delayed(const Duration(seconds: 3));
        await provider.refresh();
        final o = provider.orderById(id);
        if (o == null) return;
        if (o.status == 'completed' || o.paymentStatus == 'succeeded') {
          _awaitingPayment = false;
          say('Payment received. Your order is completed. Thank you!');
          return;
        }
        if (o.paymentStatus == 'failed') {
          _awaitingPayment = false;
          say('The payment did not go through. You can try again.', error: true);
          return;
        }
      }
      say('Still waiting for GCash to confirm the payment. Pull down to refresh in a moment.');
    } finally {
      _checkingPayment = false;
    }
  }

  /// Which button is waiting for the server.
  String? _busy;

  BuyerOrder get _order => widget.order;
  int get _id => _order.id!;

  void _snack(String text, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: TrText(text), backgroundColor: error ? Colors.red.shade700 : null));
  }

  Future<void> _reload() => Provider.of<OrderProvider>(context, listen: false).refresh();

  Future<void> _pay() async {
    setState(() => _busy = 'pay');
    final result = await _service.startPayment(_id);
    if (!mounted) return;
    setState(() => _busy = null);
    if (!result.success) {
      _snack(result.message, error: true);
      if (result.statusCode == 409) unawaited(_reload());
      return;
    }
    final uri = Uri.tryParse(result.data!);
    var opened = false;
    if (uri != null) {
      try {
        // Opened inside the app (a browser tab over it), so closing the
        // page brings the buyer straight back here. Falls back to the
        // phone's browser.
        opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
        if (!opened) opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      }
    }
    if (!mounted) return;
    _awaitingPayment = opened;
    _snack(opened
        ? 'Finish paying in GCash, then close the page. The order shows Completed once GCash confirms it.'
        : 'Couldn\'t open the GCash page. Please try again.', error: !opened);
  }

  Future<void> _photo() async {
    setState(() => _busy = 'photo');
    final result = await _service.arrivalPhotoUrl(_id);
    if (!mounted) return;
    setState(() => _busy = null);
    if (!result.success) {
      _snack(result.message, error: true);
      return;
    }
    await showArrivalPhotoDialog(context, orderId: _id, url: result.data!, accent: BuyerColors.orange);
  }

  /// Proof of delivery PDF: the arrival photo, arrival time and order.
  Future<void> _proof() async {
    setState(() => _busy = 'proof');
    final result = await _service.arrivalPhotoUrl(_id);
    final photo = result.success ? await downloadArrivalPhoto(result.data!) : null;
    if (!mounted) return;
    try {
      final o = widget.order;
      final seller = [?o.farmerName, ?o.farmName].where((s) => s.isNotEmpty).join(' • ');
      final bytes = await buildProofOfDeliveryPdf(o, title: o.title, seller: seller, photo: photo);
      await Printing.sharePdf(bytes: bytes, filename: 'FTH-Proof-of-delivery-${o.displayCode.replaceAll(RegExp(r'[^A-Za-z0-9-]'), '')}.pdf');
    } catch (_) {
      if (mounted) _snack('Couldn\'t create the proof of delivery. Please try again.', error: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _report() async {
    final sent = await showDialog<BuyerOrder>(
      context: context,
      builder: (_) => _ReportProblemDialog(orderId: _id),
    );
    if (sent == null || !mounted) return;
    _snack('Report sent. The FTH team will settle what you pay; paying is paused until then.');
    unawaited(_reload());
  }

  Future<void> _cancelUnchosen() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: TrText('Cancel order #{id}?', values: {'id': _id}),
        content: const TrText(
          'No logistics company chose this delivery. Cancelling is free: no Strike, nothing was paid, and the stock goes back to the farmer.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Keep waiting')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade600, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Cancel order'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = 'cancel');
    final result = await _service.cancelUnchosen(_id);
    if (!mounted) return;
    setState(() => _busy = null);
    _snack(result.success ? 'Order cancelled. Nothing was paid.' : result.message, error: !result.success);
    unawaited(_reload());
  }

  Widget _spinner(Color color) =>
      SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: color));

  @override
  Widget build(BuildContext context) {
    final o = _order;
    final pay = orderAwaitsPayment(o);
    final payAction = o.actions?['pay'];
    final reportAction = o.actions?['report_problem'];
    // The server's list says what can be done; older answers fall back to
    // the order's status.
    final canReport =
        o.actions == null ? pay && o.problemKind == null && o.paymentStatus != 'pending' : (reportAction?.available ?? false);
    final photo = o.hasArrivalPhoto;
    final cancel = o.status == 'accepted' && o.unchosenChoiceOpen;
    if (!pay && !photo && !cancel && reportAction == null) return const SizedBox.shrink();
    final busy = _busy != null;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (pay)
            ElevatedButton.icon(
              onPressed: busy || payAction?.available == false ? null : _pay,
              icon: _busy == 'pay' ? _spinner(Colors.white) : const Icon(Icons.account_balance_wallet_outlined),
              label: TrText(
                o.paymentStatus == 'pending' ? 'Continue paying with GCash' : 'Pay with GCash',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: BuyerColors.orange,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          OrderActionNote(payAction),
          OrderActionNote(reportAction),
          if (photo || canReport)
            Wrap(
              spacing: 4,
              children: [
                if (photo)
                  TextButton.icon(
                    onPressed: busy ? null : _photo,
                    icon: _busy == 'photo' ? _spinner(BuyerColors.orange) : const Icon(Icons.photo_outlined, size: 18),
                    label: const TrText('See arrival photo'),
                    style: TextButton.styleFrom(foregroundColor: BuyerColors.orange),
                  ),
                if (photo)
                  TextButton.icon(
                    onPressed: busy ? null : _proof,
                    icon: _busy == 'proof' ? _spinner(BuyerColors.orange) : const Icon(Icons.verified_outlined, size: 18),
                    label: const TrText('Proof of delivery (PDF)'),
                    style: TextButton.styleFrom(foregroundColor: BuyerColors.orange),
                  ),
                if (canReport)
                  TextButton.icon(
                    onPressed: busy ? null : _report,
                    icon: const Icon(Icons.report_outlined, size: 18),
                    label: const TrText('Report a problem'),
                    style: TextButton.styleFrom(foregroundColor: AppColors.ink(Colors.red.shade700)),
                  ),
              ],
            ),
          if (cancel)
            OutlinedButton(
              onPressed: busy ? null : _cancelUnchosen,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 46),
                side: BorderSide(color: Colors.red.shade400),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _busy == 'cancel'
                  ? _spinner(Colors.red)
                  : TrText('Cancel order (free)', style: TextStyle(color: AppColors.ink(Colors.red.shade600), fontWeight: FontWeight.bold)),
            ),
        ],
      ),
    );
  }
}

/// Short, damaged or wrong produce, with a note. Pops with the updated
/// order once the report was sent.
class _ReportProblemDialog extends StatefulWidget {
  final int orderId;
  const _ReportProblemDialog({required this.orderId});

  @override
  State<_ReportProblemDialog> createState() => _ReportProblemDialogState();
}

class _ReportProblemDialogState extends State<_ReportProblemDialog> {
  static const _kinds = [
    ('short', 'Less than I ordered'),
    ('damaged', 'Damaged or spoiled'),
    ('wrong', 'Wrong produce'),
  ];

  final TextEditingController _note = TextEditingController();
  String? _kind;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final note = _note.text.trim();
    if (_kind == null) {
      setState(() => _error = 'Choose what is wrong.');
      return;
    }
    if (note.isEmpty) {
      setState(() => _error = 'Tell us what happened.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final result = await BuyerOrderService.instance.reportProblem(widget.orderId, kind: _kind!, note: note);
    if (!mounted) return;
    if (result.success) {
      Navigator.pop(context, result.data);
      return;
    }
    setState(() {
      _sending = false;
      _error = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: TrText('Report a problem • Order #{id}', values: {'id': widget.orderId}),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TrText(
              'Instead of paying, tell the FTH team what went wrong. They will settle what you pay (from the full amount to nothing). You can report only once.',
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: _kind,
              onChanged: (v) {
                if (!_sending) setState(() => _kind = v);
              },
              child: Column(
                children: [
                  for (final (value, label) in _kinds)
                    RadioListTile<String>(
                      value: value,
                      title: TrText(label),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      activeColor: BuyerColors.orange,
                    ),
                ],
              ),
            ),
            TextField(
              inputFormatters: [CapitalizeInput.sentences],
              textCapitalization: TextCapitalization.sentences,
              controller: _note,
              enabled: !_sending,
              maxLength: 1000,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: context.tr('What happened?'),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            if (_error != null) TrText(_error!, style: TextStyle(color: AppColors.ink(Colors.red.shade700), fontSize: 13)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _sending ? null : () => Navigator.pop(context), child: const TrText('Back')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: BuyerColors.orange, foregroundColor: Colors.white),
          onPressed: _sending ? null : _send,
          child: _sending
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const TrText('Send report'),
        ),
      ],
    );
  }
}
