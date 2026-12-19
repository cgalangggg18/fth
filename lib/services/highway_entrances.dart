import 'route_planner.dart';

/// Expressway entrances in Region III that the route planner can end the
/// farm pickups at (paper: "sequencing of multiple farm collection stops
/// before entry to major highways such as NLEX and TPLEX").
///
/// Names and km markers are from Wikipedia's exit lists of NLEX and TPLEX
/// (December 2026). Those lists give no coordinates, so [lat] and [lng] are
/// left empty until someone fills them in from a map (in Google Maps: press
/// and hold on the toll plaza, then copy the two numbers it shows,
/// latitude first). An entrance without coordinates is skipped; with none
/// filled in, routes simply go from the farms to the buyers.
class HighwayEntranceSlot {
  final String highway;
  final String name;
  final double km;
  final double? lat;
  final double? lng;

  const HighwayEntranceSlot(this.highway, this.name, this.km, [this.lat, this.lng]);

  HighwayEntrance? get entrance => lat == null || lng == null
      ? null
      : HighwayEntrance(name: name, highway: highway, point: GeoPoint(lat!, lng!));
}

const List<HighwayEntranceSlot> highwayEntranceSlots = [
  // NLEX, Bulacan
  HighwayEntranceSlot('NLEX', 'Meycauayan', 20.128),
  HighwayEntranceSlot('NLEX', 'Marilao', 23.317),
  HighwayEntranceSlot('NLEX', 'Bocaue', 27.746),
  HighwayEntranceSlot('NLEX', 'Tambubong', 28.65),
  HighwayEntranceSlot('NLEX', 'Tabang (Guiguinto)', 32.885),
  HighwayEntranceSlot('NLEX', 'Balagtas', 33.36),
  HighwayEntranceSlot('NLEX', 'Santa Rita (Guiguinto)', 38.51),
  HighwayEntranceSlot('NLEX', 'Pulilan', 45),
  // NLEX, Pampanga
  HighwayEntranceSlot('NLEX', 'San Simon', 56.965),
  HighwayEntranceSlot('NLEX', 'Santo Tomas', 60),
  HighwayEntranceSlot('NLEX', 'San Fernando', 65.825),
  HighwayEntranceSlot('NLEX', 'Mexico', 72),
  HighwayEntranceSlot('NLEX', 'Angeles', 81.342),
  HighwayEntranceSlot('NLEX', 'Dau', 83.352),
  HighwayEntranceSlot('NLEX', 'Santa Ines', 88.70),
  // TPLEX, Tarlac
  HighwayEntranceSlot('TPLEX', 'Tarlac City (La Paz)', 124),
  HighwayEntranceSlot('TPLEX', 'Victoria', 131.062),
  HighwayEntranceSlot('TPLEX', 'Pura (Gerona)', 139.079),
  HighwayEntranceSlot('TPLEX', 'Ramos (Paniqui)', 145.01),
  HighwayEntranceSlot('TPLEX', 'Anao (Moncada)', 150.722),
];

/// The entrances with coordinates filled in.
List<HighwayEntrance> get highwayEntrances => [
      for (final slot in highwayEntranceSlots) ?slot.entrance,
    ];
