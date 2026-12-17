import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_order.dart';
import '../../models/cart_item.dart';
import '../../providers/cart_provider.dart';
import '../../providers/order_provider.dart';
import '../../services/buyer_order_service.dart';
import '../../services/crop_service.dart' show CropService, MarketplaceException;
import '../../services/listing_management_service.dart' show apiDate;
import '../../utils/delivery_estimate.dart';
import 'add_to_cart_sheet.dart';
import 'buyer_session.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';
import 'order_tracking_screen.dart' show DeliveryCompanyNames;

/// Cart and checkout. Each cart line is sent as its own order to
/// POST /api/businesses/v2/orders/.
class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

/// What happened to one cart line during checkout.
class _LineResult {
  final String name;
  final double kg;
  final bool placed;
  final String message;

  /// Estimated delivery of a placed line ("Jan 12–14, 2027"), if known.
  final String? delivery;

  const _LineResult({
    required this.name,
    required this.kg,
    required this.placed,
    required this.message,
    this.delivery,
  });
}

/// Why [item] cannot be ordered right now (missing harvest date, sold out,
/// or a delivery date outside the harvest/estimated window), or null when ok.
String? _lineValidationMessage(CartItem item) {
  final unavailable = CartProvider.unavailableReason(item.crop);
  if (unavailable != null) return unavailable;

  final date = item.deliveryDate;
  if (date == null || !isOutsideDeliveryWindow(item.crop, date)) return null;
  final earliest = BuyerFormat.date(earliestDeliveryDate(item.crop));
  final latest = BuyerFormat.date(latestDeliveryDate(item.crop));
  if (isTooEarlyForDelivery(item.crop, date)) {
    if (date.isBefore(serverToday())) {
      return 'The delivery date ${BuyerFormat.date(date)} has passed. '
          'Pick between $earliest and $latest, or clear it.';
    }
    return 'The delivery date ${BuyerFormat.date(date)} is before the farmer\'s harvest. '
        'Pick between $earliest and $latest, or clear it.';
  }
  return 'The delivery date ${BuyerFormat.date(date)} is outside the harvest estimated window. '
      'Pick between $earliest and $latest, or clear it.';
}

class _CartScreenState extends State<CartScreen> {
  final BuyerOrderService _service = BuyerOrderService.instance;

  bool _placing = false;
  String? _progressText;

  /// Last server message per listing id for lines that were not placed.
  final Map<String, String> _lineErrors = {};

