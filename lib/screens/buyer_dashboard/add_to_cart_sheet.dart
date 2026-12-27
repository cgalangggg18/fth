import 'dart:math' as math;
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/cart_provider.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_status.dart';
import '../../utils/delivery_estimate.dart';
import 'cart_screen.dart';
import 'listing_names.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';

/// Parses a kg text field value; null when empty or not a number.
double? parseKg(String text) {
  final v = double.tryParse(text.trim());
  return (v == null || !v.isFinite) ? null : v;
}

final TextInputFormatter _kgInputFormatter = TextInputFormatter.withFunction(
  (oldValue, newValue) => RegExp(r'^\d{0,7}(\.\d{0,2})?$').hasMatch(newValue.text) ? newValue : oldValue,
);

/// Kilogram input: minus / text field / plus. The parent owns [controller]
/// and validates in [onChanged]; the steppers move by 1 kg within [max].
class KgQuantityField extends StatelessWidget {
  final TextEditingController controller;
  final double max;
  final ValueChanged<String> onChanged;
  final VoidCallback? onEditingComplete;
  final FocusNode? focusNode;
  final String? errorText;
  final bool enabled;
  final bool compact;

  const KgQuantityField({
    super.key,
    required this.controller,
    required this.max,
    required this.onChanged,
    this.onEditingComplete,
    this.focusNode,
    this.errorText,
    this.enabled = true,
    this.compact = false,
  });

  void _step(double delta) {
    final current = parseKg(controller.text) ?? 0;
    var next = current + delta;
    if (delta > 0) next = math.min(next, max);
    if (next <= 0) return;
    next = (next * 100).roundToDouble() / 100;
    controller.text = BuyerFormat.kgNumber(next);
    controller.selection = TextSelection.collapsed(offset: controller.text.length);
    onChanged(controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final current = parseKg(controller.text) ?? 0;
    final canDecrease = enabled && current > 1;
    final canIncrease = enabled && current < max;
    final iconSize = compact ? 22.0 : 28.0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Full 48 px buttons in the cart too (compact only shrinks the icon).
        IconButton(
          tooltip: 'Less 1 kg',
          icon: Icon(Icons.remove_circle_outline, size: iconSize),
          color: Colors.orange[700],
          onPressed: canDecrease ? () => _step(-1) : null,
        ),
        SizedBox(
          width: compact ? 92 : 130,
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            enabled: enabled,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_kgInputFormatter],
            textInputAction: TextInputAction.done,
            onChanged: onChanged,
            onEditingComplete: onEditingComplete,
            style: TextStyle(fontSize: compact ? 14 : 18, fontWeight: FontWeight.bold),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'kg',
              suffixText: 'kg',
              errorText: errorText,
              errorMaxLines: 3,
              contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: compact ? 8 : 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.orange[700]!, width: 1.5),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Add 1 kg',
          icon: Icon(Icons.add_circle_outline, size: iconSize),
          color: Colors.orange[700],
          onPressed: canIncrease ? () => _step(1) : null,
        ),
      ],
    );
  }
}

/// Opens the "how many kg?" sheet for [listing] and puts the choice in the
/// cart. Listings that can't be ordered get a message instead.
///
/// [initialKg] pre-fills the amount (e.g. "Buy again" with the last order's
/// kg); it is capped at the stock available now.
Future<void> showAddToCartSheet(BuildContext context, CropData listing, {double? initialKg}) async {
  // The caller's copy can be older than the feed: use today's price and stock.
  final crop = newestListingCopy(listing);
  final messenger = ScaffoldMessenger.of(context);
  final reason = CartProvider.unavailableReason(crop);
  if (reason != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: TrText(reason)));
    return;
  }

  final result = await showModalBottomSheet<CartAddResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _AddToCartSheet(crop: crop, initialKg: initialKg),
  );
  if (result == null || !context.mounted) return;

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: TrText(result.message),
        backgroundColor: result.added ? null : Colors.red[700],
        duration: const Duration(seconds: 3),
        // A SnackBar with an action would otherwise stay until it is closed.
        persist: false,
        action: result.added
            ? SnackBarAction(
                label: 'VIEW CART',
                textColor: Colors.orange[200],
                onPressed: () {
                  if (!context.mounted) return;
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen()));
                },
              )
            : null,
      ),
    );
}

