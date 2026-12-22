import 'package:farmm/providers/cart_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:farmm/services/crop_service.dart';

void main() {
  test('0 kg left: a growing crop is fully reserved, a harvested one sold out', () {
    final crop = CropService.parseMarketplaceListing({
      'listing_id': 7,
      'listing_title': 'Eggplant',
      'available_stock_kg': '0.00',
      'is_preorder': true,
      'preorder_available_kg': '0.00',
    });
    expect(CartProvider.unavailableLabel(crop), 'Fully reserved');
    crop.isPreorder = false;
    expect(CartProvider.unavailableLabel(crop), 'Sold out');
  });
}
