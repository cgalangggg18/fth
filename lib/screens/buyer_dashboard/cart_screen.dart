import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/buyer_order.dart';
import '../../models/cart_item.dart';
import '../../providers/cart_provider.dart';
import '../../providers/order_provider.dart';
import '../../services/buyer_order_service.dart';
import '../../services/listing_management_service.dart' show apiDate;
import '../../utils/crop_status.dart';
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

  const _LineResult({required this.name, required this.kg, required this.placed, required this.message});
}

/// Earliest delivery date the server accepts. It refuses dates before its
/// own today, and it runs on UTC, so this is the later of the phone's date
/// and the UTC date (in the Philippines that is simply today).
DateTime _earliestDeliveryDate() {
  final now = DateTime.now();
  final local = DateUtils.dateOnly(now);
  final utc = now.toUtc();
  final server = DateTime(utc.year, utc.month, utc.day);
  return server.isAfter(local) ? server : local;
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
        ));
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
    if (placedCount > 0) unawaited(orders.refresh());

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
    final first = _earliestDeliveryDate();
    final last = DateTime(first.year + 2, first.month, first.day);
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
      helpText: 'Requested delivery date',
    );
    if (picked == null || !mounted) return;
    _setDeliveryDate(cart, item.listingId, picked);
  }

  /// Saves the line's delivery date and drops its old date error.
  void _setDeliveryDate(CartProvider cart, String listingId, DateTime? date) {
    cart.setDeliveryDate(listingId, date);
    if (_lineErrors.containsKey(listingId)) setState(() => _lineErrors.remove(listingId));
  }

  /// The server refuses delivery dates in the past. A date picked earlier
  /// may have passed since, so check every line before sending anything.
  /// Returns false (and marks the lines) when a date must be changed.
  bool _deliveryDatesStillValid(List<CartItem> lines) {
    final earliest = _earliestDeliveryDate();
    final passed = lines.where((l) => l.deliveryDate != null && l.deliveryDate!.isBefore(earliest)).toList();
    if (passed.isEmpty) return true;
    setState(() {
      for (final line in passed) {
        _lineErrors[line.listingId] =
            'The delivery date ${BuyerFormat.date(line.deliveryDate!)} has passed. Pick a new date or clear it.';
      }
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Change the delivery dates marked in red, then place your order again.')));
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
                    child: ListView(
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
                            onRemove: () {
                              setState(() => _lineErrors.remove(item.listingId));
                              cart.removeItem(item.listingId);
                            },
                            onPickDate: (suggestion) => _pickDate(item, suggestion),
                            onSetDate: (date) => _setDeliveryDate(cart, item.listingId, date),
                          ),
                        _buildDeliveryCompanySection(),
                      ],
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
        // Scrolls when very large text makes the summary taller than its room.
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
              const SizedBox(height: 6),
              Text(
                'At the farmers\' listed prices. Each item is sent as its own order and the server confirms the final amount.',
                style: TextStyle(color: Colors.grey[600], fontSize: 11.5),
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
    final status = CropStatusResolver.of(crop);
    final seller = [crop.farmerName, crop.farmName].whereType<String>().toSet().join(' • ');
    final earliest = _earliestDeliveryDate();
    final DateTime? suggestion = (status != CropStatus.ready && crop.hasHarvestDate && !crop.harvestDate.isBefore(earliest))
        ? crop.harvestDate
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
                        // Shrinks instead of overflowing at large text sizes.
                        FittedBox(fit: BoxFit.scaleDown, child: CropStatusBadge(status: status)),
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
                    Text('Subtotal', style: TextStyle(color: Colors.grey[600], fontSize: 11.5)),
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
                fontSize: 11.5,
              ),
            ),
          ),
          const Divider(height: 20),
          Row(
            children: [
              Icon(Icons.event_outlined, size: 18, color: Colors.grey[700]),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.deliveryDate == null
                      ? 'Delivery date: Not set (optional)'
                      : 'Delivery date: ${BuyerFormat.date(item.deliveryDate!)}',
                  style: TextStyle(fontSize: 13, color: Colors.grey[800]),
                ),
              ),
              TextButton(
                onPressed: widget.enabled ? () => widget.onPickDate(suggestion) : null,
                child: Text(item.deliveryDate == null ? 'Set' : 'Change', style: const TextStyle(color: Colors.orange)),
              ),
              if (item.deliveryDate != null)
                IconButton(
                  tooltip: 'Clear date',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: widget.enabled ? () => widget.onSetDate(null) : null,
                ),
            ],
          ),
          if (item.deliveryDate == null && suggestion != null)
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: Icon(Icons.agriculture, size: 16, color: status.color),
                label: Text('Use expected harvest: ${BuyerFormat.date(suggestion)}'),
                labelStyle: TextStyle(color: status.color, fontSize: 12),
                backgroundColor: status.background,
                side: BorderSide.none,
                onPressed: widget.enabled ? () => widget.onSetDate(suggestion) : null,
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
