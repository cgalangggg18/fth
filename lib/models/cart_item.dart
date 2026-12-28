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

  /// The price per kg the buyer offers (v3 Agreed Price), or null to offer
  /// the farmer's listed price.
  double? offerPricePerKg;

  CartItem({
    required this.crop,
    required this.quantityKg,
    this.deliveryDate,
    this.idempotencyKey,
    this.offerPricePerKg,
  });

  /// The price per kg this line is ordered at.
  double get pricePerKg => offerPricePerKg ?? crop.price;

  /// True when the buyer offers a price other than the listed one.
  bool get hasOwnOffer => offerPricePerKg != null && offerPricePerKg != crop.price;

  /// Listing primary key (the cart only accepts listings that have one).
  String get listingId => crop.listingId!;

  double get availableKg => crop.availableKg;

  /// Price per kg times kg, at the buyer's offer (else the listed price).
  double get subtotal => pricePerKg * quantityKg;

  /// Kept for older call sites; same as [subtotal].
  double get totalPrice => subtotal;
}
