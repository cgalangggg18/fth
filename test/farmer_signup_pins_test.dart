import 'dart:convert';
import 'dart:io';
import 'package:farmm/services/registration_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PSGC codes are turned into the server\'s 10-digit form', () {
    expect(RegistrationService.psgc10('035402001'), '0305402001');
    expect(RegistrationService.psgc10('0305402001'), '0305402001');
    expect(RegistrationService.psgc10(null), '');
  });

  test('Balucuc, Apalit has a pin under its server code', () {
    final pins = (jsonDecode(File('assets/data/region3_pins.json').readAsStringSync()) as Map)['pins'] as Map;
    expect(pins[RegistrationService.psgc10('035402001')], isNotNull);
  });
}
