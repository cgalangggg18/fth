import 'package:flutter/material.dart';

/// The app's theme. The app is light only: dark mode was tried and removed,
/// because farmers found dark screens harder to read. Role colours: green
/// Farmer, orange (#F57C00) Bulk Buyer, blue Logistics.
class AppTheme {
  AppTheme._();

  static final ThemeData light = ThemeData(
    primarySwatch: Colors.green,
    scaffoldBackgroundColor: Colors.white,
    fontFamily: 'Roboto',
  );
}

/// The app's shared screen colours: cards, pages, pale tints and text.
/// Screens use these names instead of repeating the same colour values.
class AppColors {
  AppColors._();

  /// Cards, sheets, bars.
  static Color get surface => Colors.white;

  /// Page backgrounds.
  static Color get page => const Color(0xFFF8F9FA);

  /// A pale tint (cream, light green, grey 100…) as a background.
  static Color pale(Color light) => light;

  /// A text or icon colour, as given.
  static Color ink(Color c) => c;

  /// Main, secondary and faint text.
  static Color get text => Colors.black87;
  static Color get textMuted => Colors.black54;
  static Color get textFaint => Colors.black45;
}

/// The same colours for code that has a [BuildContext].
extension AppColorsOf on BuildContext {
  bool get isDark => false;
  Color get pageBackground => Colors.white;
  Color get surface => Colors.white;
  Color get surfaceHigh => const Color(0xFFF5F5F5);
  Color get textPrimary => Colors.black87;
  Color get textSecondary => Colors.black54;
  Color get borderColor => const Color(0xFFE0E0E0);
  Color tint(Color color, Color lightTint) => lightTint;
}
