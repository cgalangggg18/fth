import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/cart_item.dart';
import '../services/buyer_order_service.dart';
import '../services/crop_service.dart';
// A tiny extension file (no widgets): 'Onion (White)' names for messages.
import '../screens/buyer_dashboard/listing_names.dart';

/// Outcome of [CartProvider.addItem], so the UI can show what happened.
class CartAddResult {
  final bool added;
  final String message;

  /// Kilograms now in the cart for this listing (0 when refused).
  final double quantityKg;

  /// True when the requested amount was reduced to the available stock.
  final bool clamped;

  const CartAddResult({
    required this.added,
    required this.message,
    this.quantityKg = 0,
    this.clamped = false,
  });
}

/// Buyer cart keyed by listing id; quantities are kilograms capped at each
/// listing's available stock.
class CartProvider with ChangeNotifier {
  final Map<String, CartItem> _items = {};

  Map<String, CartItem> get items => {..._items};

  /// Cart lines in the order they were added.
  List<CartItem> get lines => _items.values.toList(growable: false);

  /// Number of lines (listings), shown on the cart badge.
  int get itemCount => _items.length;

  bool get isEmpty => _items.isEmpty;

  /// Sum of line subtotals at the farmers' listed prices.
  double get totalAmount => _items.values.fold(0.0, (sum, item) => sum + item.subtotal);

  double get totalKg => _items.values.fold(0.0, (sum, item) => sum + item.quantityKg);

  CartItem? itemFor(String? listingId) => listingId == null ? null : _items[listingId];

  double quantityFor(String? listingId) => itemFor(listingId)?.quantityKg ?? 0;

  /// Largest orderable amount for a listing, in kg with 2 decimals.
  static double maxKgFor(CropData crop) => _floor2(crop.availableKg);

  /// Why a listing cannot go in the cart, or null when it can.
  static String? unavailableReason(CropData crop) {
    final id = crop.listingId;
    if (id == null || int.tryParse(id) == null) {
      return 'This listing can\'t be ordered: the server did not send its listing number.';
    }
    if (!crop.hasAvailableKg) return 'The farmer hasn\'t set the available stock for this listing yet.';
    if (maxKgFor(crop) <= 0) return '${crop.buyerDisplayName} is sold out.';
    return null;
  }

  /// Short label for a listing that can't be ordered ("Sold out", ...).
  static String? unavailableLabel(CropData crop) {
    final id = crop.listingId;
    if (id == null || int.tryParse(id) == null) return 'Unavailable';
    if (!crop.hasAvailableKg) return 'Stock not set';
    if (maxKgFor(crop) <= 0) return 'Sold out';
    return null;
  }

  /// Adds [kg] of [crop] (or, with [replace], sets the line to [kg]),
  /// capped at the listing's available stock.
  CartAddResult addItem(CropData crop, double kg, {bool replace = false}) {
    final reason = unavailableReason(crop);
    if (reason != null) return CartAddResult(added: false, message: reason);
    if (!kg.isFinite || kg <= 0) {
      return const CartAddResult(added: false, message: 'Enter how many kg you want to order.');
    }

    final id = crop.listingId!;
    final max = maxKgFor(crop);
    final existing = _items[id];
    final requested = _round2(replace || existing == null ? kg : existing.quantityKg + kg);
    final quantity = requested > max ? max : requested;
    if (quantity <= 0) {
      return const CartAddResult(added: false, message: 'Enter at least 0.01 kg.');
    }

    if (existing != null) {
      existing
        ..crop = crop
        ..quantityKg = quantity;
    } else {
      _items[id] = CartItem(crop: crop, quantityKg: quantity);
    }
    notifyListeners();

    final clamped = requested > max;
    return CartAddResult(
      added: true,
      quantityKg: quantity,
      clamped: clamped,
      message: clamped
          ? 'Only ${_kg(max)} kg of ${crop.buyerDisplayName} is available, so your cart has ${_kg(quantity)} kg.'
          : '${_kg(quantity)} kg of ${crop.buyerDisplayName} in your cart.',
    );
  }

  /// Sets a line's kg, capped at available stock. 0 or less removes the line.
  /// Returns the kg now in the cart.
  double updateQuantity(String listingId, double kg) {
    final item = _items[listingId];
    if (item == null) return 0;
    if (!kg.isFinite || kg <= 0) {
      removeItem(listingId);
      return 0;
    }
    final max = maxKgFor(item.crop);
    final value = _round2(kg) > max ? max : _round2(kg);
    if (value <= 0) {
      removeItem(listingId);
      return 0;
    }
    if (value != item.quantityKg) {
      item.quantityKg = value;
      notifyListeners();
    }
    return value;
  }

  void setDeliveryDate(String listingId, DateTime? date) {
    final item = _items[listingId];
    if (item == null) return;
    item.deliveryDate = date == null ? null : DateTime(date.year, date.month, date.day);
    notifyListeners();
  }

  /// The line's idempotency key, created on first use.
  String ensureIdempotencyKey(String listingId) {
    final item = _items[listingId]!;
    return item.idempotencyKey ??= BuyerOrderService.newIdempotencyKey();
  }

  /// Forget a line's key after the server definitely rejected the order, so
  /// the next attempt is a fresh request.
  void resetIdempotencyKey(String listingId) {
    _items[listingId]?.idempotencyKey = null;
  }

  /// Refreshes cart lines with freshly loaded listings (price, stock) and
  /// caps quantities to the new stock. Lines missing from the feed are kept;
  /// the server decides when the order is placed.
  void syncWithListings(List<CropData> listings) {
    if (_items.isEmpty) return;
    var changed = false;
    for (final crop in listings) {
      final item = _items[crop.listingId];
      if (item == null) continue;
      item.crop = crop;
      final max = maxKgFor(crop);
      if (max > 0 && item.quantityKg > max) item.quantityKg = max;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  void removeItem(String listingId) {
    if (_items.remove(listingId) != null) notifyListeners();
  }

  void clearCart() {
    _items.clear();
    notifyListeners();
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
  static double _floor2(double v) => v.isFinite && v > 0 ? (v * 100 + 1e-6).floorToDouble() / 100 : 0;
  static final NumberFormat _kgFormat = NumberFormat('#,##0.##', 'en_US');
  static String _kg(double v) => _kgFormat.format(v);
}