  // Delivery companies (optional, loaded lazily).
  List<BuyerDeliveryCompany>? _companies;
  bool _companiesLoading = false;
  String? _companiesError;
  int? _companyId; // null = no preference

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Provider.of<CartProvider>(context, listen: false).itemCount > 0) _loadCompanies();
    });
  }

  Future<void> _loadCompanies() async {
    if (_companiesLoading) return;
    setState(() {
      _companiesLoading = true;
      _companiesError = null;
    });
    final result = await _service.fetchDeliveryCompanies();
    // The Orders tab shows these names: orders only carry the company's id.
    if (result.success) DeliveryCompanyNames.remember(result.data ?? const []);
    if (!mounted) return;
    setState(() {
      _companiesLoading = false;
      if (result.success) {
        _companies = result.data ?? const [];
        if (_companyId != null && !_companies!.any((c) => c.id == _companyId)) _companyId = null;
      } else {
        _companies = null;
        _companyId = null;
        _companiesError = result.message;
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Checkout
  // ---------------------------------------------------------------------------

  Future<void> _placeOrders() async {
    if (_placing) return;
    FocusScope.of(context).unfocus();
    final cart = Provider.of<CartProvider>(context, listen: false);
    final orders = Provider.of<OrderProvider>(context, listen: false);
    final lines = cart.lines;
    if (lines.isEmpty) return;
    if (!_deliveryDatesStillValid(lines)) return;

    setState(() {
      _placing = true;
      _lineErrors.clear();
    });

    final results = <_LineResult>[];
    String? sessionMessage;

    for (var i = 0; i < lines.length; i++) {
      final item = lines[i];
      final listingId = item.listingId;
      final name = item.crop.buyerDisplayName;
      final kg = item.quantityKg;
      if (cart.itemFor(listingId) == null) continue;

      setState(() => _progressText = 'Placing ${i + 1} of ${lines.length}...');

      final numericId = int.tryParse(listingId);
      if (numericId == null) {
        const msg = 'This listing has no valid listing number, so it cannot be ordered.';
        _lineErrors[listingId] = msg;
        results.add(_LineResult(name: name, kg: kg, placed: false, message: msg));
        continue;
      }

      final key = cart.ensureIdempotencyKey(listingId);
      final date = item.deliveryDate == null ? null : apiDate(item.deliveryDate!);

      var res = await _service.createOrder(
        listingId: numericId,
        quantityKg: kg,
        deliveryDate: date,
        deliveryCompanyId: _companyId,
        idempotencyKey: key,
      );
      if (!mounted) return;

      if (res.outcome == OrderCreateOutcome.repeatConfirmationRequired) {
        final placeAnyway = await _confirmRepeat(item, res);
        if (!mounted) return;
        if (!placeAnyway) {
          const msg = 'Not placed: you chose not to repeat this order. It is still in your cart.';
          _lineErrors[listingId] = msg;
          results.add(_LineResult(name: name, kg: kg, placed: false, message: msg));
          continue;
        }
        setState(() => _progressText = 'Placing ${i + 1} of ${lines.length} (confirmed)...');
        // Same idempotency key, now with confirm_repeat.
        res = await _service.createOrder(
          listingId: numericId,
          quantityKg: kg,
          deliveryDate: date,
          deliveryCompanyId: _companyId,
          idempotencyKey: key,
          confirmRepeat: true,
        );
        if (!mounted) return;
      }

      if (res.isSuccess) {
        final code = res.order?.displayCode;
        final ref = (code == null || code == 'Order') ? '' : ' (Order $code)';
        results.add(_LineResult(
          name: name,
          kg: kg,
          placed: true,
          message: res.outcome == OrderCreateOutcome.replayed ? 'Already placed earlier$ref.' : 'Placed$ref.',
          delivery: estimateForCrop(item.crop, chosenDate: item.deliveryDate)?.label,
        ));
        // Buying the last kg takes the listing out of the feed; the Orders
        // tab still needs its name and harvest date.
        SeenListings.remember([item.crop]);
        cart.removeItem(listingId);
        continue;
      }

      _lineErrors[listingId] = res.message;
      results.add(_LineResult(name: name, kg: kg, placed: false, message: res.message));

      if (res.outcome == OrderCreateOutcome.authExpired) {
        sessionMessage = res.message;
        for (final rest in lines.skip(i + 1)) {
          results.add(_LineResult(
            name: rest.crop.buyerDisplayName,
            kg: rest.quantityKg,
            placed: false,
            message: 'Not sent: please log in again first.',
          ));
        }
        break;
      }
      if (res.isDefiniteRejection) cart.resetIdempotencyKey(listingId);
    }

    if (!mounted) return;
    setState(() {
      _placing = false;
      _progressText = null;
    });

    final placedCount = results.where((r) => r.placed).length;
    if (placedCount > 0) {
      // The Orders tab shows the new orders, and every listing screen the
      // stock that is left now.
      unawaited(orders.refresh());
      unawaited(reloadFeedAfterStockChange());
    }

    await _showSummary(results, remaining: cart.itemCount);
    if (!mounted) return;
    if (sessionMessage != null) {
      await BuyerSession.showSessionExpired(context, message: sessionMessage);
    }
  }

  Future<bool> _confirmRepeat(CartItem item, OrderCreateResult res) async {
    final ids = res.existingOrderIds.map((id) => id.startsWith('#') ? id : '#$id').join(', ');
    final answer = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Order this again?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${item.crop.buyerDisplayName} • ${BuyerFormat.kg(item.quantityKg)}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(res.message),
            if (ids.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Existing order${res.existingOrderIds.length == 1 ? '' : 's'}: $ids',
                  style: TextStyle(color: Colors.grey[700], fontSize: 13)),
            ],
            const SizedBox(height: 8),
            const Text('Do you want to place another order anyway?'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Skip this item')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange[700], foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Place anyway'),
          ),
        ],
      ),
    );
    return answer == true;
  }

  Future<void> _showSummary(List<_LineResult> results, {required int remaining}) async {
    if (results.isEmpty) return;
    final placed = results.where((r) => r.placed).length;
    final failed = results.length - placed;

    final String title;
    if (failed == 0) {
      title = placed == 1 ? 'Order placed' : 'Orders placed';
    } else if (placed == 0) {
      title = 'Order not placed';
    } else {
      title = 'Some items need attention';
    }

    final viewOrders = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final r in results)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        r.placed ? Icons.check_circle : Icons.error_outline,
                        color: r.placed ? const Color(0xFF2E7D32) : Colors.orange[800],
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${r.name} • ${BuyerFormat.kg(r.kg)}',
                                style: const TextStyle(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 2),
                            Text(
                              r.message,
                              style: TextStyle(
                                fontSize: 13,
                                color: r.placed ? Colors.grey[700] : Colors.red[800],
                              ),
                            ),
                            if (r.placed && r.delivery != null)
                              Text(
                                'Estimated delivery: ${r.delivery}',
                                style: const TextStyle(fontSize: 13, color: Colors.black87, fontWeight: FontWeight.w600),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (remaining > 0 && failed > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Items that were not placed stay in your cart so you can fix them and try again.',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(remaining > 0 ? 'Back to cart' : 'Close'),
          ),
          if (placed > 0)
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange[700], foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('View my orders'),
            ),
        ],
      ),
    );
    if (viewOrders == true && mounted) {
      BuyerSession.showDashboardTab(context, BuyerSession.ordersTab);
    }
  }

  Future<void> _pickDate(CartItem item, DateTime? suggestion) async {
    if (!item.crop.hasHarvestDate) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(CartProvider.unavailableReason(item.crop)!)));
      return;
    }
    // Only dates inside the harvest/estimated delivery window can be picked.
    final first = earliestDeliveryDate(item.crop);
    final last = latestDeliveryDate(item.crop);
    // showDatePicker asserts if initialDate is outside first..last.
    var initial = item.deliveryDate ?? suggestion ?? first;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final cart = Provider.of<CartProvider>(context, listen: false);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      // Short, so it fits the picker's one-line header.
      helpText: 'Delivery ${BuyerFormat.shortDate(first)} – ${BuyerFormat.shortDate(last)}',
    );
    if (picked == null || !mounted) return;
    _setDeliveryDate(cart, item.listingId, picked);
  }

  /// Pull to refresh: the latest price and stock of every cart line, and
  /// the delivery companies again if they didn't load.
  Future<void> _refreshCart() async {
    if (_placing) return;
    final cart = Provider.of<CartProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      cart.syncWithListings(await CropService.loadMarketplaceListings());
    } catch (e) {
      if (!mounted) return;
      if (e is MarketplaceException && e.needsLogin) {
        await BuyerSession.showSessionExpired(context, message: e.message);
        return;
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(e is MarketplaceException ? e.message : 'Couldn\'t check the latest prices. Please try again.'),
        ));
    }
    if (mounted && (_companies == null || _companiesError != null)) await _loadCompanies();
  }

  /// Removes a line and offers "Undo" for a few seconds, so one wrong tap
  /// doesn't lose the kg and the delivery date the buyer entered.
  void _removeLine(CartProvider cart, CartItem item) {
    final index = cart.lines.indexOf(item);
    final removed = cart.removeItem(item.listingId);
    if (removed == null) return;
    setState(() => _lineErrors.remove(item.listingId));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Removed ${removed.crop.buyerDisplayName} from your cart.'),
        duration: const Duration(seconds: 6),
        // A SnackBar with an action would otherwise stay until it is closed.
        persist: false,
        action: SnackBarAction(
          label: 'UNDO',
          textColor: Colors.orange[200],
          onPressed: () => cart.restoreItem(removed, index: index),
        ),
      ));
  }

  /// Saves the line's delivery date and drops its old date error.
  void _setDeliveryDate(CartProvider cart, String listingId, DateTime? date) {
    cart.setDeliveryDate(listingId, date);
    if (_lineErrors.containsKey(listingId)) setState(() => _lineErrors.remove(listingId));
  }

  /// Checks every cart line before sending anything: crops without a harvest
  /// date cannot be ordered, and any chosen delivery date must fall within the
  /// harvest/estimated window. Returns false (and marks the lines) when a line
  /// needs attention.
  bool _deliveryDatesStillValid(List<CartItem> lines) {
    final invalid = lines.where((l) => _lineValidationMessage(l) != null).toList();
    if (invalid.isEmpty) return true;
    setState(() {
      for (final line in invalid) {
        _lineErrors[line.listingId] = _lineValidationMessage(line)!;
      }
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Fix the items marked in red, then place your order again.')));
    return false;
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final cart = Provider.of<CartProvider>(context);
    final lines = cart.lines;

    return PopScope(
      canPop: !_placing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(const SnackBar(content: Text('Please wait until your order has been sent.')));
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF8F9FA),
        appBar: AppBar(
          title: Text(
            lines.isEmpty ? 'My Cart' : 'My Cart (${lines.length})',
            style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
          ),
          backgroundColor: Colors.white,
          elevation: 0,
          iconTheme: const IconThemeData(color: Colors.black),
        ),
        body: lines.isEmpty
            ? MarketplaceMessage(
                icon: Icons.shopping_cart_outlined,
                title: 'Your cart is empty',
                message: 'Browse farmers\' crops and add the kilograms you need.',
                action: TextButton(
                  onPressed: () => BuyerSession.showDashboardTab(context, BuyerSession.browseTab),
                  child: const Text('Browse crops', style: TextStyle(color: Colors.orange)),
                ),
              )
            : Column(
                children: [
                  Expanded(
                    // Pull down to check the latest price and stock.
                    child: RefreshIndicator(
                      color: BuyerColors.orange,
                      onRefresh: _refreshCart,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        children: [
                          for (final item in lines)
                            _CartLineTile(
                              key: ValueKey(item.listingId),
                              item: item,
                              enabled: !_placing,
                              errorMessage: _lineErrors[item.listingId],
                              onQuantity: (kg) {
                                cart.updateQuantity(item.listingId, kg);
                                if (_lineErrors.containsKey(item.listingId)) {
                                  setState(() => _lineErrors.remove(item.listingId));
                                }
                              },
                              onRemove: () => _removeLine(cart, item),
                              onPickDate: (suggestion) => _pickDate(item, suggestion),
                              onSetDate: (date) => _setDeliveryDate(cart, item.listingId, date),
                            ),
                          _buildDeliveryCompanySection(),
                        ],
                      ),
                    ),
                  ),
                  _buildSummary(cart),
                ],
              ),
      ),
    );
  }

  Widget _buildDeliveryCompanySection() {
    Widget content;
    if (_companiesLoading) {
      content = Row(
        children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.orange)),
          const SizedBox(width: 12),
          Text('Loading delivery companies...', style: TextStyle(color: Colors.grey[700])),
        ],
      );
    } else if (_companiesError != null) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Delivery companies could not be loaded ($_companiesError). '
            'Your order will be placed without a delivery company preference.',
            style: TextStyle(color: Colors.grey[700], fontSize: 12.5),
          ),
          TextButton.icon(
            onPressed: _placing ? null : _loadCompanies,
            icon: const Icon(Icons.refresh, size: 18, color: Colors.orange),
            label: const Text('Try again', style: TextStyle(color: Colors.orange)),
          ),
        ],
      );
    } else if (_companies == null) {
      content = const SizedBox.shrink();
    } else if (_companies!.isEmpty) {
      content = Text(
        'No delivery companies are listed right now. Your order will be placed without a preference.',
        style: TextStyle(color: Colors.grey[700], fontSize: 12.5),
      );
    } else {
      content = DropdownButtonFormField<int?>(
        initialValue: _companyId,
        isExpanded: true,
        decoration: InputDecoration(
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        ),
        items: [
          const DropdownMenuItem<int?>(value: null, child: Text('No preference')),
          for (final c in _companies!)
            DropdownMenuItem<int?>(
              value: c.id,
              child: Text(
                c.estimatedDays == null ? c.name : '${c.name} (${c.estimatedDays})',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: _placing ? null : (value) => setState(() => _companyId = value),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.local_shipping_outlined, color: Colors.orange, size: 20),
              SizedBox(width: 8),
              Expanded(child: Text('Delivery company (optional)', style: TextStyle(fontWeight: FontWeight.bold))),
            ],
          ),
          const SizedBox(height: 10),
          content,
        ],
      ),
    );
  }

  /// "Estimated delivery": the window of a single item, or the date by
  /// which every item should have arrived (the latest of all lines).
  Widget _buildDeliverySummary(CartProvider cart) {
    final estimates = cart.deliveryEstimates().values.toList();
    final known = estimates.whereType<DeliveryEstimate>().toList();

    final String value;
    if (known.isEmpty) {
      value = 'after the harvest (no harvest date set yet)';
    } else if (estimates.length == 1) {
      value = known.first.label;
    } else {
      final latest = known.map((e) => e.to).reduce((a, b) => a.isAfter(b) ? a : b);
      value = known.length == estimates.length
          ? 'all items by ${BuyerFormat.date(latest)}'
          : 'by ${BuyerFormat.date(latest)}, except crops with no harvest date yet';
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.local_shipping_outlined, size: 18, color: BuyerColors.orange),
        const SizedBox(width: 6),
        // One text, so it wraps instead of overflowing with large text.
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: 'Estimated delivery: ', style: TextStyle(color: Colors.grey[700])),
                TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            style: const TextStyle(fontSize: 13),
          ),
        ),
      ],
    );
  }

  Widget _buildSummary(CartProvider cart) {
    return Container(
      // At most about half the screen, so the cart lines stay visible.
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.2),
            spreadRadius: 1,
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Scrolls when very large text makes the summary taller than its
            // room; the button below always stays visible.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Estimated total', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                              Text(
                                '${cart.itemCount} ${cart.itemCount == 1 ? 'item' : 'items'} • ${BuyerFormat.kg(cart.totalKg)}',
                                style: TextStyle(color: Colors.grey[600], fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            BuyerFormat.peso(cart.totalAmount),
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.orange),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _buildDeliverySummary(cart),
                    const SizedBox(height: 6),
                    Text(
                      'At the farmers\' listed prices. Each item is sent as its own order and the server confirms the final amount.',
                      style: TextStyle(color: Colors.grey[600], fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: (_placing || cart.itemCount == 0) ? null : _placeOrders,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  disabledBackgroundColor: Colors.orange[200],
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _placing
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              _progressText ?? 'Placing order...',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                          ),
                        ],
                      )
                    : Text(
                        cart.itemCount > 1 ? 'PLACE ${cart.itemCount} ORDERS' : 'PLACE ORDER',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 15),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One cart line: photo, farmer, kg editor capped at stock, subtotal,
