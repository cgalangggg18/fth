import 'package:flutter_test/flutter_test.dart';
import 'package:farmm/localization/app_phrases.dart';

void main() {
  test('fillPhrase puts the values into the placeholders', () {
    expect(fillPhrase('Save {count} expenses', {'count': 3}), 'Save 3 expenses');
    expect(fillPhrase('Block {name}?', {'name': 'Juan'}), 'Block Juan?');
    expect(fillPhrase('No value {x}', {'x': null}), 'No value ');
  });

  test('a sentence with values is translated, then filled in', () {
    final fil = fillPhrase(translatePhrase('Save {count} expenses', 'fil'), {'count': 2});
    expect(fil, 'I-save ang 2 gastos');
    final en = fillPhrase(translatePhrase('Save {count} expenses', 'en'), {'count': 2});
    expect(en, 'Save 2 expenses');
  });

  test('every translation keeps the same {placeholders} as the English', () {
    final placeholder = RegExp(r'\{\w+\}');
    Set<String> names(String text) => placeholder.allMatches(text).map((m) => m.group(0)!).toSet();
    appPhrases.forEach((language, phrases) {
      phrases.forEach((english, translated) {
        expect(names(translated), names(english), reason: '$language: "$english"');
      });
    });
  });
}
