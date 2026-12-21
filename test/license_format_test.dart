import 'package:farmm/widgets/signup_style.dart';
import 'package:flutter_test/flutter_test.dart';

String _type(String text) {
  final f = PhLicenseFormatter();
  var value = TextEditingValue.empty;
  for (final ch in text.split('')) {
    value = f.formatEditUpdate(value, TextEditingValue(text: value.text + ch));
  }
  return value.text;
}

void main() {
  test('typing a license number adds the dashes', () {
    expect(_type('n0123456789'), 'N01-23-456789');
    expect(_type('N01'), 'N01');
    expect(_type('N012'), 'N01-2');
  });

  test('extra digits, a digit first and letters after the first are refused', () {
    expect(_type('N0123456789999'), 'N01-23-456789');
    expect(_type('1234'), '');
    expect(_type('N01A'), 'N01');
    expect(PhLicenseFormatter.format('21433426340237495634987658'), isNull);
  });

  test('a pasted number is put in the LTO layout', () {
    expect(PhLicenseFormatter.format('n01 23 456789'), 'N01-23-456789');
    expect(PhLicenseFormatter.format('N01-23-456789'), 'N01-23-456789');
  });

  test('only a whole LTO number passes the check', () {
    expect(SignUpStyle.checkLicense('N01-23-456789'), isNull);
    expect(SignUpStyle.checkLicense('n01-23-456789'), isNull);
    expect(SignUpStyle.checkLicense('N01-23-4567'), SignUpStyle.licenseError);
    expect(SignUpStyle.checkLicense('21433426340237495634987658'), SignUpStyle.licenseError);
    expect(SignUpStyle.checkLicense(''), SignUpStyle.licenseError);
  });
}
