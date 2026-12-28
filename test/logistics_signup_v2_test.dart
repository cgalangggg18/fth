import 'package:farmm/screens/logistics_signup/logistics_register_screen.dart';
import 'package:farmm/services/region3_address_service.dart';
import 'package:farmm/services/registration_service.dart';
import 'package:farmm/widgets/region3_address_form.dart';
import 'package:flutter_test/flutter_test.dart';

// The v2 Mover sign-up (API_GUIDE.md, POST /api/movers/v2/register/) needs
// exactly these 7 documents and addresses with a map pin.
void main() {
  test('the sign-up asks for exactly the 7 documents the server requires', () {
    expect(LogisticsDocs.all.map((d) => d.type).toList(), RegistrationService.moverDocumentTypes);
    expect(RegistrationService.moverDocumentTypes.toSet(), {
      'ltfrb_franchise_for_trucking',
      'vehicle_photo',
      'vehicle_driver_license',
      'national_id',
      'official_receipt',
      'certificate_of_registration',
      'nbi_clearance',
    });
  });

  test('an address is sent with its barangay map pin', () {
    const brgy = Region3Place('035416001', 'Calulut');
    const city = Region3City('035416', 'City of San Fernando', [brgy]);
    const province = Region3Province('0354', 'Pampanga', [city]);
    final form = Region3AddressForm();
    expect(form.toPayload(), isNull);

    form.chooseProvince(province);
    form.chooseCity(city, '2000');
    expect(form.postalLocked, isTrue);
    form.chooseBarangay(brgy, '15.093250, 120.649090');
    form.street.text = ' 12 Rizal St ';

    expect(form.toPayload(), {
      'street_address': '12 Rizal St',
      'barangay': 'Calulut',
      'municipality_city': 'City of San Fernando',
      'province': 'Pampanga',
      'postal_code': '2000',
      'country': 'Philippines',
      'gps_coordinates': '15.093250, 120.649090',
    });

    // A new province clears the city, barangay and pin.
    form.chooseProvince(const Region3Province('0349', 'Nueva Ecija', []));
    expect(form.toPayload(), isNull);
    expect(form.pin, isNull);
    form.dispose();
  });
}
