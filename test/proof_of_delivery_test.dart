import 'package:farmm/models/buyer_order.dart';
import 'package:farmm/screens/buyer_dashboard/order_extras.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads the pickup and arrival times from a v3 order', () {
    final order = BuyerOrder.fromJson({
      'order_id': 12,
      'version': 3,
      'status': 'arrived',
      'picked_up_at': '2027-04-03T01:00:00Z',
      'arrived_at': '2027-04-03T03:30:00Z',
      'has_arrival_photo': true,
    });
    expect(order.pickedUpAt!.isAtSameMomentAs(DateTime.utc(2027, 4, 3, 1)), isTrue);
    expect(order.arrivedAt!.isAtSameMomentAs(DateTime.utc(2027, 4, 3, 3, 30)), isTrue);
    expect(order.hasArrivalPhoto, isTrue);
  });

  test('the proof of delivery PDF is made even when the photo cannot be loaded', () async {
    final order = BuyerOrder.fromJson({'order_id': 12, 'status': 'arrived', 'arrived_at': '2027-04-03T03:30:00Z'});
    final bytes = await buildProofOfDeliveryPdf(order, title: 'Corn', seller: 'Christian Galang', photo: null);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
