import 'dart:math' as math;

/// Route optimization and order consolidation for logistics companies
/// (paper, Objective 5: "order consolidation, … scheduled trucking with
/// weight thresholds, and multi-stop route optimization").
///
/// Everything here runs on the phone from the map pins the server already
/// sends with each chosen Delivery; nothing is sent anywhere. Distances are
/// straight-line distances × [roadFactor], so every km and time is an
/// estimate (paper, Delimitation 6).
///
/// The route: collect every farm first (pickups), ordered so the truck ends
/// next to the highway entrance (or the buyers, when no entrance is set),
/// then drop off at every buyer. Each part is ordered with nearest-neighbour
/// and then improved with 2-opt (reversing a part of the path whenever that
/// makes it shorter, until nothing improves).

/// A place on the map.
class GeoPoint {
  final double lat;
  final double lng;
  const GeoPoint(this.lat, this.lng);

  /// "15.48,120.59" or "15.48, 120.59" (the server's `gps_coordinates`).
  /// Null for anything else, or for a point outside the Philippines.
  static GeoPoint? tryParse(String? text) {
    if (text == null) return null;
    final parts = text.split(',');
    if (parts.length != 2) return null;
    final lat = double.tryParse(parts[0].trim());
    final lng = double.tryParse(parts[1].trim());
    if (lat == null || lng == null) return null;
    // The Philippines: about 4.5–21.5 °N, 116–127 °E.
    if (lat < 4 || lat > 22 || lng < 116 || lng > 127) return null;
    return GeoPoint(lat, lng);
  }

  /// "15.480000,120.590000" for map links.
  String get query => '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';

  @override
  bool operator ==(Object other) => other is GeoPoint && other.lat == lat && other.lng == lng;

  @override
  int get hashCode => Object.hash(lat, lng);
}

/// Settings of the estimate. Kept together so Chapter III can cite them.
class RouteAssumptions {
  RouteAssumptions._();

  /// Roads are longer than a straight line. 1.3 is a common circuity
  /// factor for rural roads.
  static const double roadFactor = 1.3;

  /// Average truck speed on provincial and barangay roads.
  static const double localKmPerHour = 35;

  /// Average truck speed on an expressway (NLEX, SCTEX, TPLEX).
  static const double highwayKmPerHour = 70;

  /// Loading at each farm and unloading at each buyer.
  static const int minutesPerStop = 15;

  /// A highway is only worth it when the farms and the buyers are at least
  /// this far apart (straight line).
  static const double highwayMinKm = 20;

  /// Paper: orders are grouped within a window of up to three days.
  static const int consolidationDays = 3;

  /// Deliveries are put on one truck only when their farms are this close
  /// together, and their buyers too (straight line).
  static const double clusterKm = 30;

  /// Dispatch once the load is at least this share of the truck's capacity,
  /// unless the company sets its own threshold.
  static const int defaultThresholdPct = 70;
}

/// Straight-line distance in km (haversine).
double straightKm(GeoPoint a, GeoPoint b) {
  const earthKm = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLng = rad(b.lng - a.lng);
  final h = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLng / 2), 2);
  return 2 * earthKm * math.asin(math.min(1, math.sqrt(h)));
}

/// Estimated road distance in km.
double roadKm(GeoPoint a, GeoPoint b) => straightKm(a, b) * RouteAssumptions.roadFactor;

/// An expressway entrance the farm pickups lead to.
class HighwayEntrance {
  final String name;
  final String highway;
  final GeoPoint point;
  const HighwayEntrance({required this.name, required this.highway, required this.point});
}

/// One delivery as the planner needs it.
class PlanDelivery {
  final int orderId;
  final GeoPoint? farm;
  final GeoPoint? buyer;
  final double kg;
  final DateTime? date;

  /// Shown on the stop: e.g. "Corn • Brgy. Calulut, San Fernando".
  final String farmLabel;
  final String buyerLabel;

  const PlanDelivery({
    required this.orderId,
    required this.farm,
    required this.buyer,
    required this.kg,
    this.date,
    this.farmLabel = '',
    this.buyerLabel = '',
  });

