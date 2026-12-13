import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/cart_provider.dart';
import '../../services/crop_service.dart';
import '../../utils/crop_status.dart';
import 'cart_screen.dart';
import 'marketplace_widgets.dart';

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
        IconButton(
          visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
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
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: Colors.orange[700]!, width: 1.5),
              ),
            ),
          ),
        ),
        IconButton(
          visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
          tooltip: 'Add 1 kg',
          icon: Icon(Icons.add_circle_outline, size: iconSize),
          color: Colors.orange[700],
          onPressed: canIncrease ? () => _step(1) : null,
        ),
      ],
    );
  }
}

/// Opens the "how many kg?" sheet for [crop] and puts the choice in the
/// cart. Listings that can't be ordered get a message instead.
Future<void> showAddToCartSheet(BuildContext context, CropData crop) async {
  final messenger = ScaffoldMessenger.of(context);
  final reason = CartProvider.unavailableReason(crop);
  if (reason != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(reason)));
    return;
  }

  final result = await showModalBottomSheet<CartAddResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _AddToCartSheet(crop: crop),
  );
  if (result == null || !context.mounted) return;

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.added ? null : Colors.red[700],
        duration: const Duration(seconds: 3),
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
  const _AddToCartSheet({required this.crop});

  @override
  State<_AddToCartSheet> createState() => _AddToCartSheetState();
}

class _AddToCartSheetState extends State<_AddToCartSheet> {
  late final TextEditingController _controller;
  late final double _max;
  late final double _inCart;

  @override
  void initState() {
    super.initState();
    _max = CartProvider.maxKgFor(widget.crop);
    _inCart = Provider.of<CartProvider>(context, listen: false).quantityFor(widget.crop.listingId);
    _controller = TextEditingController(text: _inCart > 0 ? BuyerFormat.kgNumber(math.min(_inCart, _max)) : '');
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
    if (v > _max) return 'Only ${BuyerFormat.kg(_max)} available';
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
    final status = CropStatusResolver.of(crop);
    final isPreOrder = status.isPreOrder;
    final value = _value;
    final subtotal = (_isValid && value != null) ? crop.price * value : null;
    final quick = <double>[10, 50, 100].where((q) => q < _max).toList();
    final seller = crop.farmerName ?? crop.farmName;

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
                      Text(crop.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      if (seller != null)
                        Text(seller, style: TextStyle(color: Colors.grey[600], fontSize: 12.5)),
                      Text(
                        BuyerFormat.pricePerKg(crop.price),
                        style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                CropStatusBadge(status: status),
              ],
            ),
            const SizedBox(height: 12),
            if (status != CropStatus.ready)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: status.background, borderRadius: BorderRadius.circular(10)),
                child: Text(
                  crop.hasHarvestDate
                      ? 'Pre-order: expected harvest ${BuyerFormat.date(crop.harvestDate)}.'
                      : 'The farmer has not set a harvest date for this listing yet.',
                  style: TextStyle(color: status.color, fontSize: 12.5),
                ),
              ),
            Text(
              'Available: ${BuyerFormat.kg(_max)}'
              '${_inCart > 0 ? '   •   In your cart: ${BuyerFormat.kg(_inCart)}' : ''}',
              style: TextStyle(color: Colors.grey[700], fontSize: 13),
            ),
            const SizedBox(height: 12),
            const Text('How many kg?', style: TextStyle(fontWeight: FontWeight.bold)),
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
                    label: Text(BuyerFormat.kg(q)),
                    onPressed: () => _setQuick(q),
                    backgroundColor: Colors.orange[50],
                    side: BorderSide(color: Colors.orange[100]!),
                  ),
                ActionChip(
                  label: Text('All ${BuyerFormat.kg(_max)}'),
                  onPressed: () => _setQuick(_max),
                  backgroundColor: Colors.orange[50],
                  side: BorderSide(color: Colors.orange[100]!),
                ),
              ],
            ),
            const Divider(height: 28),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Subtotal', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                Text(
                  subtotal == null ? '—' : BuyerFormat.peso(subtotal),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.orange),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Based on the farmer\'s listed price. The server confirms the final amount when you place the order.',
              style: TextStyle(color: Colors.grey[600], fontSize: 11.5),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _isValid ? _submit : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.grey[300],
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  _isValid ? '$buttonLabel • ${BuyerFormat.kg(value!)}' : 'ENTER KG TO CONTINUE',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
