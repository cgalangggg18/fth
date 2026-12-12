import 'package:flutter/material.dart';
import '../models/cart_item.dart';
import '../services/crop_service.dart';

class CartProvider with ChangeNotifier {
  final Map<String, CartItem> _items = {};

  Map<String, CartItem> get items => {..._items};

  int get itemCount => _items.length;

  double get totalAmount {
    var total = 0.0;
    _items.forEach((key, cartItem) {
      total += cartItem.crop.price * cartItem.quantity;
    });
    return total;
  }

  void addItem(CropData crop) {
    if (_items.containsKey(crop.id)) {
      _items.update(
        crop.id,
        (existingCartItem) => CartItem(
          crop: existingCartItem.crop,
          quantity: existingCartItem.quantity + 1,
        ),
      );
    } else {
      _items.putIfAbsent(
        crop.id,
        () => CartItem(crop: crop),
      );
    }
    notifyListeners();
  }

  void updateQuantity(String cropId, int quantity) {
    if (!_items.containsKey(cropId)) return;
    if (quantity <= 0) {
      removeItem(cropId);
    } else {
      _items.update(
        cropId,
        (existing) => CartItem(crop: existing.crop, quantity: quantity),
      );
    }
    notifyListeners();
  }

  void removeItem(String cropId) {
    _items.remove(cropId);
    notifyListeners();
  }

  void clearCart() {
    _items.clear();
    notifyListeners();
  }
}
