import 'package:farmm/screens/logistics_dashboard/job_filters.dart';
import 'package:farmm/services/logistics_service.dart';
import 'package:farmm/services/route_planner.dart';
import 'package:flutter_test/flutter_test.dart';

PlanDelivery d(int id, GeoPoint? farm, GeoPoint? buyer, {double kg = 100, DateTime? date}) =>
    PlanDelivery(orderId: id, farm: farm, buyer: buyer, kg: kg, date: date);

void main() {
  group('Map pins', () {
    test('reads the server format, rejects junk and places outside the Philippines', () {
      expect(GeoPoint.tryParse('15.093250, 120.649090'), const GeoPoint(15.09325, 120.64909));
      expect(GeoPoint.tryParse('15.48,120.59'), const GeoPoint(15.48, 120.59));
      expect(GeoPoint.tryParse('Central Luzon'), isNull);
      expect(GeoPoint.tryParse('51.5, -0.12'), isNull);
      expect(GeoPoint.tryParse(null), isNull);
    });

    test('straight-line distance is right (1 degree of latitude ≈ 111 km)', () {
      expect(straightKm(const GeoPoint(15, 120), const GeoPoint(16, 120)), closeTo(111.2, 0.5));
      expect(roadKm(const GeoPoint(15, 120), const GeoPoint(16, 120)), closeTo(111.2 * 1.3, 0.7));
    });

    test('LogisticsAddress keeps the pin', () {
      final a = LogisticsAddress.tryParse({'barangay': 'Calulut', 'municipality_city': 'San Fernando', 'gps_coordinates': '15.09,120.64'});
      expect(a!.gps, '15.09,120.64');
      expect(a.shortPlace, 'Brgy. Calulut, San Fernando');
    });
  });

  group('Route optimization', () {
    // Farms along a line going east, buyers further east.
    const f1 = GeoPoint(15.00, 120.50);
    const f2 = GeoPoint(15.00, 120.55);
    const f3 = GeoPoint(15.00, 120.60);
    const b1 = GeoPoint(15.00, 120.80);
    const b2 = GeoPoint(15.00, 120.85);

    test('collects every farm before any buyer, in a straight sweep', () {
      final route = planRoute([d(1, f3, b2), d(2, f1, b1), d(3, f2, b1)]);
      final kinds = route.stops.map((s) => s.kind).toList();
      expect(kinds, [StopKind.farm, StopKind.farm, StopKind.farm, StopKind.buyer, StopKind.buyer]);
      expect(route.farms.map((s) => s.point), [f1, f2, f3]);
      expect(route.buyers.map((s) => s.point), [b1, b2]);
      // Two orders to one buyer share a stop, in drop-off order.
      expect(route.dropOffOrder, [2, 3, 1]);
    });

    test('the planned order is never longer than the order ticked', () {
      final ticked = [d(1, f3, b2), d(2, f1, b1), d(3, f2, b1)];
      final planned = planRoute(ticked);
      final asTicked = measureRoute([
        for (final x in ticked) RouteStop(kind: StopKind.farm, point: x.farm!, orderIds: [x.orderId], label: ''),
        for (final x in ticked) RouteStop(kind: StopKind.buyer, point: x.buyer!, orderIds: [x.orderId], label: ''),
      ], const [], null);
      expect(planned.totalKm, lessThanOrEqualTo(asTicked.totalKm + 1e-6));
    });

    test('2-opt untangles a crossing path', () {
      // A square visited corner to corner crosses itself; the best open path doesn't.
      final pts = [const GeoPoint(15, 120), const GeoPoint(15.1, 120.1), const GeoPoint(15, 120.1), const GeoPoint(15.1, 120)];
      final path = shortPath<GeoPoint>(pts, (p) => p, start: const GeoPoint(14.95, 120));
      expect(pathKm([const GeoPoint(14.95, 120), ...path]), lessThan(pathKm([const GeoPoint(14.95, 120), ...pts])));
    });

    test('ends the farm pickups at the highway entrance when the buyers are far', () {
      const entrance = HighwayEntrance(name: 'Test', highway: 'NLEX', point: GeoPoint(15.0, 120.65));
      final far = planRoute([d(1, f1, const GeoPoint(15.0, 121.0)), d(2, f3, const GeoPoint(15.0, 121.05))], entrances: [entrance]);
      expect(far.highway, isNotNull);
      final h = far.stops.indexWhere((s) => s.kind == StopKind.highway);
      expect(far.stops.take(h).every((s) => s.kind == StopKind.farm), isTrue);
      expect(far.stops.skip(h + 1).every((s) => s.kind == StopKind.buyer), isTrue);

      // A short trip stays on local roads.
      final near = planRoute([d(1, f1, f2)], entrances: [entrance]);
      expect(near.highway, isNull);
    });

    test('deliveries without pins go last, in the order given', () {
      final route = planRoute([d(1, null, b1), d(2, f1, b1), d(3, f2, null)]);
      expect(route.dropOffOrder, [2, 1, 3]);
      expect(route.withoutPins, [1, 3]);
    });

    test('time counts driving and 15 minutes per stop', () {
      final route = planRoute([d(1, f1, b1)]);
      final driving = route.totalKm / RouteAssumptions.localKmPerHour * 60;
      expect(route.duration.inMinutes, closeTo(driving + 2 * 15, 1));
      final leave = DateTime(2026, 12, 21, 6);
      expect(route.arrival(leave), leave.add(route.duration));
    });
  });

  group('Order consolidation and weight threshold', () {
    const farmA = GeoPoint(15.05, 120.65);
    const farmB = GeoPoint(15.08, 120.68);
    const buyer = GeoPoint(15.15, 120.59);
    const farAway = GeoPoint(16.0, 120.4);
    final day = DateTime(2026, 12, 21);

    test('groups nearby deliveries within 3 days onto the smallest truck that fits', () {
      final loads = suggestTrips([
        d(1, farmA, buyer, kg: 400, date: day),
        d(2, farmB, buyer, kg: 300, date: day.add(const Duration(days: 2))),
        d(3, farmA, buyer, kg: 200, date: day.add(const Duration(days: 3))), // outside the window
        d(4, farAway, buyer, kg: 100, date: day), // farm too far
      ], [(id: 10, maxKg: 1000), (id: 11, maxKg: 4000)], thresholdPct: 70);
      final first = loads.firstWhere((l) => l.orderIds.contains(1));
      expect(first.orderIds, [1, 2]);
      expect(first.kg, 700);
      expect(first.vehicleId, 10);
      expect(first.ready, isTrue); // 700 of 1000 = 70%
      expect(loads.any((l) => l.orderIds.contains(3) && !l.orderIds.contains(1)), isTrue);
      expect(loads.any((l) => l.orderIds.contains(4) && l.orderIds.length == 1), isTrue);
    });

    test('a load below the threshold says how much more it needs', () {
      final loads = suggestTrips([d(1, farmA, buyer, kg: 500, date: day)], [(id: 10, maxKg: 1000)], thresholdPct: 80);
      expect(loads.single.ready, isFalse);
      expect(loads.single.kgToThreshold, 300);
    });

    test('never goes over the biggest truck', () {
      final loads = suggestTrips([
        d(1, farmA, buyer, kg: 600, date: day),
        d(2, farmB, buyer, kg: 600, date: day),
      ], [(id: 10, maxKg: 1000)]);
      expect(loads.length, 2);
      expect(loads.every((l) => l.kg <= 1000), isTrue);
    });

    test('no trucks or no pins: no suggestions', () {
      expect(suggestTrips([d(1, farmA, buyer)], []), isEmpty);
      expect(suggestTrips([d(1, null, buyer)], [(id: 1, maxKg: 1000)]), isEmpty);
    });
  });

  group('Job filters', () {
    final today = DateTime(2026, 12, 20);
    OpenDelivery job(int id, {double? km, DateTime? date, double? kg, double? fee}) =>
        OpenDelivery(orderId: id, distanceKm: km, pickupDate: date, weightKg: kg, deliveryFee: fee);
    final jobs = [
      job(1, km: 40, date: DateTime(2026, 12, 20), kg: 1500, fee: 900),
      job(2, km: 8, date: DateTime(2026, 12, 23), kg: 300, fee: 400),
      job(3, km: 22, date: DateTime(2026, 12, 21), kg: 800, fee: 650),
    ];

    test('filters by distance, date, weight and lead time', () {
      List<int> ids(JobFilters f, {double? truck}) =>
          [for (final j in jobs) if (f.shows(j, today: today, biggestTruckKg: truck)) j.orderId];
      expect(ids(const JobFilters(maxKm: 25)), [2, 3]);
      expect(ids(const JobFilters(withinDays: 0)), [1]);
      expect(ids(const JobFilters(maxKg: 1000)), [2, 3]);
      expect(ids(const JobFilters(minLeadDays: 2)), [2]);
      expect(ids(const JobFilters(fitsTruck: true), truck: 1000), [2, 3]);
      expect(const JobFilters(maxKm: 25, minLeadDays: 1).activeCount, 2);
    });

    test('sorts by each preference', () {
      List<int> order(JobSort s) => JobFilters(sort: s).sorted(jobs).map((j) => j.orderId).toList();
      expect(order(JobSort.soonest), [1, 3, 2]);
      expect(order(JobSort.shortest), [2, 3, 1]);
      expect(order(JobSort.heaviest), [1, 3, 2]);
      expect(order(JobSort.highestFee), [1, 3, 2]);
    });

    test('saved preferences come back the same', () {
      const f = JobFilters(sort: JobSort.shortest, maxKm: 25, withinDays: 2, fitsTruck: true, minLeadDays: 1);
      final back = JobFilters.fromJson(f.toJson());
      expect(back.sort, JobSort.shortest);
      expect(back.maxKm, 25);
      expect(back.withinDays, 2);
      expect(back.fitsTruck, isTrue);
      expect(back.minLeadDays, 1);
    });
  });
}
