import 'package:farmm/localization/app_phrases.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String fil(String text) => translatePhrase(text, 'fil');
  String pam(String text) => translatePhrase(text, 'pam');

  test('English stays English', () {
    expect(translatePhrase('Dec 18, 2026', 'en'), 'Dec 18, 2026');
    expect(translatePhrase('3 orders', 'en'), '3 orders');
  });

  test('month and day names in dates', () {
    expect(fil('December 2026'), 'Disyembre 2026');
    expect(fil('Dec 18, 2026'), 'Dis 18, 2026');
    expect(fil('Fri, Dec 18'), 'Biy, Dis 18');
    expect(fil('Monday'), 'Lunes');
    expect(fil('May'), 'Mayo');
    expect(pam('December 2026'), 'Disiembre 2026');
    expect(pam('Sunday'), 'Domingu');
  });

  test('a word like "May" in a sentence without a number stays', () {
    expect(fil('May I help?'), 'May I help?');
  });

  test('counts', () {
    expect(fil('3 orders'), '3 order');
    expect(fil('1 crop'), '1 pananim');
    expect(fil('12 crops'), '12 pananim');
    expect(fil('2 deliveries'), '2 delivery');
    expect(fil('+ 4 more crops'), '+ 4 pang pananim');
    expect(fil('3 orders • 120 kg'), '3 order • 120 kg');
    expect(pam('5 expenses'), '5 gastus');
  });

  test('a date with a count', () {
    expect(fil('Dec 1–7 • 2 orders'), 'Dis 1–7 • 2 order');
  });

  test('phrases with their own translation are used as they are', () {
    expect(fil('All farms'), 'Lahat ng bukid');
  });
}
