import 'package:farmm/services/region3_address_service.dart';
import 'package:farmm/widgets/region3_address_form.dart';
import 'package:flutter_test/flutter_test.dart';

const _balibago = Region3Place('0330100011', 'Balibago');
const _pampang = Region3Place('0330100020', 'Pampang');
const _angeles = Region3City('0330100000', 'City of Angeles', [_balibago, _pampang]);
const _carranglan = Region3City('0304905000', 'Carranglan', []);
const _cabanatuan = Region3City('0304903000', 'City of Cabanatuan', []);

const _catalogue = Region3Catalogue(
  [
    Region3Province('0335400000', 'Pampanga', [_angeles]),
    Region3Province('0304900000', 'Nueva Ecija', [_carranglan, _cabanatuan]),
  ],
  {'0304903000': '3100'},
  {},
);

void main() {
  test('the 6 Region III towns the backend list leaves out have a postal code', () {
    for (final code in ['0304905000', '0304909000', '0304931000']) {
      expect(region3PostalCodesMissing[code], matches(RegExp(r'^\d{4}$')));
    }
    for (final code in ['0304917000', '0330100000', '0331400000']) {
      expect(region3PostalCodesSeveral[code]!.main, matches(RegExp(r'^\d{4}$')));
    }
  });

  test('one ZIP is locked; a city with several is suggested and editable', () {
    expect(_catalogue.postalCodeFor(_cabanatuan), '3100');
    expect(_catalogue.postalCodeFor(_carranglan), '3123');
    expect(_catalogue.postalCodeFor(_angeles), isNull);
    expect(_catalogue.suggestedPostalCodeFor(_angeles), '2009');
    expect(_catalogue.suggestedPostalCodeFor(_angeles, barangay: _balibago), '2024');
    expect(_catalogue.suggestedPostalCodeFor(_angeles, barangay: _pampang), '2009');

    expect(_catalogue.postalCodeForNames(city: 'Carranglan', province: 'Nueva Ecija'), (code: '3123', locked: true));
    expect(_catalogue.postalCodeForNames(city: 'Angeles City'), (code: '2009', locked: false));
  });

  test('the sign-up form fills in the suggestion and Balibago gets its own', () {
    final form = Region3AddressForm();
    form.chooseProvince(const Region3Province('0335400000', 'Pampanga', [_angeles]));
    form.chooseCity(_angeles, _catalogue.postalCodeFor(_angeles), suggestedPostalCode: _catalogue.suggestedPostalCodeFor(_angeles));
    expect(form.postal.text, '2009');
    expect(form.postalLocked, isFalse);
    form.chooseBarangay(_balibago, null, suggestedPostalCode: _catalogue.suggestedPostalCodeFor(_angeles, barangay: _balibago));
    expect(form.postal.text, '2024');
    form.dispose();
  });
}
