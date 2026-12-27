import 'dart:async';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/cart_item.dart';
import '../../providers/cart_provider.dart';
import '../../providers/order_provider.dart';
import '../../services/buyer_order_service.dart';
import '../../services/conversation_service.dart';
import '../../services/crop_service.dart' show CropService, MarketplaceException;
import '../../utils/delivery_estimate.dart';
import 'add_to_cart_sheet.dart';
import 'buyer_session.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';
import '../../widgets/more_info.dart';
import '../../widgets/app_header.dart';
import '../../utils/capitalize_input.dart';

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

/// Why [item] cannot be ordered right now (sold out, hidden, no listing
/// number), or null when it can.
String? _lineValidationMessage(CartItem item) => CartProvider.unavailableReason(item.crop);

class _CartScreenState extends State<CartScreen> {
  final BuyerOrderService _service = BuyerOrderService.instance;

  bool _placing = false;
  String? _progressText;

  /// Last server message per listing id for lines that were not placed.
  final Map<String, String> _lineErrors = {};

  /// Order / packaging note per farmer group (key: [_farmerKey]). Sent to
  /// the farmer as a chat message with the order numbers, because the
  /// backend order has no note field.
  final Map<String, String> _notes = {};

  static String _farmerKey(CartItem item) {
    final id = item.crop.farmerId?.trim();
    if (id != null && id.isNotEmpty) return 'farmer:$id';
    final farm = (item.crop.farmName ?? item.crop.farmerName ?? '').trim().toLowerCase();
    return farm.isEmpty ? 'farmer:unknown' : 'farm:$farm';
  }

  /// Cart lines grouped by farmer, keeping the order they were added in.
  static Map<String, List<CartItem>> _groupByFarmer(List<CartItem> lines) {
    final groups = <String, List<CartItem>>{};
    for (final item in lines) {
      groups.putIfAbsent(_farmerKey(item), () => []).add(item);
    }
    return groups;
  }

