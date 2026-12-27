import 'package:farmm/services/address_service.dart';
import 'package:farmm/services/region3_address_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const catalogue = Region3Catalogue(
    [
      Region3Province('0301400000', 'Bulacan', [
        Region3City('0301403000', 'City of Baliwag', [Region3Place('0301403001', 'Bagong Nayon')]),
        Region3City('0301420000', 'City of San Jose Del Monte', [
          Region3Place('0301420060', 'Muzon East'),
          Region3Place('0301420061', 'Muzon Proper'),
        ]),
      ]),
      Region3Province('0305400000', 'Pampanga', [
        Region3City('0305402000', 'Apalit', [Region3Place('0305402001', 'Balucuc')]),
      ]),
    ],
    {'0301403000': '3006', '0305402000': '2016'},
    {},
  );
  final service = AddressService(load: () async => catalogue);

  test('farmer sign-up offers only Central Luzon, with the backend\'s names', () async {
    final region = (await service.getCentralLuzon()).single;
    expect(region.name, 'Central Luzon');
    final provinces = await service.getProvinces(region.code);
    expect(provinces.map((p) => p.name), ['Bulacan', 'Pampanga']);
    final cities = await service.getMunicipalities(provinces.first.code);
    expect(cities.map((c) => c.name), ['City of Baliwag', 'City of San Jose Del Monte']);
    final barangays = await service.getBarangays(cities.last.code);
    expect(barangays.map((b) => b.name), ['Muzon East', 'Muzon Proper']);
    expect(barangays.first.code, '0301420060');
  });

  test('the postal code comes from the same list', () async {
    expect(await service.lookupPostalCode('City of Baliwag', province: 'Bulacan'), (code: '3006', locked: true));
  });

  test('a list that can\'t be downloaded is an error, so "Try again" shows', () async {
    final offline = AddressService(load: () async => throw Exception('offline'));
    await expectLater(offline.getCentralLuzon(), throwsException);
    expect(await offline.lookupPostalCode('Apalit'), (code: '', locked: false));
  });
}
