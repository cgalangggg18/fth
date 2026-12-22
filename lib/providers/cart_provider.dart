import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cart_item.dart';
import '../services/buyer_order_service.dart';
import '../services/crop_service.dart';
import '../utils/delivery_estimate.dart';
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

/// One cart line as it is kept on the phone: only what is needed to build
/// the line again from the listings (never prices or farmer details).
class _SavedCartLine {
  final String listingId;
  final double kg;
  final DateTime? deliveryDate;
  final String? idempotencyKey;
  final double? offerPricePerKg;

  /// Crop name, only for the "no longer available" note.
  final String name;

  const _SavedCartLine({
    required this.listingId,
    required this.kg,
    required this.name,
    this.deliveryDate,
    this.idempotencyKey,
    this.offerPricePerKg,
  });

  factory _SavedCartLine.of(CartItem item) => _SavedCartLine(
        listingId: item.listingId,
        kg: item.quantityKg,
        name: item.crop.buyerDisplayName,
        deliveryDate: item.deliveryDate,
        idempotencyKey: item.idempotencyKey,
        offerPricePerKg: item.offerPricePerKg,
      );

  /// Null when the stored entry can't be used.
  static _SavedCartLine? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['listing_id']?.toString().trim() ?? '';
    final kg = json['kg'];
    if (id.isEmpty || kg is! num || !kg.isFinite || kg <= 0) return null;
    final date = json['delivery_date'];
    final key = json['idempotency_key'];
    final name = json['name'];
    final offer = json['offer_price_per_kg'];
    return _SavedCartLine(
      listingId: id,
      kg: kg.toDouble(),
      name: name is String && name.trim().isNotEmpty ? name.trim() : 'A crop',
      deliveryDate: date is String ? DateTime.tryParse(date) : null,
      idempotencyKey: key is String && key.isNotEmpty ? key : null,
      offerPricePerKg: offer is num && offer.isFinite && offer >= 0 ? offer.toDouble() : null,
    );
  }

  Map<String, dynamic> toJson() {
    final date = deliveryDate;
    return {
      'listing_id': listingId,
      'kg': kg,
      'name': name,
      if (date != null) 'delivery_date': DateFormat('yyyy-MM-dd', 'en_US').format(date),
      'idempotency_key': ?idempotencyKey,
      'offer_price_per_kg': ?offerPricePerKg,
    };
  }
}

/// Buyer cart keyed by listing id; quantities are kilograms capped at each
/// listing's available stock.
///
/// The cart is also kept on the phone for the logged-in account, so it is
/// still there when Android closes the app: call [attach] when the buyer
/// dashboard opens, [restoreSaved] after the listings load, and [signOut]
/// on logout.
class CartProvider with ChangeNotifier {
  final Map<String, CartItem> _items = {};

  // ---------------------------------------------------------------------------
  // Saved copy on the phone
  // ---------------------------------------------------------------------------

  /// SharedPreferences key of one account's saved cart.
  static String storageKey(String accountId) => 'buyer_cart_v1_$accountId';

  /// The account whose cart is saved, or null (then nothing is stored).
  String? _accountId;

  /// Saved lines waiting for the listings, so they can become cart lines.
  List<_SavedCartLine> _pending = const [];

  Future<void>? _loading;

  /// Goes up on every account change / logout, so a slow read that finishes
  /// afterwards is ignored.
  int _session = 0;

  /// True while a save is already planned for the end of this event.
  bool _saveScheduled = false;

  /// Writes run one after another, so an older save can never land after a
  /// newer one (or after the logout that deletes the saved cart).
  Future<void> _writes = Future<void>.value();

  /// Reads the cart [accountId] left on this phone. The lines appear after
  /// [restoreSaved]. Safe to call again: the same account is read once, and
  /// a null or empty id is ignored (nothing is stored then).
  Future<void> attach(String? accountId) {
    final id = accountId?.trim();
    if (id == null || id.isEmpty) return Future<void>.value();
    if (id == _accountId) return _loading ?? Future<void>.value();

    _session++;
    // Another account's lines must never show up in this one's cart.
    if (_accountId != null && _items.isNotEmpty) {
      _items.clear();
      notifyListeners();
    }
    _accountId = id;
    _pending = const [];
    final load = _readSaved(id, _session);
    _loading = load;
    return load;
  }