  Future<void> _editNote(String key, String farmerName) async {
    final controller = TextEditingController(text: _notes[key] ?? '');
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: TrText('Note for $farmerName'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [CapitalizeInput.sentences],
          maxLength: 300,
          decoration: const InputDecoration(hintText: 'e.g. Pack in 25kg sacks, morning delivery'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const TrText('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const TrText('Save', style: TextStyle(color: BuyerColors.orange, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    controller.dispose();
    if (note == null || !mounted) return;
    setState(() {
      final clean = note.trim();
      if (clean.isEmpty) {
        _notes.remove(key);
      } else {
        _notes[key] = clean;
      }
    });
  }

  /// Sends every farmer an automatic chat message about the orders just
  /// placed with them: each order (number, crop, kg, delivery date), the
  /// delivery company, and the buyer's order note when they wrote one.
  /// Returns lines for the summary about problems.
  ///
  /// The farmer also sees the orders in their Orders tab; this message is so
  /// they can reply in the same chat. A failed message never undoes an order.
  Future<List<String>> _sendNotes(Map<String, List<String>> placedByFarmer, Map<String, String> farmerIds) async {
    final problems = <String>[];
    for (final entry in placedByFarmer.entries) {
      final note = _notes[entry.key];
      final hasNote = note != null && note.isNotEmpty;
      final farmerId = farmerIds[entry.key];
      if (farmerId == null) {
        // Unverified farmers can't receive messages; mention it only when
        // the buyer wrote a note that is now not delivered.
        if (hasNote) problems.add('Your note could not be sent: this farmer can\'t receive messages.');
        continue;
      }
      final lines = entry.value.where((r) => r.isNotEmpty).toList();
      final body = StringBuffer(lines.length == 1
          ? 'Hi! I just placed an order on FTH:'
          : 'Hi! I just placed ${lines.length} orders on FTH:');
      for (final line in lines) {
        body.write('\n• $line');
      }
      if (hasNote) body.write('\nNote: $note');
      body.write('\nYou can see the details in your Orders tab.');
      var text = body.toString();
      if (text.length > ConversationService.maxBodyLength) text = text.substring(0, ConversationService.maxBodyLength);
      try {
        final conversation = await ConversationService.buyer.startConversation(farmerId);
        await ConversationService.buyer.sendMessage(conversation.id, body: text);
        _notes.remove(entry.key);
      } on ConversationException catch (e) {
        problems.add(hasNote
            ? 'Your note to the farmer was not sent: ${e.message}'
            : 'The farmer was not sent a chat message about this order (${e.message}). They still see it in their Orders.');
      } catch (_) {
        if (hasNote) problems.add('Your note to the farmer was not sent.');
      }
    }
    return problems;
  }

  // ---------------------------------------------------------------------------
  // Checkout
  // ---------------------------------------------------------------------------

  /// Checkout (v3): prices every line with the server's quote (produce at
  /// the offered price plus the Delivery Fee), shows the totals for a final
  /// yes, then sends each line to its farmer as a proposed Order. Nothing is
  /// held until the farmer accepts, and the buyer pays on receipt.
  Future<void> _placeOrders() async {
    if (_placing) return;
    FocusScope.of(context).unfocus();
    final cart = Provider.of<CartProvider>(context, listen: false);
    final orders = Provider.of<OrderProvider>(context, listen: false);
    final lines = cart.lines;
    if (lines.isEmpty) return;
    if (!_deliveryDatesStillValid(lines)) return;

    final placedByFarmer = <String, List<String>>{};
    final farmerIds = <String, String>{
      for (final item in lines)
        if (item.crop.farmerId != null && item.crop.farmerId!.trim().isNotEmpty) _farmerKey(item): item.crop.farmerId!.trim(),
    };

    setState(() {
      _placing = true;
      _lineErrors.clear();
    });

    // 1. Price every line.
    final quoted = <({CartItem item, int listingId, V3Quote quote})>[];
    String? sessionMessage;
    for (var i = 0; i < lines.length; i++) {
      final item = lines[i];
      setState(() => _progressText = context.trf('Checking prices {n} of {total}...', {'n': i + 1, 'total': lines.length}));
      final numericId = int.tryParse(item.listingId);
      if (numericId == null) {
        _lineErrors[item.listingId] = 'This listing has no valid listing number, so it cannot be ordered.';
        continue;
      }
      final result = await _service.quote(
        listingId: numericId,
        quantityKg: item.quantityKg,
        agreedPricePerKg: item.pricePerKg,
      );
      if (!mounted) return;
      if (result.success && result.data != null) {
        quoted.add((item: item, listingId: numericId, quote: result.data!));
      } else {
        _lineErrors[item.listingId] = result.message;
        if (result.authExpired) {
          sessionMessage = result.message;
          break;
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _placing = false;
      _progressText = null;
    });
    if (sessionMessage != null) {
      await BuyerSession.showSessionExpired(context, message: sessionMessage);
      return;
    }
    if (quoted.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: TrText('Nothing could be priced. See the messages in red on each item.')));
      return;
    }

    // 2. The buyer sees every fee before anything is sent.
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => _ReviewOrdersDialog(lines: quoted, skipped: lines.length - quoted.length),
    );
    if (go != true || !mounted) return;

    // 3. Send the priced lines. Two to 20 go together as one batch, all or
    // nothing (capstone ticket 07); one line, or more than 20, one by one.
    setState(() => _placing = true);
    final results = <_LineResult>[];
    final inCart = [for (final q in quoted) if (cart.itemFor(q.item.listingId) != null) q];
    var batchDone = false;
    if (inCart.length >= 2 && inCart.length <= 20) {
      setState(() => _progressText = context.trf('Sending {total} orders together...', {'total': inCart.length}));
      final batch = await _service.proposeBatch([
        for (final q in inCart)
          (
            listingId: q.listingId,
            quantityKg: q.item.quantityKg,
            agreedPricePerKg: q.item.pricePerKg,
            idempotencyKey: cart.ensureIdempotencyKey(q.item.listingId),
          ),
      ]);
      if (!mounted) return;
      if (batch.success) {
        batchDone = true;
        for (var i = 0; i < inCart.length; i++) {
          final (:item, listingId: _, :quote) = inCart[i];
          final order = i < batch.orders.length ? batch.orders[i] : null;
          final code = order?.displayCode;
          final ref = (code == null || code == 'Order') ? '' : ' (Order $code)';
          if (!batch.replayed) {
            final orderRef = (code == null || code == 'Order') ? 'New order' : 'Order $code';
            placedByFarmer.putIfAbsent(_farmerKey(item), () => []).add(
                  '$orderRef – ${item.crop.buyerDisplayName}, ${BuyerFormat.kg(item.quantityKg)} at ${BuyerFormat.peso(item.pricePerKg)}/kg',
                );
          }
          results.add(_LineResult(
            name: item.crop.buyerDisplayName,
            kg: item.quantityKg,
            placed: true,
            message: batch.replayed ? 'Already sent earlier$ref.' : 'Sent to the farmer$ref. Waiting for them to accept.',
            delivery: quote.deliveryFee != null && quote.deliveryFee! > 0
                ? context.trf('Delivery fee {fee}', {'fee': BuyerFormat.peso(quote.deliveryFee!)})
                : null,
          ));
          SeenListings.remember([item.crop]);
          cart.removeItem(item.listingId);
        }
      } else if (batch.authExpired) {
        batchDone = true;
        sessionMessage = batch.message;
      } else if (!batch.network) {
        // Nothing was sent: each item says what to fix; the others are fine.
        batchDone = true;
        for (var i = 0; i < inCart.length; i++) {
          final item = inCart[i].item;
          final own = i < batch.itemErrors.length ? batch.itemErrors[i] : null;
          final message = own ?? 'Not sent: fix the item marked in red, then send again.';
          if (own != null) {
            _lineErrors[item.listingId] = own;
            final ownCode = i < batch.itemCodes.length ? batch.itemCodes[i] : null;
            if (ownCode == 'request_key_reused' || own.toLowerCase().contains('request key')) cart.resetIdempotencyKey(item.listingId);
          }
          results.add(_LineResult(name: item.crop.buyerDisplayName, kg: item.quantityKg, placed: false, message: message));
        }
        if (batch.itemErrors.every((e) => e == null)) {
          for (final q in inCart) {
            _lineErrors[q.item.listingId] = batch.message;
          }
        }
      }
      // A network failure falls through to sending one by one (same keys,
      // so nothing is sent twice).
    }
    for (var i = 0; !batchDone && i < quoted.length; i++) {
      final (:item, :listingId, :quote) = quoted[i];
      final name = item.crop.buyerDisplayName;
      final kg = item.quantityKg;
      if (cart.itemFor(item.listingId) == null) continue;
      setState(() => _progressText = context.trf('Sending {n} of {total}...', {'n': i + 1, 'total': quoted.length}));

      Future<OrderCreateResult> send() => _service.proposeOrder(
            listingId: listingId,
            quantityKg: kg,
            agreedPricePerKg: item.pricePerKg,
            idempotencyKey: cart.ensureIdempotencyKey(item.listingId),
          );
      var res = await send();
      if (!mounted) return;
      if (res.outcome == OrderCreateOutcome.keyConflict) {
        // The kg or price changed since an earlier try: a new key is safe.
        cart.resetIdempotencyKey(item.listingId);
        res = await send();
        if (!mounted) return;
      }

      if (res.isSuccess) {
        final code = res.order?.displayCode;
        final ref = (code == null || code == 'Order') ? '' : ' (Order $code)';
        if (res.outcome != OrderCreateOutcome.replayed) {
          final orderRef = (code == null || code == 'Order') ? 'New order' : 'Order $code';
          placedByFarmer.putIfAbsent(_farmerKey(item), () => []).add(
                '$orderRef – $name, ${BuyerFormat.kg(kg)} at ${BuyerFormat.peso(item.pricePerKg)}/kg',
              );
        }
        results.add(_LineResult(
          name: name,
          kg: kg,
          placed: true,
          message: res.outcome == OrderCreateOutcome.replayed
              ? 'Already sent earlier$ref.'
              : 'Sent to the farmer$ref. Waiting for them to accept.',
          delivery: quote.deliveryFee != null && quote.deliveryFee! > 0
              ? context.trf('Delivery fee {fee}', {'fee': BuyerFormat.peso(quote.deliveryFee!)})
              : null,
        ));
        SeenListings.remember([item.crop]);
        cart.removeItem(item.listingId);
        continue;
      }

      _lineErrors[item.listingId] = res.message;
      results.add(_LineResult(name: name, kg: kg, placed: false, message: res.message));
      if (res.outcome == OrderCreateOutcome.authExpired) {
        sessionMessage = res.message;
        for (final rest in quoted.skip(i + 1)) {
          results.add(_LineResult(
            name: rest.item.crop.buyerDisplayName,
            kg: rest.item.quantityKg,
            placed: false,
            message: 'Not sent: please log in again first.',
          ));
        }
        break;
      }
      if (res.isDefiniteRejection) cart.resetIdempotencyKey(item.listingId);
    }

    if (!mounted) return;
    setState(() {
      _placing = false;
      _progressText = null;
    });

    final placedCount = results.where((r) => r.placed).length;
    if (placedByFarmer.isNotEmpty) {
      final noteProblems = await _sendNotes(placedByFarmer, farmerIds);
      if (!mounted) return;
      for (final problem in noteProblems) {
        results.add(_LineResult(name: 'Order note', kg: 0, placed: false, message: problem));
      }
    }
    if (placedCount > 0) unawaited(orders.refresh());

    await _showSummary(results, remaining: cart.itemCount);
    if (!mounted) return;
    if (sessionMessage != null) {
      await BuyerSession.showSessionExpired(context, message: sessionMessage);
    }
  }

  /// Asks for the price per kg the buyer offers for [item] (the Agreed
  /// Price the farmer accepts or declines).
  Future<void> _editOffer(CartItem item) async {
    final cart = Provider.of<CartProvider>(context, listen: false);
    final controller = TextEditingController(text: item.pricePerKg.toStringAsFixed(2));
    final result = await showDialog<double?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const TrText('Your price per kg'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.trf('The farmer\'s price is {price}/kg. Offer a different price and the farmer can accept or decline it.', {
                'price': BuyerFormat.peso(item.crop.price),
              }),
              style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                prefixText: '₱ ',
                suffixText: '/kg',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, -1.0),
            child: const TrText('Use the farmer\'s price'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: BuyerColors.orange, foregroundColor: Colors.white),
            onPressed: () {
              final value = double.tryParse(controller.text.trim().replaceAll(',', ''));
              if (value == null || value < 0) return;
              Navigator.pop(dialogContext, value);
            },
            child: const TrText('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || !mounted) return;
    cart.setOfferPrice(item.listingId, result < 0 || result == item.crop.price ? null : result);
    if (_lineErrors.containsKey(item.listingId)) setState(() => _lineErrors.remove(item.listingId));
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
        title: TrText(title),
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
                        color: r.placed ? BuyerColors.orange : Colors.red[700],
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.kg > 0 ? '${context.cropName(r.name)} • ${BuyerFormat.kg(r.kg)}' : context.cropName(r.name),
                                style: const TextStyle(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 2),
                            TrText(
                              r.message,
                              style: TextStyle(
                                fontSize: 13,
                                color: r.placed ? Colors.grey[700] : Colors.red[800],
                              ),
                            ),
                            if (r.placed && r.delivery != null)
                              TrText(
                                r.delivery!,
                                style: TextStyle(fontSize: 13, color: AppColors.text, fontWeight: FontWeight.w600),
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
                  child: TrText(
                    'Items that were not placed stay in your cart so you can fix them and try again.',
                    style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600)),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: TrText(remaining > 0 ? 'Back to cart' : 'Close'),
          ),
          if (placed > 0)
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange[700], foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const TrText('View my orders'),
            ),
        ],
      ),
    );
    if (viewOrders == true && mounted) {
      BuyerSession.showDashboardTab(context, BuyerSession.ordersTab);
    }
  }

  /// Pull to refresh: the latest price and stock of every cart line.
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
          content: TrText(e is MarketplaceException ? e.message : 'Couldn\'t check the latest prices. Please try again.'),
        ));
    }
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
        content: TrText('Removed {crop} from your cart.', values: {'crop': context.cropName(removed.crop.buyerDisplayName)}),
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
      ..showSnackBar(const SnackBar(content: TrText('Fix the items marked in red, then place your order again.')));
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
            ..showSnackBar(const SnackBar(content: TrText('Please wait until your order has been sent.')));
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.page,
        appBar: pageAppBar(
          title: lines.isEmpty ? 'My Cart' : 'My Cart (${lines.length})',
        ),
        body: lines.isEmpty
            ? MarketplaceMessage(
                icon: Icons.shopping_cart_outlined,
                title: 'Your cart is empty',
                message: 'Browse farmers\' crops and add the kilograms you need.',
                action: TextButton(
                  onPressed: () => BuyerSession.showDashboardTab(context, BuyerSession.browseTab),
                  child: const TrText('Browse crops', style: TextStyle(color: BuyerColors.orange)),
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
                          // Grouped by farmer: subtotal and an optional order /
                          // packaging note per farmer.
                          for (final group in _groupByFarmer(lines).entries) ...[
                            _FarmerGroupHeader(
                              farmerName: group.value.first.crop.farmerName ?? group.value.first.crop.farmName ?? 'Farmer',
                              farmName: group.value.first.crop.farmName,
                              itemCount: group.value.length,
                              subtotal: group.value.fold<double>(0, (sum, i) => sum + i.subtotal),
                              totalKg: group.value.fold<double>(0, (sum, i) => sum + i.quantityKg),
                              note: _notes[group.key],
                              enabled: !_placing,
                              onEditNote: () => _editNote(
                                group.key,
                                group.value.first.crop.farmerName ?? group.value.first.crop.farmName ?? 'the farmer',
                              ),
                            ),
                            for (final item in group.value)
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
                                onEditOffer: () => _editOffer(item),
                              ),
                          ],
                          const _HowOrderingWorks(),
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
                TextSpan(text: 'Estimated delivery: ', style: TextStyle(color: AppColors.ink(Colors.grey.shade700))),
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
        color: AppColors.surface,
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
                              const TrText('Produce total', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                              TrText(
                                '${cart.itemCount} ${cart.itemCount == 1 ? 'item' : 'items'} • ${BuyerFormat.kg(cart.totalKg)}',
                                style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: TrText(
                            BuyerFormat.peso(cart.totalAmount),
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: BuyerColors.orange),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _buildDeliverySummary(cart),
                    const SizedBox(height: 6),
                    const MoreInfo(
                      summary: 'Before delivery fees',
                      boxed: false,
                      color: BuyerColors.orange,
                      details: ['At your offered prices, before delivery fees. You see every fee before anything is sent.'],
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
                  backgroundColor: BuyerColors.orange,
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
                            child: TrText(
                              _progressText ?? 'Placing order...',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                          ),
                        ],
                      )
                    : TrText(
                        cart.itemCount > 1 ? 'REVIEW ${cart.itemCount} ORDERS' : 'REVIEW ORDER',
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
/// the price the buyer offers and the last checkout error.
class _CartLineTile extends StatefulWidget {
  final CartItem item;
  final bool enabled;
  final String? errorMessage;
  final ValueChanged<double> onQuantity;
  final VoidCallback onRemove;
  final VoidCallback onEditOffer;

  const _CartLineTile({
    super.key,
    required this.item,
    required this.enabled,
    required this.errorMessage,
    required this.onQuantity,
    required this.onRemove,
    required this.onEditOffer,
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
      error = BuyerFormat.onlyStock(max, preorder: widget.item.crop.isPreorder);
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
    final earliest = earliestDeliveryDate(crop);
    final latest = latestDeliveryDate(crop);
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

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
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
                      context.cropName(crop.buyerTitle),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    if (crop.buyerDescription != null)
                      TrText(
                        crop.buyerDescription!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppColors.ink(Colors.grey.shade700), fontSize: 13),
                      ),
                    TrText(
                      // "Farmer" / "Verified farmer", like the other screens.
                      seller.isEmpty ? crop.buyerSellerName : seller,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12.5),
                    ),
                    const SizedBox(height: 2),
                    // Wrap, not Row: price + a long status label overflow
                    // a ~180px column on narrow phones.
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TrText(
                          BuyerFormat.pricePerKg(crop.price),
                          style: const TextStyle(color: BuyerColors.orange, fontWeight: FontWeight.w600, fontSize: 13),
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
                    TrText('Subtotal', style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12)),
                    TrText(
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
            child: TrText(
              CartProvider.unavailableReason(crop) ?? 'Available: ${BuyerFormat.kg(max)}',
              style: TextStyle(
                color: CartProvider.unavailableReason(crop) != null ? Colors.red[700] : AppColors.ink(Colors.grey.shade600),
                fontSize: 12,
              ),
            ),
          ),
          const Divider(height: 20),
          // The price the buyer offers (v3 Agreed Price).
          Row(
            children: [
              Icon(Icons.sell_outlined, size: 18, color: AppColors.ink(Colors.grey.shade700)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.hasOwnOffer
                      ? context.trf('Your price: {price}/kg (farmer\'s price {listed})', {
                          'price': BuyerFormat.peso(item.pricePerKg),
                          'listed': BuyerFormat.peso(crop.price),
                        })
                      : context.trf('Price: {price}/kg (the farmer\'s price)', {'price': BuyerFormat.peso(item.pricePerKg)}),
                  style: TextStyle(
                    fontSize: 13,
                    color: item.hasOwnOffer ? Colors.orange.shade900 : AppColors.ink(Colors.grey.shade800),
                    fontWeight: item.hasOwnOffer ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ),
              TextButton(
                onPressed: widget.enabled ? widget.onEditOffer : null,
                child: const TrText('Offer a price', style: TextStyle(color: BuyerColors.orange)),
              ),
            ],
          ),
          // When it can be picked up: the farmer's harvest date.
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.agriculture, size: 18, color: AppColors.ink(Colors.grey.shade600)),
                const SizedBox(width: 6),
                Expanded(
                  child: TrText(
                    harvestText,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: noHarvestInfo ? Colors.grey[500] : AppColors.ink(Colors.grey.shade700),
                      fontStyle: noHarvestInfo ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.errorMessage != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.pale(Colors.red.shade50), borderRadius: BorderRadius.circular(10)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, size: 18, color: Colors.red[700]),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TrText(widget.errorMessage!, style: TextStyle(color: Colors.red[800], fontSize: 12.5)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Farmer heading above that farmer's cart lines: name, item count,
/// subtotal and the optional order / packaging note.
class _FarmerGroupHeader extends StatelessWidget {
  final String farmerName;
  final String? farmName;
  final int itemCount;
  final double subtotal;
  final double totalKg;
  final String? note;
  final bool enabled;
  final VoidCallback onEditNote;

  const _FarmerGroupHeader({
    required this.farmerName,
    required this.farmName,
    required this.itemCount,
    required this.subtotal,
    required this.totalKg,
    required this.note,
    required this.enabled,
    required this.onEditNote,
  });

  @override
  Widget build(BuildContext context) {
    final hasNote = note != null && note!.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
      decoration: BoxDecoration(
        color: AppColors.pale(BuyerColors.cream),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BuyerColors.creamBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.agriculture, color: BuyerColors.orange, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrText(farmerName, style: const TextStyle(fontWeight: FontWeight.bold)),
                    if (farmName != null && farmName != farmerName)
                      TrText(farmName!, style: TextStyle(color: AppColors.ink(Colors.grey.shade700), fontSize: 12)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    TrText(BuyerFormat.peso(subtotal), style: const TextStyle(fontWeight: FontWeight.bold, color: BuyerColors.orange)),
                    TrText(
                      '$itemCount ${itemCount == 1 ? 'item' : 'items'} • ${BuyerFormat.kg(totalKg)}',
                      style: TextStyle(color: AppColors.ink(Colors.grey.shade700), fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          TextButton.icon(
            onPressed: enabled ? onEditNote : null,
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4), alignment: Alignment.centerLeft),
            icon: Icon(hasNote ? Icons.sticky_note_2 : Icons.sticky_note_2_outlined, size: 18, color: BuyerColors.orange),
            label: TrText(
              hasNote ? 'Note: $note' : 'Add order / packaging note (optional)',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: hasNote ? AppColors.text : BuyerColors.orange, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

/// How v3 ordering works, under the cart lines.
class _HowOrderingWorks extends StatelessWidget {
  const _HowOrderingWorks();

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: BuyerColors.orange),
              const SizedBox(width: 8),
              Expanded(child: TrText(text, style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.grey.shade800)))),
            ],
          ),
        );
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.info_outline, color: BuyerColors.orange, size: 20),
              SizedBox(width: 8),
              Expanded(child: TrText('How ordering works', style: TextStyle(fontWeight: FontWeight.bold))),
            ],
          ),
          step(Icons.send_outlined, 'Each item goes to its farmer as a request at your price. Nothing is held yet.'),
          step(Icons.event_available_outlined, 'The farmer accepts and sets the delivery date, or declines.'),
          step(Icons.local_shipping_outlined, 'It is delivered to your business address. The delivery fee depends on the distance.'),
          step(Icons.payments_outlined, 'You pay with GCash only when the produce reaches you.'),
        ],
      ),
    );
  }
}

