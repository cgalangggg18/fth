import 'package:farmm/utils/capitalize_input.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('names and places: each word', () {
    expect(CapitalizeInput.toWords('juan dela cruz'), 'Juan Dela Cruz');
    expect(CapitalizeInput.toWords('ma.cristina santos-reyes'), 'Ma.Cristina Santos-Reyes');
    expect(CapitalizeInput.toWords('blk 70 lot 7, purok 4'), 'Blk 70 Lot 7, Purok 4');
    expect(CapitalizeInput.toWords('city of san fernando'), 'City of San Fernando');
    expect(CapitalizeInput.toWords('ñora McDonald'), 'Ñora McDonald');
    expect(CapitalizeInput.toWords("farmer's 25kg sack"), "Farmer's 25kg Sack");
  });

  test('notes and messages: each sentence', () {
    expect(CapitalizeInput.toSentences('salamat! kita tayo bukas? sige'), 'Salamat! Kita tayo bukas? Sige');
    expect(CapitalizeInput.toSentences('pack it well. thank you'), 'Pack it well. Thank you');
    expect(CapitalizeInput.toSentences('use sacks, e.g. big ones'), 'Use sacks, e.g. big ones');
    expect(CapitalizeInput.toSentences('one\ntwo'), 'One\nTwo');
    expect(CapitalizeInput.toSentences('https://fth.ph/a'), 'https://fth.ph/a');
  });

  test('plate numbers: every letter', () {
    expect(CapitalizeInput.toCapitals('abc 1234'), 'ABC 1234');
  });

  test('the cursor stays where it is', () {
    final value = CapitalizeInput.words.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(text: 'juan cruz', selection: TextSelection.collapsed(offset: 4)),
    );
    expect(value.text, 'Juan Cruz');
    expect(value.selection.baseOffset, 4);
  });
}