  bool get hasPins => farm != null && buyer != null;
}

enum StopKind { farm, highway, buyer }

/// One stop of a route. Deliveries from the same farm (or to the same buyer)
/// share one stop.
class RouteStop {
  final StopKind kind;
  final GeoPoint point;
  final List<int> orderIds;
  final String label;

  const RouteStop({required this.kind, required this.point, required this.orderIds, required this.label});
}

/// A planned route: stops in order, with estimated distance and time.
class PlannedRoute {
  final List<RouteStop> stops;

  /// Deliveries without both map pins: they go last, in the order given.
  final List<int> withoutPins;
  final double totalKm;
  final Duration duration;
  final HighwayEntrance? highway;

  const PlannedRoute({
    required this.stops,
    required this.withoutPins,
    required this.totalKm,
    required this.duration,
    this.highway,
  });

  /// The drop-off order the server stores (order_ids), pins first.
  List<int> get dropOffOrder => [
        for (final s in stops)
          if (s.kind == StopKind.buyer) ...s.orderIds,
        ...withoutPins,
      ];

  List<RouteStop> get farms => [for (final s in stops) if (s.kind == StopKind.farm) s];
  List<RouteStop> get buyers => [for (final s in stops) if (s.kind == StopKind.buyer) s];

  /// Arrival at the last buyer when the truck leaves the first farm at
  /// [departure].
  DateTime arrival(DateTime departure) => departure.add(duration);
}

// --- Ordering -----------------------------------------------------------

/// Length of an open path through [points] in that order.
double pathKm(List<GeoPoint> points) {
  double km = 0;
  for (int i = 1; i < points.length; i++) {
    km += roadKm(points[i - 1], points[i]);
  }
  return km;
}

/// Orders [items] into a short open path. [start] (if given) is where the
/// truck comes from, [end] (if given) where it must go next; neither is part
/// of the result. Nearest-neighbour from the start (or, with only an end,
/// from the point farthest from the end), then 2-opt.
List<T> shortPath<T>(List<T> items, GeoPoint Function(T) at, {GeoPoint? start, GeoPoint? end}) {
  if (items.length <= 1) return List.of(items);

  // Nearest neighbour.
  final left = List.of(items);
  final path = <T>[];
  GeoPoint? here = start;
  if (here == null) {
    // No start: begin at the item farthest from the end (or from the middle),
    // so the path sweeps towards it.
    final anchor = end ?? _centre(items.map(at).toList());
    left.sort((a, b) => straightKm(at(b), anchor).compareTo(straightKm(at(a), anchor)));
    path.add(left.removeAt(0));
    here = at(path.first);
  }
  while (left.isNotEmpty) {
    final from = here!;
    left.sort((a, b) => straightKm(from, at(a)).compareTo(straightKm(from, at(b))));
    final next = left.removeAt(0);
    path.add(next);
    here = at(next);
  }

  // 2-opt: reverse path[i..j] whenever that shortens the whole route
  // (start → path → end).
  double length(List<T> p) => pathKm([?start, ...p.map(at), ?end]);
  var best = length(path);
  var improved = true;
  var rounds = 0;
  while (improved && rounds < 50) {
    improved = false;
    rounds++;
    for (int i = 0; i < path.length - 1; i++) {
      for (int j = i + 1; j < path.length; j++) {
        final candidate = [...path.sublist(0, i), ...path.sublist(i, j + 1).reversed, ...path.sublist(j + 1)];
        final km = length(candidate);
        if (km + 1e-9 < best) {
          path
            ..clear()
            ..addAll(candidate);
          best = km;
          improved = true;
        }
      }
    }
  }
  return path;
}

GeoPoint _centre(List<GeoPoint> points) {
  double lat = 0, lng = 0;
  for (final p in points) {
    lat += p.lat;
    lng += p.lng;
  }
  return GeoPoint(lat / points.length, lng / points.length);
}

