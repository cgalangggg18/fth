import 'package:farmm/screens/buyer_dashboard/marketplace_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pre-order listings show an estimate, normal listings show stock', () {
    expect(BuyerFormat.stock(150, preorder: true), '150 kg estimated');
    expect(BuyerFormat.stock(1250.5), '1,250.5 kg available');
    expect(BuyerFormat.onlyStock(150, preorder: true), 'Only 150 kg (estimated) can be pre-ordered');
    expect(BuyerFormat.onlyStock(80), 'Only 80 kg available');
  });
}
