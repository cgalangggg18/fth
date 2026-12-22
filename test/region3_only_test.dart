import 'package:farmm/models/address/philippine_address_models.dart';
import 'package:farmm/services/address_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only Central Luzon (Region III) is offered at sign-up', () {
    expect(AddressService.isCentralLuzon(Region(code: '030000000', name: 'Central Luzon', regionName: 'Region III')), isTrue);
    expect(AddressService.isCentralLuzon(Region(code: '0300000000', name: 'Region III (Central Luzon)', regionName: '')), isTrue);
    expect(AddressService.isCentralLuzon(Region(code: '040000000', name: 'CALABARZON', regionName: 'Region IV-A')), isFalse);
    expect(AddressService.isCentralLuzon(Region(code: '130000000', name: 'National Capital Region', regionName: 'NCR')), isFalse);
  });
}