/// Merges deliveries at the same pin into one stop, keeping first-seen order.
List<RouteStop> _stops(List<PlanDelivery> deliveries, StopKind kind) {
  final byPoint = <GeoPoint, RouteStop>{};
  for (final d in deliveries) {
    final point = kind == StopKind.farm ? d.farm! : d.buyer!;
    final label = kind == StopKind.farm ? d.farmLabel : d.buyerLabel;
    final existing = byPoint[point];
    if (existing == null) {
      byPoint[point] = RouteStop(kind: kind, point: point, orderIds: [d.orderId], label: label);
    } else {
      existing.orderIds.add(d.orderId);
    }
  }
  return byPoint.values.toList();
}

/// The best highway entrance between the farms and the buyers, or null when
/// none is set or the trip is short enough for local roads.
HighwayEntrance? pickHighway(List<GeoPoint> farms, List<GeoPoint> buyers, List<HighwayEntrance> entrances) {
  if (entrances.isEmpty || farms.isEmpty || buyers.isEmpty) return null;
  final farmCentre = _centre(farms);
  final buyerCentre = _centre(buyers);
  final direct = straightKm(farmCentre, buyerCentre);
  if (direct < RouteAssumptions.highwayMinKm) return null;
  HighwayEntrance? best;
  double bestKm = double.infinity;
  for (final e in entrances) {
    final km = straightKm(farmCentre, e.point) + straightKm(e.point, buyerCentre);
    if (km < bestKm) {
      bestKm = km;
      best = e;
    }
  }
  // Not worth it when the entrance is a big detour.
  if (best == null || bestKm > direct * 1.25) return null;
  return best;
}

/// Plans the route for [deliveries]: farms first (ending near the highway
/// entrance, if any), then buyers.
PlannedRoute planRoute(List<PlanDelivery> deliveries, {List<HighwayEntrance> entrances = const []}) {
  final pinned = [for (final d in deliveries) if (d.hasPins) d];
  final withoutPins = [for (final d in deliveries) if (!d.hasPins) d.orderId];
  if (pinned.isEmpty) {
    return PlannedRoute(stops: const [], withoutPins: withoutPins, totalKm: 0, duration: Duration.zero);
  }

  final farmStops = _stops(pinned, StopKind.farm);
  final buyerStops = _stops(pinned, StopKind.buyer);
  final highway = pickHighway(
    farmStops.map((s) => s.point).toList(),
    buyerStops.map((s) => s.point).toList(),
    entrances,
  );

  final buyerCentre = _centre(buyerStops.map((s) => s.point).toList());
  final farms = shortPath<RouteStop>(farmStops, (s) => s.point, end: highway?.point ?? buyerCentre);
  final buyers = shortPath<RouteStop>(buyerStops, (s) => s.point, start: highway?.point ?? farms.last.point);

  return _measure([
    ...farms,
    if (highway != null)
      RouteStop(kind: StopKind.highway, point: highway.point, orderIds: const [], label: '${highway.highway} ${highway.name}'),
    ...buyers,
  ], withoutPins, highway);
}

/// Distance and time of [stops] in the given order (after the manager moves
/// a stop, the route is measured again).
PlannedRoute measureRoute(List<RouteStop> stops, List<int> withoutPins, HighwayEntrance? highway) =>
    _measure(stops, withoutPins, highway);

PlannedRoute _measure(List<RouteStop> stops, List<int> withoutPins, HighwayEntrance? highway) {
  double km = 0;
  double hours = 0;
  for (int i = 1; i < stops.length; i++) {
    final leg = roadKm(stops[i - 1].point, stops[i].point);
    km += leg;
    // The leg that leaves the highway entrance is driven on the expressway.
    final onHighway = stops[i - 1].kind == StopKind.highway;
    hours += leg / (onHighway ? RouteAssumptions.highwayKmPerHour : RouteAssumptions.localKmPerHour);
  }
  final working = stops.where((s) => s.kind != StopKind.highway).length;
  final minutes = (hours * 60).round() + working * RouteAssumptions.minutesPerStop;
  return PlannedRoute(
    stops: stops,
    withoutPins: withoutPins,
    totalKm: km,
    duration: Duration(minutes: minutes),
    highway: highway,
  );
}

// --- Consolidation ------------------------------------------------------

