import 'dart:convert';

import 'package:farmm/services/phone_check.dart';
import 'package:farmm/services/registration_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _taken = 'This phone number is already used by another account.';

void main() {
  setUp(PhoneCheck.reset);

  test('a used number is found, and only the number is sent', () async {
    final sent = <http.Request>[];
    final client = MockClient((request) async {
      sent.add(request);
      return http.Response(jsonEncode({'phonenumber': [_taken], 'username': ['This field is required.']}), 400);
    });
    expect(await PhoneCheck.isUsed('Farmer', '09170000301', client: client), isTrue);
    expect(sent.single.url.path, '/api/farmers/register/');
    expect(jsonDecode(sent.single.body), {'phonenumber': '+639170000301'});
    expect(PhoneCheck.isKnownUsed('09170000301'), isTrue);
    expect(PhoneCheck.isKnownUsed('09170000302'), isFalse);
    // Remembered: the server is not asked twice about the same number.
    expect(await PhoneCheck.isUsed('Farmer', '09170000301', client: client), isTrue);
    expect(sent, hasLength(1));
  });

  test('a new number is free', () async {
    final client = MockClient((_) async => http.Response(jsonEncode({'username': ['This field is required.']}), 400));
    expect(await PhoneCheck.isUsed('Bulk_Buyer', '09185550199', client: client), isFalse);
  });

  test('when it cannot be checked, the answer is unknown', () async {
    for (final status in [429, 500, 404]) {
      final client = MockClient((_) async => http.Response('{}', status));
      expect(await PhoneCheck.isUsed('Mover_Manager', '09185550199', client: client), isNull, reason: '$status');
    }
    final offline = MockClient((_) async => throw http.ClientException('offline'));
    expect(await PhoneCheck.isUsed('Farmer', '09185550199', client: offline), isNull);
    expect(PhoneCheck.isKnownUsed('09185550199'), isFalse);
  });

  test('the refusal at the end of a sign-up is recognised', () {
    expect(RegistrationService.isPhoneTaken('PHONENUMBER: $_taken'), isTrue);
    expect(RegistrationService.isPhoneTaken('USERNAME: This username is already in use.'), isFalse);
    expect(RegistrationService.isPhoneTaken(null), isFalse);
  });
}
