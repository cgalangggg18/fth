import 'package:farmm/screens/logistics_dashboard/logistics_navigation.dart';
import 'package:farmm/services/logistics_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const farmA = LogisticsAddress(barangay: 'Calulut', city: 'San Fernando', province: 'Pampanga');
  const farmB = LogisticsAddress(city: 'Arayat', province: 'Pampanga');
  const buyer1 = LogisticsAddress(street: '12 Rizal St.', city: 'Angeles', province: 'Pampanga');
  const buyer2 = LogisticsAddress(city: 'Mabalacat', province: 'Pampanga');

  test('one address becomes the destination', () {
    final uri = LogisticsNavigation.directionsUri([LogisticsNavigation.place(buyer1)])!;
    expect(uri.host, 'www.google.com');
    expect(uri.queryParameters['destination'], '12 Rizal St., Angeles, Pampanga, Philippines');
    expect(uri.queryParameters.containsKey('waypoints'), isFalse);
    expect(uri.queryParameters['travelmode'], 'driving');
  });

  test('no address gives no link', () {
    expect(LogisticsNavigation.directionsUri([]), isNull);
    expect(LogisticsNavigation.directionsUri(['  ']), isNull);
  });

  test('a trip visits each farm once, then the buyers in order', () {
    final deliveries = [
      const LogisticsDelivery(orderId: 1, status: 'reserved', pickup: farmA, destination: buyer1),
      const LogisticsDelivery(orderId: 2, status: 'reserved', pickup: farmB, destination: buyer2),
      const LogisticsDelivery(orderId: 3, status: 'reserved', pickup: farmA, destination: buyer1),
    ];
    final stops = LogisticsNavigation.tripStops(deliveries);
    expect(stops, [
      LogisticsNavigation.place(farmA),
      LogisticsNavigation.place(farmB),
      LogisticsNavigation.place(buyer1),
      LogisticsNavigation.place(buyer2),
      LogisticsNavigation.place(buyer1),
    ]);
    final uri = LogisticsNavigation.directionsUri(stops)!;
    expect(uri.queryParameters['destination'], LogisticsNavigation.place(buyer1));
    expect(uri.queryParameters['waypoints']!.split('|'), hasLength(4));
  });

  test('the same address twice in a row is one stop', () {
    final uri = LogisticsNavigation.directionsUri(['A', 'A', 'B'])!;
    expect(uri.queryParameters['waypoints'], 'A');
    expect(uri.queryParameters['destination'], 'B');
  });
}
