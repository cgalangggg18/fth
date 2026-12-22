import 'package:farmm/services/logistics_service.dart';
import 'package:flutter_test/flutter_test.dart';

// Rows shaped like the v3 Mover API (/api/movers/): open-deliveries/,
// v3/deliveries/, v3/trips/ and drivers/.

void main() {
  test('an open delivery shows areas, fee and the buyer record', () {
    final o = OpenDelivery.tryParse({
      'order_id': 31,
      'pickup_date': '2026-12-22',
      'pickup_area': {'barangay': 'San Jose', 'municipality_city': 'Arayat', 'province': 'Pampanga'},
      'dropoff_area': {'barangay': 'Calulut', 'municipality_city': 'City of San Fernando', 'province': 'Pampanga'},
      'crop_name': 'Watermelon',
      'weight_kg': '120.00',
      'distance_km': '18.4',
      'delivery_fee': '950.00',
      'route_attribution': '© OpenStreetMap contributors',
      'buyer_record': {'strikes': 1, 'completed_orders': 4},
    })!;
    expect(o.orderId, 31);
    expect(o.pickupArea, 'Brgy. San Jose, Arayat, Pampanga');
    expect(o.dropoffArea, 'Brgy. Calulut, City of San Fernando, Pampanga');
    expect(o.weightKg, 120);
    expect(o.deliveryFee, 950);
    expect(o.buyerStrikes, 1);
    expect(o.buyerCompletedOrders, 4);
  });

  test('a chosen delivery moves accepted -> picked_up -> arrived', () {
    Map<String, Object?> row(String status, {int? trip}) => {
          'delivery_id': 5,
          'order_id': 31,
          'chosen_at': '2026-12-18T02:00:00Z',
          'status': status,
          'trip_id': trip,
          'pickup_date': '2026-12-22',
          'weight_kg': '120.00',
          'crop_name': 'Watermelon',
          'dropoff_address': {'barangay': 'Calulut', 'municipality_city': 'City of San Fernando', 'province': 'Pampanga'},
        };

    final waiting = LogisticsDelivery.tryParse(row('accepted'))!;
    expect(waiting.isV3, isTrue);
    expect(waiting.isWaiting, isTrue);
    expect(waiting.canRelease, isTrue);
    expect(waiting.canMarkPickedUp, isFalse, reason: 'it needs a trip first');
    expect(waiting.quantityKg, 120);
    expect(waiting.destination, isNotNull);

    final planned = LogisticsDelivery.tryParse(row('accepted', trip: 9))!;
    expect(planned.canMarkPickedUp, isTrue);

    final pickedUp = LogisticsDelivery.tryParse(row('picked_up', trip: 9))!;
    expect(pickedUp.canMarkArrived, isTrue);
    expect(pickedUp.canRelease, isFalse);
    expect(pickedUp.isWaiting, isFalse);

    final arrived = LogisticsDelivery.tryParse(row('arrived', trip: 9))!;
    expect(arrived.isDelivered, isTrue);
    expect(arrived.canMarkArrived, isFalse);
  });

  test('giving back is free until midnight Manila of the day before pickup', () {
    final d = LogisticsDelivery.tryParse({
      'delivery_id': 5,
      'order_id': 31,
      'status': 'accepted',
      'pickup_date': '2026-12-22',
    })!;
    // Midnight of Dec 21 in Manila is 16:00 UTC on Dec 20.
    expect(d.releaseGivesStrike(now: DateTime.utc(2026, 12, 20, 15, 59)), isFalse);
    expect(d.releaseGivesStrike(now: DateTime.utc(2026, 12, 20, 16, 0)), isTrue);
  });

  test('a v3 trip has a driver and moves by itself', () {
    final t = LogisticsTrip.tryParse({
      'trip_id': 9,
      'vehicle_id': 2,
      'driver_id': 4,
      'driver_name': 'Juan Dela Cruz',
      'trip_status': 1,
      'flow': 'v3',
      'order_ids': [31, 32],
    })!;
    expect(t.isV3, isTrue);
    expect(t.driverName, 'Juan Dela Cruz');
    expect(t.orderIds, [31, 32]);

    final old = LogisticsTrip.tryParse({'trip_id': 3, 'vehicle_id': 2, 'trip_status': 2, 'order_ids': [12]})!;
    expect(old.isV3, isFalse);
  });

  test('a driver', () {
    final d = LogisticsDriver.tryParse({
      'driver_id': 4,
      'full_name': 'Juan Dela Cruz',
      'phone_number': '09171234567',
      'licence_number': 'N01-23-456789',
      'licence_expiry': '2029-05-01',
    })!;
    expect(d.id, 4);
    expect(d.licenceExpiry, DateTime(2029, 5, 1));
    expect(LogisticsDriver.tryParse({'full_name': 'No id'}), isNull);
  });
}
