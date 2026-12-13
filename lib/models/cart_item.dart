import '../services/crop_service.dart';

/// One line of the buyer's cart: a farmer listing and how many kg to order.
/// Each line becomes its own order at checkout.
class CartItem {
  /// Latest copy of the listing (refreshed when the marketplace reloads).
  CropData crop;

  /// Kilograms to order. Always > 0 and never above [CropData.availableKg].
  double quantityKg;

  /// Optional requested delivery date for this line's order.
  DateTime? deliveryDate;

  /// Idempotency key of this line's order. Created on the first checkout
  /// attempt and kept until the server gives a definite answer, so a retry
  /// after a timeout cannot create a second order.
  String? idempotencyKey;

  CartItem({
    required this.crop,
    required this.quantityKg,
    this.deliveryDate,
    this.idempotencyKey,
  });

  /// Listing primary key (the cart only accepts listings that have one).
  String get listingId => crop.listingId!;

  double get availableKg => crop.availableKg;

  /// Price per kg times kg, from the farmer's listed price.
  double get subtotal => crop.price * quantityKg;

  /// Kept for older call sites; same as [subtotal].
  double get totalPrice => subtotal;
}