/// optional delivery date and the last checkout error.
class _CartLineTile extends StatefulWidget {
  final CartItem item;
  final bool enabled;
  final String? errorMessage;
  final ValueChanged<double> onQuantity;
  final VoidCallback onRemove;
  final ValueChanged<DateTime?> onPickDate;
  final ValueChanged<DateTime?> onSetDate;

  const _CartLineTile({
    super.key,
    required this.item,
    required this.enabled,
    required this.errorMessage,
    required this.onQuantity,
    required this.onRemove,
    required this.onPickDate,
    required this.onSetDate,
  });

  @override
  State<_CartLineTile> createState() => _CartLineTileState();
}

class _CartLineTileState extends State<_CartLineTile> {
  late final TextEditingController _controller;
  final FocusNode _focus = FocusNode();
  String? _fieldError;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: BuyerFormat.kgNumber(widget.item.quantityKg));
    _focus.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _CartLineTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follow changes made elsewhere (add-to-cart sheet, stock refresh).
    if (!_focus.hasFocus && parseKg(_controller.text) != widget.item.quantityKg) {
      _controller.text = BuyerFormat.kgNumber(widget.item.quantityKg);
      _fieldError = null;
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (_focus.hasFocus || !mounted) return;
    // Leaving the field: show what is really in the cart.
    setState(() {
      _controller.text = BuyerFormat.kgNumber(widget.item.quantityKg);
      _fieldError = null;
    });
  }

  void _onChanged(String text) {
    final max = CartProvider.maxKgFor(widget.item.crop);
    final v = parseKg(text);
    String? error;
    if (max <= 0) {
      error = 'No stock available';
    } else if (text.trim().isEmpty) {
      error = 'Enter kg';
    } else if (v == null || v <= 0) {
      error = 'Enter more than 0 kg';
    } else if (v > max) {
      error = 'Only ${BuyerFormat.kg(max)} available';
      widget.onQuantity(max);
    } else {
      widget.onQuantity(v);
    }
    setState(() => _fieldError = error);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final crop = item.crop;
    final max = CartProvider.maxKgFor(crop);
    final seller = [crop.farmerName, crop.farmName].whereType<String>().toSet().join(' • ');
    final harvest = harvestStartOf(crop);
    final earliest = earliestDeliveryDate(crop);
    final latest = latestDeliveryDate(crop);
    // A harvest still to come is offered as a one-tap delivery date.
    final DateTime? suggestion = (harvest != null && harvest.isAfter(serverToday())) ? harvest : null;
    final String windowLabel = '${BuyerFormat.shortDate(earliest)} – ${BuyerFormat.shortDate(latest)}';
    // Why earlier/later days can't be picked.
    final String harvestText;
    if (!crop.hasHarvestDate) {
      harvestText = 'Harvest date not set by the farmer yet';
    } else if (harvestHasStarted(crop)) {
      // The farmer's "Harvesting" update wins over a later planned date.
      harvestText = crop.harvestDate.isAfter(serverToday())
          ? 'Harvest started early (planned ${BuyerFormat.date(crop.harvestDate)}) · delivery $windowLabel'
          : 'Harvest has started · delivery $windowLabel';
    } else {
      final range = crop.harvestEndDate != null
          ? '${BuyerFormat.shortDate(crop.harvestDate)} – ${BuyerFormat.date(crop.harvestEndDate!)}'
          : BuyerFormat.date(crop.harvestDate);
      harvestText = 'Harvest: $range · delivery $windowLabel';
    }
    final noHarvestInfo = !crop.hasHarvestDate;
    final estimate = estimateForCrop(crop, chosenDate: item.deliveryDate);
    // A picked date outside the window (shown before checkout too when no
    // checkout error or unavailable reason already shows).
    final dateWarning = (widget.errorMessage == null && CartProvider.unavailableReason(crop) == null)
        ? _lineValidationMessage(item)
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: widget.errorMessage != null ? Colors.red.shade200 : Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(width: 64, height: 64, child: CropPhoto(crop: crop, iconSize: 28)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      crop.buyerTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    if (crop.buyerDescription != null)
                      Text(
                        crop.buyerDescription!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.grey[700], fontSize: 13),
                      ),
                    Text(
                      // "Farmer" / "Verified farmer", like the other screens.
                      seller.isEmpty ? crop.buyerSellerName : seller,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.grey[600], fontSize: 12.5),
                    ),
                    const SizedBox(height: 2),
                    // Wrap, not Row: price + a long status label overflow
                    // a ~180px column on narrow phones.
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          BuyerFormat.pricePerKg(crop.price),
                          style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        // "On sale" / "Pre-order"; shrinks at large text sizes.
                        SaleStatusBadge(crop: crop, compact: true),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                onPressed: widget.enabled ? widget.onRemove : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KgQuantityField(
                controller: _controller,
                focusNode: _focus,
                max: max,
                compact: true,
                enabled: widget.enabled && max > 0,
                errorText: _fieldError,
                onChanged: _onChanged,
                onEditingComplete: () => _focus.unfocus(),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('Subtotal', style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                    Text(
                      BuyerFormat.peso(item.subtotal),
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 2),
            child: Text(
              CartProvider.unavailableReason(crop) ?? 'Available: ${BuyerFormat.kg(max)}',
              style: TextStyle(
                color: CartProvider.unavailableReason(crop) != null ? Colors.red[700] : Colors.grey[600],
                fontSize: 12,
              ),
            ),
          ),
          const Divider(height: 20),
          Row(
            children: [
              Icon(Icons.event_outlined, size: 18, color: Colors.grey[700]),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.deliveryDate == null
                          ? 'Delivery date: Not set (optional)'
                          : 'Delivery date: ${BuyerFormat.date(item.deliveryDate!)}',
                      style: TextStyle(fontSize: 13, color: Colors.grey[800]),
                    ),
                    // With no date picked, when it should arrive anyway.
                    if (item.deliveryDate == null)
                      Text(
                        estimate == null
                            ? 'Estimated delivery: after the harvest (no date yet)'
                            : 'Estimated delivery: ${estimate.label}',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
              TextButton(
                onPressed: (widget.enabled && crop.hasHarvestDate) ? () => widget.onPickDate(suggestion) : null,
                child: Text(
                  item.deliveryDate == null ? 'Set' : 'Change',
                  style: TextStyle(color: crop.hasHarvestDate ? Colors.orange : Colors.grey),
                ),
              ),
              if (item.deliveryDate != null)
                IconButton(
                  tooltip: 'Clear date',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: widget.enabled ? () => widget.onSetDate(null) : null,
                ),
            ],
          ),
          // Why earlier days can't be picked: the farmer's harvest date.
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.agriculture, size: 18, color: Colors.grey[600]),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    harvestText,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: noHarvestInfo ? Colors.grey[500] : Colors.grey[700],
                      fontStyle: noHarvestInfo ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (item.deliveryDate == null && suggestion != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                // A button, not a chip: its label wraps with large text, so
                // the date is never cut off.
                child: OutlinedButton.icon(
                  onPressed: widget.enabled ? () => widget.onSetDate(suggestion) : null,
                  icon: const Icon(Icons.agriculture, size: 16),
                  label: Text(
                    'Use harvest day: ${BuyerFormat.date(suggestion)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: BuyerColors.cream,
                    foregroundColor: SaleStatusBadge.preOrderText,
                    side: const BorderSide(color: BuyerColors.creamBorder),
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
            ),
          if (dateWarning != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded, size: 18, color: Colors.red[700]),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(dateWarning, style: TextStyle(color: Colors.red[800], fontSize: 12.5)),
                  ),
                ],
              ),
            ),
          if (widget.errorMessage != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(10)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, size: 18, color: Colors.red[700]),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(widget.errorMessage!, style: TextStyle(color: Colors.red[800], fontSize: 12.5)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