/// The last step of checkout: every line's produce total, delivery fee and
/// distance, and the grand total. Pops true to send.
class _ReviewOrdersDialog extends StatelessWidget {
  final List<({CartItem item, int listingId, V3Quote quote})> lines;

  /// Cart lines that couldn't be priced (left in the cart, marked in red).
  final int skipped;

  const _ReviewOrdersDialog({required this.lines, required this.skipped});

  @override
  Widget build(BuildContext context) {
    double total = 0;
    var anyDistance = false;
    for (final l in lines) {
      total += l.quote.total ?? (l.item.subtotal + (l.quote.deliveryFee ?? 0));
      if (l.quote.distanceKm != null) anyDistance = true;
    }
    return AlertDialog(
      title: const TrText('Send these orders?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in lines) ...[
            Text(
              '${context.cropName(l.item.crop.buyerDisplayName)} • ${BuyerFormat.kg(l.item.quantityKg)}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              [
                '${BuyerFormat.peso(l.quote.agreedPricePerKg ?? l.item.pricePerKg)}/kg = '
                    '${BuyerFormat.peso(l.quote.produceTotal ?? l.item.subtotal)}',
                if (l.quote.deliveryFee != null)
                  context.trf('Delivery {fee}', {'fee': BuyerFormat.peso(l.quote.deliveryFee!)}) +
                      (l.quote.distanceKm != null ? ' (${l.quote.distanceKm!.toStringAsFixed(1)} km)' : ''),
              ].join(' • '),
              style: TextStyle(fontSize: 12.5, color: AppColors.ink(Colors.grey.shade800)),
            ),
            const SizedBox(height: 10),
          ],
          const Divider(height: 8),
          Row(
            children: [
              const Expanded(child: TrText('Total when it arrives', style: TextStyle(fontWeight: FontWeight.bold))),
              Text(
                BuyerFormat.peso(total),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: BuyerColors.orange),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const MoreInfo(
            summary: 'Nothing is charged now',
            icon: Icons.verified_user_outlined,
            color: BuyerColors.orange,
            details: [
              'Nothing is charged now. Each farmer accepts or declines, and you pay with GCash when the produce reaches you.',
            ],
          ),
          if (skipped > 0) ...[
            const SizedBox(height: 8),
            Text(
              context.trf('{count} item(s) could not be priced and stay in your cart.', {'count': skipped}),
              style: TextStyle(fontSize: 12.5, color: Colors.red[700]),
            ),
          ],
          if (anyDistance) ...[
            const SizedBox(height: 8),
            Text(
              context.tr('Distances: © OpenStreetMap contributors'),
              style: TextStyle(fontSize: 11, color: AppColors.ink(Colors.grey.shade600)),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const TrText('Not yet')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: BuyerColors.orange, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(context, true),
          child: TrText(lines.length == 1 ? 'Send order' : 'Send orders'),
        ),
      ],
    );
  }
}
