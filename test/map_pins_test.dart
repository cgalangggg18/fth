import 'package:farmm/services/map_pins_service.dart';
import 'package:farmm/services/region3_address_service.dart';
import 'package:farmm/services/registration_service.dart';
import 'package:farmm/widgets/region3_address_form.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('map-pins: the needed addresses get their place from the list', () {
    final pins = MapPins.fromJson({
      'addresses': [
        {'kind': 'home', 'address_id': 11, 'label': 'Your home address', 'farm_id': null,
         'place': 'Barangay I, Baler, Aurora', 'has_pin': false, 'needed': false},
        {'kind': 'farm', 'address_id': 12, 'label': 'Hilltop', 'farm_id': 3,
         'place': 'Sumacab Este, City of Cabanatuan, Nueva Ecija', 'has_pin': false, 'needed': true},
      ],
      'needed': [
        {'kind': 'farm', 'address_id': 12, 'label': 'Hilltop', 'farm_id': 3, 'needed_for': 'listing this Farm'},
      ],
    });
    expect(pins.addresses.length, 2);
    final farm = pins.needed.single;
    expect(farm.farmId, 3);
    expect(farm.neededFor, 'listing this Farm');
    expect(farm.place, 'Sumacab Este, City of Cabanatuan, Nueva Ecija');
    expect(farm.placeParts!.barangay, 'Sumacab Este');
    expect(farm.placeParts!.city, 'City of Cabanatuan');
    expect(farm.placeParts!.province, 'Nueva Ecija');
  });

  test('an address with no pin from the list says no_pin', () {
    const brgy = Region3Place('035416001', 'Calulut');
    const city = Region3City('035416', 'City of San Fernando', [brgy]);
    const province = Region3Province('0354', 'Pampanga', [city]);
    final form = Region3AddressForm();
    form.chooseProvince(province);
    form.chooseCity(city, '2000');
    form.chooseBarangay(brgy, null);
    final payload = form.toPayload()!;
    expect(payload.containsKey('gps_coordinates'), isFalse);
    expect(payload['no_pin'], true);
    form.dispose();
  });

  test('psgc10 still turns a 9-digit code into the server form', () {
    expect(RegistrationService.psgc10('035402001'), '0305402001');
  });
}