  Future<void> _readSaved(String accountId, int session) async {
    var saved = <_SavedCartLine>[];
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(storageKey(accountId));
      final decoded = text == null ? null : jsonDecode(text);
      if (decoded is List) saved = decoded.map(_SavedCartLine.fromJson).whereType<_SavedCartLine>().toList();
    } catch (e) {
      debugPrint('Couldn\'t read the saved cart: $e');
    }
    // Logged out or switched account while reading: drop the result.
    if (session != _session) return;
    _pending = saved;
    _loading = null;
    // Lines added while reading are in the cart now: store them too.
    if (_items.isNotEmpty) _scheduleSave();
  }

  /// Turns the saved lines into cart lines, using the freshly loaded
  /// [listings] for the price and stock. A line whose listing is gone (or
  /// can't be ordered any more) is dropped; the names of those are returned
  /// so the screen can tell the buyer. Does nothing once restored.
  Future<List<String>> restoreSaved(List<CropData> listings) async {
    final session = _session;
    final running = _loading;
    if (running != null) await running;
    // An empty list can't tell which listings are gone: wait for the next one.
    if (session != _session || _pending.isEmpty || listings.isEmpty) return const [];

    final byId = {for (final crop in listings) crop.listingId: crop};
    final dropped = <String>[];
    for (final saved in _pending) {
      if (_items.containsKey(saved.listingId)) continue; // added again already
      final crop = byId[saved.listingId];
      if (crop == null || unavailableReason(crop) != null) {
        dropped.add(crop?.buyerDisplayName ?? saved.name);
        continue;
      }
      final max = maxKgFor(crop);
      _items[saved.listingId] = CartItem(
        crop: crop,
        quantityKg: saved.kg > max ? max : _round2(saved.kg),
        // v3 Orders have no buyer-picked date (the farmer sets the pickup
        // date), so a date saved by an older version is dropped.
        idempotencyKey: saved.idempotencyKey,
        offerPricePerKg: saved.offerPricePerKg,
      );
    }
    _pending = const [];
    _changed();
    return dropped;
  }

  /// Logout: empties the cart and stops saving. With [forgetSaved] (the
  /// buyer chose "Log out") the copy on the phone is deleted too; without it
  /// (the session expired) the same account finds its cart again.
  void signOut({bool forgetSaved = true}) {
    final account = _accountId;
    if (account != null) {
      if (forgetSaved) {
        _queueWrite((prefs) => prefs.remove(storageKey(account)));
      } else {
        _writeNow(); // the latest lines and order keys
      }
    }
    _session++;
    _accountId = null;
    _pending = const [];
    _loading = null;
    _items.clear();
    notifyListeners();
  }

  /// Tells the screens and saves the cart. Call after every change.
  void _changed() {
    notifyListeners();
    _scheduleSave();
  }

  /// Saves once at the end of the current event, however many changes it
  /// made (typing a quantity changes the cart on every key).
  void _scheduleSave() {
    if (_accountId == null || _saveScheduled) return;
    _saveScheduled = true;
    scheduleMicrotask(() {
      _saveScheduled = false;
      _writeNow();
    });
  }

  void _writeNow() {
    final account = _accountId;
    if (account == null) return;
    // Saved lines that are still waiting for the listings are kept.
    final lines = [
      for (final item in _items.values) _SavedCartLine.of(item),
      for (final saved in _pending)
        if (!_items.containsKey(saved.listingId)) saved,
    ];
    final key = storageKey(account);
    if (lines.isEmpty) {
      _queueWrite((prefs) => prefs.remove(key));
    } else {
      final text = jsonEncode([for (final line in lines) line.toJson()]);
      _queueWrite((prefs) => prefs.setString(key, text));
    }
  }

  void _queueWrite(Future<bool> Function(SharedPreferences prefs) write) {
    _writes = _writes.then((_) async {
      try {
        await write(await SharedPreferences.getInstance());
      } catch (e) {
        debugPrint('Couldn\'t store the cart: $e');
      }
    });
  }

  /// Completes when every save so far has reached the phone's storage.
  @visibleForTesting
  Future<void> get savesDone => Future<void>.microtask(() => _writes);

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
    if (maxKgFor(crop) <= 0) {
      return crop.isPreorder
          ? 'Other buyers already reserved all the kilos open for pre-order.'
          : '${crop.buyerDisplayName} is sold out.';
    }
    // A missing harvest date no longer blocks ordering: the server accepts
    // the order and the farmer confirms the schedule.
    return null;
  }

  /// What "0 kg left" means: a crop still growing has all its pre-order kilos
  /// reserved, a harvested one is sold out.
  static String noKgLabel(CropData crop) => crop.isPreorder ? 'Fully reserved' : 'Sold out';

  /// Short label for a listing that can't be ordered ("Sold out", ...).
  static String? unavailableLabel(CropData crop) {
    final id = crop.listingId;
    if (id == null || int.tryParse(id) == null) return 'Unavailable';
    if (!crop.hasAvailableKg) return 'Stock not set';
    // Still growing: nothing was sold yet, all of it is reserved.
    if (maxKgFor(crop) <= 0) return noKgLabel(crop);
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
    _changed();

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
      _changed();
    }
    return value;
  }

  /// Sets the price per kg the buyer offers for a line (null: the listed
  /// price). A changed offer is a new proposal, so it gets a new key.
  void setOfferPrice(String listingId, double? price) {
    final item = _items[listingId];
    if (item == null) return;
    final value = price == null ? null : _round2(price);
    if (item.offerPricePerKg == value) return;
    item.offerPricePerKg = value;
    item.idempotencyKey = null;
    _changed();
  }

  void setDeliveryDate(String listingId, DateTime? date) {
    final item = _items[listingId];
    if (item == null) return;
    item.deliveryDate = date == null ? null : DateTime(date.year, date.month, date.day);
    _changed();
  }

  /// Estimated delivery of each line (null when it can't be estimated yet,
  /// e.g. a growing crop with no harvest date).
  Map<String, DeliveryEstimate?> deliveryEstimates({DateTime? now}) => {
        for (final l in _items.values) l.listingId: estimateForCrop(l.crop, chosenDate: l.deliveryDate, now: now),
      };

  /// The line's idempotency key, created on first use.
  String ensureIdempotencyKey(String listingId) {
    final item = _items[listingId]!;
    final existing = item.idempotencyKey;
    if (existing != null) return existing;
    // Saved with the cart: a retry after the app was closed reuses the key,
    // so the server can't create the same order twice.
    final key = item.idempotencyKey = BuyerOrderService.newIdempotencyKey();
    _scheduleSave();
    return key;
  }

  /// Forget a line's key after the server definitely rejected the order, so
  /// the next attempt is a fresh request.
  void resetIdempotencyKey(String listingId) {
    _items[listingId]?.idempotencyKey = null;
    _scheduleSave();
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
    if (changed) _changed();
  }

  /// Removes a line and returns it (null when it wasn't in the cart), so
  /// the screen can offer "Undo" with [restoreItem].
  CartItem? removeItem(String listingId) {
    final removed = _items.remove(listingId);
    if (removed != null) _changed();
    return removed;
  }

  /// Puts a removed line back with its kg, delivery date and order key.
  /// [index] is its old place in [lines]; by default it goes last. Returns
  /// false when the listing is in the cart again already.
  bool restoreItem(CartItem item, {int? index}) {
    final id = item.listingId;
    if (_items.containsKey(id)) return false;
    final others = _items.values.toList();
    final at = (index ?? others.length).clamp(0, others.length);
    others.insert(at, item);
    _items
      ..clear()
      ..addEntries([for (final line in others) MapEntry(line.listingId, line)]);
    _changed();
    return true;
  }

  void clearCart() {
    _items.clear();
    _changed();
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
  static double _floor2(double v) => v.isFinite && v > 0 ? (v * 100 + 1e-6).floorToDouble() / 100 : 0;
  static final NumberFormat _kgFormat = NumberFormat('#,##0.##', 'en_US');
  static String _kg(double v) => _kgFormat.format(v);
}
