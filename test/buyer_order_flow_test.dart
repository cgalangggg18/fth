import 'package:farmm/models/buyer_order.dart';
import 'package:farmm/utils/delivery_estimate.dart';
import 'package:flutter_test/flutter_test.dart';

// The buyer order steps, from order lists shaped like the backend's
// order_data() (businesses/commerce.py): reservation_status is reserved,
// cancelled or delivered, and trip_id is set once logistics plans a trip.

BuyerOrder _order({String status = 'reserved', int? tripId, String? deliveryStatus}) {
  return BuyerOrder.fromJson({
    'order_id': 12,
    'total_payment': '500.00',
    'delivery_date': null,
    'order_status': null,
    'reservation_status': status,
    'created_at': '2026-12-18T02:00:00Z',
    'delivery_company_id': 3,
    'trip_id': tripId,
    'crop_name': 'Tomato',
    'farm_name': 'Sunrise Farm',
    'farmer_id': 7,
    'buyer_id': 9,
    'delivery_manager_id': 4,
    'delivery_status': ?deliveryStatus,
    'items': [
      {'calendar_id': 5, 'quantity_kg': '10.00', 'price_per_kg': '50.00'},
    ],
  });
}

void main() {
  test('a new order is reserved at once (step 2 of 5)', () {
    final order = _order();
    expect(buyerOrderStep(order), 1);
    expect(buyerOrderSteps[buyerOrderStep(order)], 'Stock Reserved');
    expect(buyerOrderStatusLabel(order), 'Reserved');
    expect(order.canCancel, isTrue);
  });

  test('a planned trip is "Delivery scheduled", not "In transit", and cannot be cancelled', () {
    final order = _order(tripId: 31);
    expect(buyerOrderStep(order), 2);
    expect(buyerOrderStatusLabel(order), 'Delivery scheduled');
    expect(order.canCancel, isFalse);
  });

  test('a trip on the road is "In transit" when the server sends delivery_status', () {
    final order = _order(tripId: 31, deliveryStatus: 'in_transit');
    expect(buyerOrderStep(order), 3);
    expect(buyerOrderStatusLabel(order), 'In transit');
  });

  test('a completed trip marks the order delivered', () {
    final order = _order(status: 'delivered', tripId: 31);
    expect(buyerOrderStep(order), 4);
    expect(buyerOrderStatusLabel(order), 'Delivered');
    expect(orderDelivered(order), isTrue);
  });

  test('a cancelled order shows the server word and is stopped', () {
    final order = _order(status: 'cancelled');
    expect(orderStopped(order), isTrue);
    expect(buyerOrderStatusLabel(order), 'Cancelled');
  });
}