class _AddToCartSheet extends StatefulWidget {
  final CropData crop;

  /// Amount to start with (see [showAddToCartSheet]).
  final double? initialKg;

  const _AddToCartSheet({required this.crop, this.initialKg});

  @override
  State<_AddToCartSheet> createState() => _AddToCartSheetState();
}

class _AddToCartSheetState extends State<_AddToCartSheet> {
  late final TextEditingController _controller;
  late final double _max;
  late final double _inCart;

  /// The requested start amount when it was more than the stock left.
  double? _cappedFromKg;

  @override
  void initState() {
    super.initState();
    _max = CartProvider.maxKgFor(widget.crop);
    _inCart = Provider.of<CartProvider>(context, listen: false).quantityFor(widget.crop.listingId);

    // Start with the requested amount (capped at the stock), else what is
    // already in the cart, else empty.
    final requested = widget.initialKg;
    double? start;
    if (requested != null && requested.isFinite && requested > 0) {
      final rounded = (requested * 100).roundToDouble() / 100;
      start = math.min(rounded, _max);
      if (rounded > _max) _cappedFromKg = rounded;
    } else if (_inCart > 0) {
      start = math.min(_inCart, _max);
    }
    _controller = TextEditingController(text: (start != null && start > 0) ? BuyerFormat.kgNumber(start) : '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double? get _value => parseKg(_controller.text);

  String? get _error {
    if (_controller.text.trim().isEmpty) return null;
    final v = _value;
    if (v == null || v <= 0) return 'Enter more than 0 kg';
    if (v > _max) return BuyerFormat.onlyStock(_max, preorder: widget.crop.isPreorder);
    return null;
  }

  bool get _isValid {
    final v = _value;
    return v != null && v > 0 && v <= _max;
  }

  void _setQuick(double kg) {
    setState(() => _controller.text = BuyerFormat.kgNumber(math.min(kg, _max)));
  }

  void _submit() {
    if (!_isValid) return;
    final cart = Provider.of<CartProvider>(context, listen: false);
    final result = cart.addItem(widget.crop, _value!, replace: true);
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final crop = widget.crop;
    final isPreOrder = SaleStatusResolver.of(crop) == SaleStatus.preOrder;
    final harvest = harvestStartOf(crop);
    // The date already picked in the cart counts; else the usual window.
    final picked = Provider.of<CartProvider>(context, listen: false).itemFor(crop.listingId)?.deliveryDate;
    final estimate = estimateForCrop(crop, chosenDate: picked);
    final value = _value;
    final subtotal = (_isValid && value != null) ? crop.price * value : null;
    final quick = <double>[10, 50, 100].where((q) => q < _max).toList();
    final seller = crop.farmerName ?? crop.farmName;
    // The crop type is the title; the farmer's listing title goes under it.
    final description = crop.buyerDescription;

    final String buttonLabel;
    if (_inCart > 0) {
      buttonLabel = 'UPDATE CART';
    } else {
      buttonLabel = isPreOrder ? 'PRE-ORDER' : 'ADD TO CART';
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(width: 56, height: 56, child: CropPhoto(crop: crop, iconSize: 26)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.cropName(crop.buyerTitle),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      if (description != null)
                        TrText(
                          description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppColors.ink(Colors.grey.shade800), fontSize: 13.5),
                        ),
                      if (seller != null)
                        TrText(
                          seller,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12.5),
                        ),
                      TrText(
                        BuyerFormat.pricePerKg(crop.price),
                        style: const TextStyle(color: BuyerColors.orange, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // On its own line (and shrunk if needed) so it never squeezes the
            // title when the phone uses very large text.
            Align(
              alignment: Alignment.centerLeft,
              child: SaleStatusBadge(crop: crop),
            ),
            const SizedBox(height: 12),
            if (isPreOrder)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.pale(BuyerColors.cream),
                  border: Border.all(color: BuyerColors.creamBorder),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: TrText(
                  harvest != null
                      ? 'Pre-order: harvest starts ${BuyerFormat.date(harvest)}. Delivery can\'t be earlier than that.'
                      : 'Pre-order: this crop is still growing and the farmer hasn\'t set a harvest date yet.',
                  style: const TextStyle(color: SaleStatusBadge.preOrderText, fontSize: 12.5),
                ),
              ),
            // When it should arrive (the buyer can pick a date in the cart).
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.local_shipping_outlined, size: 18, color: BuyerColors.orange),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TrText(
                      estimate == null
                          ? 'Estimated delivery: after the harvest (no date yet)'
                          : 'Estimated delivery: ${estimate.label}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
            // The date picked in the cart falls outside the harvest/estimated
            // window (the crop page says the same).
            if (picked != null && isOutsideDeliveryWindow(crop, picked))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded, size: 18, color: Colors.red[700]),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TrText(
                        'Your delivery date ${BuyerFormat.date(picked)} is outside the harvest window. '
                        'Pick between ${BuyerFormat.date(earliestDeliveryDate(crop))} and '
                        '${BuyerFormat.date(latestDeliveryDate(crop))} in your cart.',
                        style: TextStyle(color: Colors.red[800], fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
            TrText(
              'Available: ${BuyerFormat.kg(_max)}'
              '${_inCart > 0 ? '   •   In your cart: ${BuyerFormat.kg(_inCart)}' : ''}',
              style: TextStyle(color: AppColors.ink(Colors.grey.shade700), fontSize: 13),
            ),
            if (_cappedFromKg != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.pale(BuyerColors.cream),
                  border: Border.all(color: BuyerColors.creamBorder),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: TrText(
                  'You asked for ${BuyerFormat.kg(_cappedFromKg!)}, but only ${BuyerFormat.kg(_max)} '
                  'is available now, so we filled in ${BuyerFormat.kg(_max)}.',
                  style: TextStyle(color: Colors.brown[700], fontSize: 12.5),
                ),
              ),
            const SizedBox(height: 12),
            const TrText('How many kg?', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            KgQuantityField(
              controller: _controller,
              max: _max,
              errorText: _error,
              onChanged: (_) => setState(() {}),
              onEditingComplete: _submit,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final q in quick)
                  ActionChip(
                    label: TrText(BuyerFormat.kg(q)),
                    onPressed: () => _setQuick(q),
                    backgroundColor: Colors.orange[50],
                    side: BorderSide(color: Colors.orange[100]!),
                  ),
                ActionChip(
                  label: TrText('All ${BuyerFormat.kg(_max)}'),
                  onPressed: () => _setQuick(_max),
                  backgroundColor: Colors.orange[50],
                  side: BorderSide(color: Colors.orange[100]!),
                ),
              ],
            ),
            const Divider(height: 28),
            Row(
              children: [
                const Expanded(
                  child: TrText('Subtotal', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 12),
                // Flexible: a big amount wraps instead of overflowing.
                Flexible(
                  child: TrText(
                    subtotal == null ? '—' : BuyerFormat.peso(subtotal),
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: BuyerColors.orange),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            TrText(
              'Based on the farmer\'s listed price. The server confirms the final amount when you place the order.',
              style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12),
            ),
            const SizedBox(height: 16),
            // A minimum (not fixed) height, so large text can wrap to two lines.
            ElevatedButton(
              onPressed: _isValid ? _submit : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: BuyerColors.orange,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.grey[300],
                minimumSize: const Size(double.infinity, 50),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: TrText(
                _isValid ? '$buttonLabel • ${BuyerFormat.kg(value!)}' : 'ENTER KG TO CONTINUE',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
