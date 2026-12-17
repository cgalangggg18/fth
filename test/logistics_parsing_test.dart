import 'package:farmm/services/logistics_service.dart';
import 'package:flutter_test/flutter_test.dart';

// Rows shaped like the backend's /api/logistics/ answers
// (logistics/operations.py: DeliveriesView, trip_data, VehicleSerializer).

void main() {
  test('a delivery waiting for a trip', () {
    final d = LogisticsDelivery.tryParse({
      'order_id': 12,
      'trip_id': null,
      'delivery_date': '2026-12-20',
      'reservation_status': 'reserved',
      'buyer_id': 9,
      'farmer_id': 7,
      'pickup_address': {
        'street_address': 'Purok 3',
        'barangay': 'San Jose',
        'municipality_city': 'Arayat',
        'province': 'Pampanga',
        'postal_code': '2012',
        'country': 'Philippines',
        'gps_coordinates': null,
      },
      'destination_address': null,
      'quantity_kg': '25.50',
    })!;
    expect(d.orderId, 12);
    expect(d.isWaiting, isTrue);
    expect(d.isDelivered, isFalse);
    expect(d.quantityKg, 25.5);
    expect(d.buyerId, '9');
    expect(d.farmerId, '7');
    expect(d.pickup!.oneLine, 'Purok 3, Brgy. San Jose, Arayat, Pampanga 2012');
    expect(d.destination, isNull);
  });

  test('a delivery on a trip and a delivered one', () {
    final onTrip = LogisticsDelivery.tryParse({'order_id': 3, 'trip_id': 5, 'reservation_status': 'reserved'})!;
    expect(onTrip.isWaiting, isFalse);
    final done = LogisticsDelivery.tryParse({'order_id': 4, 'trip_id': 5, 'reservation_status': 'delivered'})!;
    expect(done.isDelivered, isTrue);
  });

  test('a planned trip with its drop-off order', () {
    final t = LogisticsTrip.tryParse({
      'trip_id': 5,
      'vehicle_id': 2,
      'driver_id': 11,
      'trip_status': 1,
      'eta': '2026-12-20T01:30:00Z',
      'weight_utilization_pct': '42.50',
      'order_ids': [12, 3],
    })!;
    expect(t.status, TripStatus.planned);
    expect(t.isActive, isTrue);
    expect(t.orderIds, [12, 3]);
    expect(t.weightUtilizationPct, 42.5);
    expect(TripStatus.label(t.status), 'Planned');
    expect(TripStatus.label(TripStatus.completed), 'Completed');
  });

  test('a vehicle', () {
    final v = LogisticsVehicle.tryParse({
      'vehicle_id': 2,
      'truck_model': 'Isuzu Elf',
      'plate_number': 'ABC 1234',
      'max_weight_capacity_kg': '3000.00',
      'max_volume_capacity_m3': '15.00',
      'body_type': 1,
      'is_refrigerated': 1,
      'is_air_conditioned': null,
    })!;
    expect(v.model, 'Isuzu Elf');
    expect(v.maxWeightKg, 3000);
    expect(v.refrigerated, isTrue);
    expect(v.airConditioned, isNull);
  });

  test('rows without an id are skipped', () {
    expect(LogisticsDelivery.tryParse({'trip_id': 1}), isNull);
    expect(LogisticsTrip.tryParse('nope'), isNull);
    expect(LogisticsVehicle.tryParse(null), isNull);
  });
}
