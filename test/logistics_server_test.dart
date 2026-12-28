import 'package:farmm/screens/logistics_dashboard/job_filters.dart';
import 'package:farmm/services/logistics_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a Consolidation Group is read as the guide shows it', () {
    final g = ConsolidationGroup.tryParse({
      'order_ids': [140, 141],
      'deliveries': [
        {'order_id': 140, 'weight_kg': 20.0, 'fits_vehicles': []},
        {'order_id': 141, 'weight_kg': 15.0},
      ],
      'total_kg': 35.0,
      'total_delivery_fee': 1430.0,
      'pickup_from': '2026-12-21',
      'pickup_to': '2026-12-23',
      'window_days': 3,
      'pickup_areas': [
        {'municipality_city': 'Capas', 'province': 'Tarlac'},
      ],
      'dropoff_area': {'municipality_city': 'City of San Fernando', 'province': 'Pampanga'},
      'threshold_kg': 1000.0,
      'ready': false,
      'kg_to_threshold': 965.0,
      'open_to_shared_pickup': true,
      'fits_vehicles': [
        {'vehicle_id': 7, 'name': 'Isuzu Elf', 'plate_number': 'ABC 1234', 'max_weight_capacity_kg': 2000.0, 'load_kg': 35.0},
      ],
    })!;
    expect(g.orderIds, [140, 141]);
    expect(g.deliveries.length, 2);
    expect(g.deliveries.first.fitsVehicles, isEmpty);
    expect(g.deliveries.last.fitsVehicles, isNull);
    expect(g.pickupAreas, ['Capas, Tarlac']);
    expect(g.dropoffArea, 'City of San Fernando, Pampanga');
    expect(g.ready, isFalse);
    expect(g.kgToThreshold, 965);
    expect(g.openToSharedPickup, isTrue);
    expect(g.fitsVehicles.single.name, 'Isuzu Elf');
  });

  test('a group needs at least two Orders', () {
    expect(ConsolidationGroup.tryParse({'order_ids': [1]}), isNull);
  });

  test('saved filters go to the server by its own names and come back', () {
    const f = JobFilters(sort: JobSort.highestFee, maxKm: 25, withinDays: 3, maxKg: 500, fitsTruck: true, minLeadDays: 1);
    final server = f.toServer();
    expect(server, {
      'max_km': 25.0,
      'max_lead_days': 3,
      'min_lead_days': 1,
      'max_kg': 500.0,
      'fits_my_vehicles': true,
      'sort': '-fee',
    });
    final back = JobFilters.fromServer(Map<String, dynamic>.from(server));
    expect(back.sort, JobSort.highestFee);
    expect(back.maxKm, 25);
    expect(back.withinDays, 3);
    expect(back.fitsTruck, isTrue);
    expect(const JobFilters().toServer(), {'sort': 'pickup_date'});
  });

  test('a Trip says whose stop order it has', () {
    final t = LogisticsTrip.tryParse({
      'trip_id': 5,
      'trip_status': 1,
      'flow': 'v3',
      'order_ids': [101, 103],
      'pickup_order_ids': [103, 101],
      'stop_order_source': 'suggested',
      'route': {'total_km': 70.0, 'total_minutes': 70},
    })!;
    expect(t.stopOrderSource, 'suggested');
    expect(t.pickupOrderIds, [103, 101]);
    expect(t.routeKm, 70);
    expect(t.routeMinutes, 70);
  });
}
