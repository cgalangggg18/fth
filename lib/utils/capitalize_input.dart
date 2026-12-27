import 'package:flutter/services.dart';

/// Capitalizes what a person types, pastes or autofills. A field's
/// `textCapitalization` only asks the keyboard to do it, and many keyboards
/// don't, so the text itself is changed here.
///
/// Never use it for usernames, passwords, emails or codes: those must stay
/// exactly as typed.
class CapitalizeInput extends TextInputFormatter {
  final String Function(String text) _change;

  CapitalizeInput._(this._change);

  /// Names, places and titles: "juan dela cruz" becomes "Juan Dela Cruz".
  static final TextInputFormatter words = CapitalizeInput._(toWords);

  /// Notes and messages: the first letter of each sentence.
  static final TextInputFormatter sentences = CapitalizeInput._(toSentences);

  /// Plate and batch numbers: every letter.
  static final TextInputFormatter capitals = CapitalizeInput._(toCapitals);

  static final RegExp _wordStart = RegExp(r'(^|[\s\-(/.&,–—])(\p{Ll})', unicode: true);

  // The start, a new line, or after ". ", "! " or "? ". A dot after one or two
  // letters is an abbreviation ("e.g. ", "kg. "), not the end of a sentence.
  static final RegExp _sentenceStart =
      RegExp(r'(^\s*|\n\s*|[!?]\s+|(?:\p{L}{3}|\p{N})\.\s+)(\p{Ll})', unicode: true);

  static final RegExp _link = RegExp(r'^\s*(https?:|www\.)', caseSensitive: false);

  /// "of" stays small inside a name, as in "City of San Fernando".
  static String toWords(String text) => _raise(text, _wordStart).replaceAll(' Of ', ' of ');

  static String toSentences(String text) => _link.hasMatch(text) ? text : _raise(text, _sentenceStart);

  static String toCapitals(String text) => text.split('').map(_upper).join();

  static String _raise(String text, RegExp start) =>
      text.replaceAllMapped(start, (m) => '${m[1]}${_upper(m[2]!)}');

  /// The capital of one letter; the length never changes, so the cursor
  /// stays where it is.
  static String _upper(String letter) {
    final up = letter.toUpperCase();
    return up.length == letter.length ? up : letter;
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = _change(newValue.text);
    return text == newValue.text ? newValue : newValue.copyWith(text: text);
  }
}
