import 'package:farmm/services/region3_address_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const catalogue = Region3Catalogue(
    [
      Region3Province('0354', 'Pampanga', [
        Region3City('035402', 'Apalit', [Region3Place('035402003', 'Balucuc')]),
        Region3City('035416', 'City of San Fernando', [
          Region3Place('035416010', 'Calulut'),
          Region3Place('035416020', 'Sto. Niño (Pob.)'),
        ]),
      ]),
    ],
    {},
    {'035402003': '14.95,120.76', '035416010': '15.06,120.68', '035416020': '15.03,120.69'},
  );

  test('finds the barangay pin from names as typed', () {
    expect(catalogue.pinForNames(province: 'Pampanga', city: 'Apalit', barangay: 'Balucuc'), '14.95,120.76');
    expect(catalogue.pinForNames(province: 'pampanga', city: 'San Fernando', barangay: 'Brgy. Calulut'), '15.06,120.68');
    expect(catalogue.pinForNames(province: '', city: 'City of San Fernando', barangay: 'sto nino pob'), '15.03,120.69');
  });

  test('typed names become the list\'s own spelling', () {
    expect(
      catalogue.officialNames(province: 'PAMPANGA', city: 'san fernando', barangay: 'Sto. Nino Pob'),
      (province: 'Pampanga', city: 'City of San Fernando', barangay: 'Sto. Niño (Pob.)'),
    );
    expect(catalogue.officialNames(province: 'Pampanga', city: 'Apalit', barangay: 'Calulut'), isNull);
  });

  test('no pin for a barangay that is not there', () {
    expect(catalogue.pinForNames(province: 'Pampanga', city: 'Apalit', barangay: 'Calulut'), isNull);
    expect(catalogue.pinForNames(province: 'Pampanga', city: 'Apalit', barangay: ''), isNull);
  });

  test('a map pin is "lat,lng"', () {
    expect(looksLikeMapPin('15.03,120.69'), isTrue);
    expect(looksLikeMapPin('15.759990, 121.560870'), isTrue);
    expect(looksLikeMapPin('Central Luzon'), isFalse);
    expect(looksLikeMapPin(''), isFalse);
  });
}