/// A suggested truck load: deliveries that can share one truck.
class SuggestedTrip {
  final List<PlanDelivery> deliveries;
  final double kg;

  /// The smallest free truck that can carry it, and how full it would be.
  final int? vehicleId;
  final double? capacityKg;

  /// Load reached the company's weight threshold: ready to dispatch.
  final bool ready;

  /// kg still missing to reach the threshold (0 when ready).
  final double kgToThreshold;
  final DateTime? firstDate;
  final DateTime? lastDate;

  const SuggestedTrip({
    required this.deliveries,
    required this.kg,
    required this.ready,
    required this.kgToThreshold,
    this.vehicleId,
    this.capacityKg,
    this.firstDate,
    this.lastDate,
  });

  double? get loadPct => capacityKg == null || capacityKg! <= 0 ? null : kg / capacityKg! * 100;
  List<int> get orderIds => [for (final d in deliveries) d.orderId];
}

/// A free truck for [suggestTrips]: its id and maximum load.
typedef TruckCapacity = ({int id, double maxKg});

/// Groups waiting deliveries into truck loads (paper: order consolidation
/// within a window of up to three days, dispatched once the weight
/// threshold is reached):
///  1. oldest pickup date first, a load takes deliveries whose date is within
///     [RouteAssumptions.consolidationDays] of its first one, whose farm is
///     near its first farm and whose buyer is near its first buyer;
///  2. a load never goes over the biggest free truck;
///  3. each load gets the smallest free truck that fits, and is "ready" when
///     it fills at least [thresholdPct] of it.
/// Deliveries without both map pins are left out.
List<SuggestedTrip> suggestTrips(
  List<PlanDelivery> waiting,
  List<TruckCapacity> trucks, {
  int thresholdPct = RouteAssumptions.defaultThresholdPct,
}) {
  final free = [for (final t in trucks) if (t.maxKg > 0) t]..sort((a, b) => a.maxKg.compareTo(b.maxKg));
  if (free.isEmpty) return const [];
  final biggest = free.last.maxKg;

  final left = [for (final d in waiting) if (d.hasPins && d.kg > 0 && d.kg <= biggest) d]
    ..sort((a, b) {
      final da = a.date, db = b.date;
      if (da == null && db == null) return a.orderId.compareTo(b.orderId);
      if (da == null) return 1;
      if (db == null) return -1;
      return da.compareTo(db);
    });

  final result = <SuggestedTrip>[];
  while (left.isNotEmpty) {
    final seed = left.removeAt(0);
    final load = [seed];
    double kg = seed.kg;
    for (final d in List.of(left)) {
      if (kg + d.kg > biggest) continue;
      if (!_withinWindow(seed.date, d.date)) continue;
      if (straightKm(seed.farm!, d.farm!) > RouteAssumptions.clusterKm) continue;
      if (straightKm(seed.buyer!, d.buyer!) > RouteAssumptions.clusterKm) continue;
      load.add(d);
      kg += d.kg;
      left.remove(d);
    }
    final truck = free.firstWhere((t) => t.maxKg >= kg);
    final threshold = truck.maxKg * thresholdPct / 100;
    final dates = [for (final d in load) ?d.date]..sort();
    result.add(SuggestedTrip(
      deliveries: load,
      kg: kg,
      vehicleId: truck.id,
      capacityKg: truck.maxKg,
      ready: kg >= threshold,
      kgToThreshold: kg >= threshold ? 0 : threshold - kg,
      firstDate: dates.isEmpty ? null : dates.first,
      lastDate: dates.isEmpty ? null : dates.last,
    ));
  }
  // Ready loads first, then the fullest.
  result.sort((a, b) {
    if (a.ready != b.ready) return a.ready ? -1 : 1;
    return (b.loadPct ?? 0).compareTo(a.loadPct ?? 0);
  });
  return result;
}

bool _withinWindow(DateTime? a, DateTime? b) {
  if (a == null || b == null) return a == null && b == null;
  final days = DateTime(b.year, b.month, b.day).difference(DateTime(a.year, a.month, a.day)).inDays.abs();
  // A three-day window: the first day and the two after it.
  return days < RouteAssumptions.consolidationDays;
}
