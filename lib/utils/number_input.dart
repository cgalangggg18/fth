import 'package:flutter/services.dart';

/// Shared rules for number text fields (farm size, prices, expense amounts),
/// so every screen accepts and checks numbers the same way.
///
/// Example:
/// ```dart
/// TextFormField(
///   keyboardType: DecimalInput.keyboard,
///   inputFormatters: [DecimalInput.formatter(decimals: 2)],
///   validator: DecimalInput.validator(fieldName: 'Price', max: 1000000),
/// )
/// ```
class DecimalInput {
  DecimalInput._();

  /// Number keyboard that also shows a dot key.
  static const TextInputType keyboard =
      TextInputType.numberWithOptions(decimal: true);

  /// Lets the user type only digits and at most ONE dot, with at most
  /// [decimals] digits after the dot. Anything else (letters, minus sign,
  /// commas, spaces, a second dot) is rejected and the old text is kept.
  /// [maxIntegerDigits] optionally limits the digits before the dot.
  static TextInputFormatter formatter({int decimals = 2, int? maxIntegerDigits}) {
    // e.g. decimals 2: ^\d*(\.\d{0,2})?$  ("12", "12.", "12.34", ".5")
    final whole = maxIntegerDigits == null ? r'\d*' : '\\d{0,$maxIntegerDigits}';
    final fraction = decimals <= 0 ? '' : '(\\.\\d{0,$decimals})?';
    final allowed = RegExp('^$whole$fraction\$');
    return TextInputFormatter.withFunction((oldValue, newValue) {
      return allowed.hasMatch(newValue.text) ? newValue : oldValue;
    });
  }

  /// Reads the typed text as a number. Returns null for empty text, a lone
  /// ".", or anything that is not a normal finite number.
  static double? parse(String? text) {
    final value = (text ?? '').trim();
    if (value.isEmpty || value == '.') return null;
    final number = double.tryParse(value);
    if (number == null || !number.isFinite) return null;
    return number;
  }

  /// Tidies typed text before saving or sending it: "1." becomes "1" and
  /// ".5" becomes "0.5".
  static String tidy(String text) {
    var value = text.trim();
    if (value.endsWith('.')) value = value.substring(0, value.length - 1);
    if (value.startsWith('.')) value = '0$value';
    return value;
  }

  /// Checks [text] and returns an error message, or null when it is fine.
  /// Use this directly when a screen does not use a Form.
  static String? check(
    String? text, {
    String fieldName = 'Value',
    bool required = true,
    bool allowZero = false,
    double? min,
    double? max,
    String unit = '',
  }) {
    final value = (text ?? '').trim();
    if (value.isEmpty) return required ? 'Please enter the ${fieldName.toLowerCase()}.' : null;

    final number = parse(value);
    if (number == null) return '$fieldName must be a number, e.g. 2.5.';
    if (number < 0) return '$fieldName cannot be negative.';
    if (number == 0 && !allowZero) return '$fieldName must be greater than 0.';
    if (min != null && number < min) return '$fieldName must be at least ${_plain(min)}$unit.';
    if (max != null && number > max) return '$fieldName must not be more than ${_plain(max)}$unit.';
    return null;
  }

  /// Same rules as [check], ready to pass to TextFormField.validator.
  static String? Function(String?) validator({
    String fieldName = 'Value',
    bool required = true,
    bool allowZero = false,
    double? min,
    double? max,
    String unit = '',
  }) {
    return (text) => check(
          text,
          fieldName: fieldName,
          required: required,
          allowZero: allowZero,
          min: min,
          max: max,
          unit: unit,
        );
  }

  /// Shows 1000 as "1000" and 0.1 as "0.1" (no trailing ".0").
  static String _plain(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString();
}

/// Farm size rules, matching the backend: hectares are stored with
/// 2 decimals, and sign-up / new farms must be 0.1 to 1000 hectares.
class FarmSizeInput {
  FarmSizeInput._();

  static const int decimals = 2;
  static const double minHectares = 0.1;
  static const double maxHectares = 1000;

  static final TextInputFormatter formatter = DecimalInput.formatter(decimals: decimals);

  /// Error message for a farm size, or null when it is valid.
  static String? check(String? text, {String fieldName = 'Farm size'}) {
    return DecimalInput.check(
      text,
      fieldName: fieldName,
      min: minHectares,
      max: maxHectares,
      unit: ' hectares',
    );
  }
}
