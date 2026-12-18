import 'package:farmm/models/farmer_order_model.dart';
import 'package:flutter_test/flutter_test.dart';

// The v3 Order object exactly as API_GUIDE.md (fth-web-v3) shows it, with
// the Farmer-only fields.
Map<String, dynamic> _v3(String status, {String fulfilment = 'mover', Map<String, dynamic> extra = const {}}) => {
      'order_id': 140, 'version': 3, 'status': status,
      'listing_id': 5, 'listing_title': 'Fresh tomatoes', 'listing_price_per_kg': 45.5,
      'crop_id': 7, 'crop_name': 'Tomato', 'farm_name': 'Green Acres',
      'buyer_id': 42, 'farmer_id': 12, 'is_preorder': false, 'fulfilment': fulfilment,
      'quantity_kg': 100.0, 'agreed_price_per_kg': 42.0, 'produce_total': 4200.0,
      'distance_km': 30.0, 'delivery_fee': 715.0, 'total': 4915.0,
      'route_attribution': '© OpenStreetMap contributors',
      'pickup_date': status == 'proposed' ? null : '2026-12-20',
      'proposed_at': '2026-12-15T02:00:00Z', 'accepted_at': null, 'decline_reason': null,
      'picked_up_at': null, 'arrived_at': null, 'has_arrival_photo': false,
      'payment_requested_at': null, 'pay_by': null, 'mover': null, 'history': [],
      'buyer_record': {'strikes': 2, 'completed_orders': 3}, 'buyer_name': 'Juan Dela Cruz',
      ...extra,
    };

void main() {
  test('a proposed v3 Order is read with its deal and the buyer record', () {
    final o = FarmerOrderModel.fromJson(_v3('proposed'));
    expect(o.isV3, isTrue);
    expect(o.orderId, '140');
    expect(o.needsAnswer, isTrue);
    expect(o.statusGroup, OrderStatusGroup.open);
    expect(o.cropName, 'Tomato');
    expect(o.quantityKg, 100.0);
    expect(o.agreedPricePerKg, 42.0);
    expect(o.listingPricePerKg, 45.5);
    expect(o.totalPayment, 4915.0);
    expect(o.deliveryFee, 715.0);
    expect(o.buyerStrikes, 2);
    expect(o.buyerCompletedOrders, 3);
    expect(o.buyerDisplayName, 'Juan Dela Cruz');
    expect(o.canMessageBuyer, isTrue);
    expect(o.createdAt, isNotNull);
  });

  test('statuses fall in the right group', () {
    expect(FarmerOrderModel.fromJson(_v3('accepted')).statusGroup, OrderStatusGroup.open);
    expect(FarmerOrderModel.fromJson(_v3('arrived')).statusGroup, OrderStatusGroup.open);
    expect(FarmerOrderModel.fromJson(_v3('completed')).statusGroup, OrderStatusGroup.delivered);
    expect(FarmerOrderModel.fromJson(_v3('completed')).isPaid, isTrue);
    for (final ended in ['declined', 'withdrawn', 'lapsed', 'cancelled', 'unpaid']) {
      expect(FarmerOrderModel.fromJson(_v3(ended)).statusGroup, OrderStatusGroup.cancelled, reason: ended);
    }
  });

  test('the pickup date is the order day', () {
    final o = FarmerOrderModel.fromJson(_v3('accepted'));
    expect(o.pickupDateRaw, '2026-12-20');
    expect(o.deliveryDateRaw, '2026-12-20');
    expect(o.pickupDate, DateTime(2026, 12, 20));
  });

  test('who can mark Picked Up and Arrived', () {
    expect(FarmerOrderModel.fromJson(_v3('accepted')).canMarkPickedUp, isFalse); // a Mover carries it
    expect(FarmerOrderModel.fromJson(_v3('accepted', fulfilment: 'buyer_pickup')).canMarkPickedUp, isTrue);
    expect(FarmerOrderModel.fromJson(_v3('accepted', fulfilment: 'farmer_delivers')).canMarkPickedUp, isTrue);
    expect(FarmerOrderModel.fromJson(_v3('picked_up', fulfilment: 'farmer_delivers')).canMarkArrived, isTrue);
    expect(FarmerOrderModel.fromJson(_v3('picked_up', fulfilment: 'buyer_pickup')).canMarkArrived, isFalse);
  });

  test('the Mover holding the delivery is read', () {
    final o = FarmerOrderModel.fromJson(_v3('accepted', extra: {
      'mover': {'name': 'Fast Movers', 'user_id': 77},
    }));
    expect(o.moverName, 'Fast Movers');
    expect(o.moverUserId, '77');
    expect(o.deliveryStatusLabel, 'Mover: Fast Movers');
  });

  test('old orders are not v3', () {
    final o = FarmerOrderModel.fromJson({
      'order_id': 30, 'total_payment': 2275.0, 'delivery_date': '2026-12-10', 'order_status': 1,
      'reservation_status': 'reserved', 'crop_name': 'Rice', 'buyer_id': 40,
      'items': [{'quantity_kg': 50.0, 'price_per_kg': 45.5}],
    });
    expect(o.isV3, isFalse);
    expect(o.needsAnswer, isFalse);
    expect(o.statusGroup, OrderStatusGroup.open);
  });

  test('an old order gets the buyer name from chat, and keeps a name it has', () {
    final old = FarmerOrderModel.fromJson({'order_id': 10, 'reservation_status': 'reserved', 'buyer_id': 40});
    expect(old.buyerDisplayName, isNull);
    final named = old.withBuyerName('Ana Cruz');
    expect(named.buyerDisplayName, 'Ana Cruz');
    expect(named.orderId, '10');
    expect(named.statusGroup, OrderStatusGroup.open);
    final v3 = FarmerOrderModel.fromJson(_v3('accepted'));
    expect(v3.withBuyerName('Other').buyerName, 'Other');
    expect(v3.withBuyerName('Other').agreedPricePerKg, 42.0);
  });
}
