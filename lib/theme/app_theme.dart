import 'package:flutter/material.dart';

import '../providers/user_provider.dart' show UserRole;

/// The app's theme. The app is light only: dark mode was tried and removed,
/// because farmers found dark screens harder to read. Role colours: green
/// Farmer, orange (#F57C00) Bulk Buyer, blue Logistics.
///
/// Everything a screen doesn't style itself (sheets, dialogs, menus, focused
/// fields, date pickers, buttons) comes from here, in the role's colour.
class AppTheme {
  AppTheme._();

  static const Color farmerGreen = Color(0xFF2E7D32);
  static const Color buyerOrange = Color(0xFFF57C00);
  static const Color logisticsBlue = Color(0xFF0277BD);

  /// Corner sizes used on every screen.
  static const double cardRadius = 16;
  static const double controlRadius = 12;
  static const double sheetRadius = 24;

  /// The white card of an order, delivery, trip or crop request, the same for
  /// every role. [selected] outlines a ticked card in the role's colour.
  static BoxDecoration cardBox({Color? selected}) => BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(cardRadius),
        border: Border.all(color: selected ?? Colors.grey.shade200, width: selected == null ? 1 : 2),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 6, offset: const Offset(0, 2))],
      );

  static final ThemeData _farmer = _build(farmerGreen);
  static final ThemeData _buyer = _build(buyerOrange);
  static final ThemeData _logistics = _build(logisticsBlue);

  /// The theme before a role is chosen: the farmer's green.
  static ThemeData get light => _farmer;

  static ThemeData forRole(UserRole? role) => switch (role) {
        UserRole.bulkBuyer => _buyer,
        UserRole.logistics => _logistics,
        UserRole.farmer || null => _farmer,
      };

  static ThemeData _build(Color main) {
    final control = RoundedRectangleBorder(borderRadius: BorderRadius.circular(controlRadius));
    final scheme = ColorScheme.fromSeed(seedColor: main).copyWith(
      primary: main,
      onPrimary: Colors.white,
      // Plain white and grey surfaces: without these, sheets, dialogs and
      // menus get a purple or role-coloured tint.
      surface: Colors.white,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: Colors.white,
      surfaceContainerHigh: Colors.white,
      surfaceContainerHighest: const Color(0xFFF1F3F4),
      onSurface: const Color(0xFF212121),
      onSurfaceVariant: const Color(0xFF616161),
      outline: const Color(0xFF9E9E9E),
      outlineVariant: const Color(0xFFE0E0E0),
    );
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.white,
      fontFamily: 'Roboto',
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(sheetRadius))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cardRadius)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(shape: control)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: control)),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: control)),
      // Filter buttons are pills, like the status and role tags.
      chipTheme: const ChipThemeData(shape: StadiumBorder()),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(controlRadius)),
      ),
    );
  }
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
