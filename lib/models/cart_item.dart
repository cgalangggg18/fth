import '../services/crop_service.dart';

class CartItem {
  final CropData crop;
  int quantity;

  CartItem({
    required this.crop,
    this.quantity = 1,
  });

  double get totalPrice => crop.price * quantity;
}
