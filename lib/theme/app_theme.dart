import 'package:flutter/material.dart';

import '../providers/user_provider.dart' show UserRole;

/// The colours of one role's screens: the header, buttons, page background,
/// text and pale tints. Every shared widget takes its colours from here, so
/// the three roles look the same except for the colour.
class RoleTone {
  /// The coloured header and what stands on it.
  final Color head, onHead, headSoft;

  /// Main buttons and what stands on them.
  final Color button, onButton;

  /// Page background, main text, secondary text.
  final Color page, ink, muted;

  /// Pale box, text and icons on it, a stronger pale tint (tags, bars).
  final Color soft, strong, mid;

  /// Thin lines between rows, and the edge of outlined buttons and boxes.
  final Color line, edge;

  const RoleTone({
    required this.head,
    required this.onHead,
    required this.headSoft,
    required this.button,
    required this.onButton,
    required this.page,
    required this.ink,
    required this.muted,
    required this.soft,
    required this.strong,
    required this.mid,
    required this.line,
    required this.edge,
  });

  static const RoleTone farmer = RoleTone(
    head: Color(0xFF1F5E24),
    onHead: Colors.white,
    headSoft: Color(0xFF35753A),
    button: Color(0xFF2E7D32),
    onButton: Colors.white,
    page: Color(0xFFF3F6F3),
    ink: Color(0xFF1C2A1E),
    muted: Color(0xFF586559),
    soft: Color(0xFFEAF4EA),
    strong: Color(0xFF1F5E24),
    mid: Color(0xFFD7EBD8),
    line: Color(0xFFE9EEE9),
    edge: Color(0xFFC2D0C3),
  );

  static const RoleTone buyer = RoleTone(
    head: Color(0xFFF57C00),
    // Dark on orange: white on #F57C00 is hard to read in sunlight.
    onHead: Color(0xFF2B1600),
    headSoft: Colors.white,
    button: Color(0xFFF57C00),
    onButton: Color(0xFF2B1600),
    page: Color(0xFFFFF5E6),
    ink: Color(0xFF2B1A0E),
    muted: Color(0xFF6B5645),
    soft: Color(0xFFFFF0DD),
    strong: Color(0xFF8A3400),
    mid: Color(0xFFFFDDB8),
    line: Color(0xFFF3E6D6),
    edge: Color(0xFFE3C9AC),
  );

  static const RoleTone logistics = RoleTone(
    head: Color(0xFF0277BD),
    onHead: Colors.white,
    headSoft: Color(0xFF2B8DC8),
    button: Color(0xFF0277BD),
    onButton: Colors.white,
    page: Color(0xFFEFF7FB),
    ink: Color(0xFF10242F),
    muted: Color(0xFF4C626E),
    soft: Color(0xFFE1F5FE),
    strong: Color(0xFF01579B),
    mid: Color(0xFFC9EAFB),
    line: Color(0xFFE2EDF3),
    edge: Color(0xFFBAD3E0),
  );

  /// The tones of the role on screen. [AppTheme.forRole] and the dashboards
  /// set it; before a role is chosen it is the farmer's.
  static RoleTone current = farmer;

  static RoleTone of(UserRole? role) => switch (role) {
        UserRole.bulkBuyer => buyer,
        UserRole.logistics => logistics,
        UserRole.farmer || null => farmer,
      };

  /// The tones that go with a role's accent colour (green, orange, blue).
  static RoleTone forAccent(Color accent) {
    if (accent.b > accent.r && accent.b > accent.g) return logistics;
    return accent.r > accent.g ? buyer : farmer;
  }
}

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
  static const double cardRadius = 20;
  static const double controlRadius = 14;
  static const double sheetRadius = 28;

  /// The white card of an order, delivery, trip or crop request, the same for
  /// every role. [selected] outlines a ticked card in the role's colour.
  static BoxDecoration cardBox({Color? selected}) => BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(cardRadius),
        border: Border.all(color: selected ?? AppColors.surface, width: 2),
      );

  static final ThemeData _farmer = _build(RoleTone.farmer);
  static final ThemeData _buyer = _build(RoleTone.buyer);
  static final ThemeData _logistics = _build(RoleTone.logistics);

  /// The theme before a role is chosen: the farmer's green.
  static ThemeData get light => _farmer;

  static ThemeData forRole(UserRole? role) {
    RoleTone.current = RoleTone.of(role);
    return switch (role) {
        UserRole.bulkBuyer => _buyer,
        UserRole.logistics => _logistics,
        UserRole.farmer || null => _farmer,
    };
  }

  static ThemeData _build(RoleTone tone) {
    final control = RoundedRectangleBorder(borderRadius: BorderRadius.circular(controlRadius));
    const buttonText = TextStyle(fontFamily: 'Roboto', fontSize: 15, fontWeight: FontWeight.bold);
    OutlineInputBorder box(Color color, [double width = 1.5]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(controlRadius), borderSide: BorderSide(color: color, width: width));
    final scheme = ColorScheme.fromSeed(seedColor: tone.button).copyWith(
      primary: tone.button,
      onPrimary: tone.onButton,
      // Plain white and grey surfaces: without these, sheets, dialogs and
      // menus get a purple or role-coloured tint.
      surface: Colors.white,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: Colors.white,
      surfaceContainerHigh: Colors.white,
      surfaceContainerHighest: tone.soft,
      onSurface: tone.ink,
      onSurfaceVariant: tone.muted,
      outline: tone.edge,
      outlineVariant: tone.line,
    );
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: tone.page,
      fontFamily: 'Roboto',
      dividerTheme: DividerThemeData(color: tone.line),
      appBarTheme: AppBarTheme(
        backgroundColor: tone.head,
        foregroundColor: tone.onHead,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      // The back arrow of every page: dark on a white circle.
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) => Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: tone.strong),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(sheetRadius))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(sheetRadius)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: tone.button,
          foregroundColor: tone.onButton,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(64, 48),
          textStyle: buttonText,
          shape: control,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(64, 48), textStyle: buttonText, shape: control),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tone.strong,
          side: BorderSide(color: tone.edge, width: 1.5),
          minimumSize: const Size(64, 48),
          textStyle: buttonText,
          shape: control,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: tone.strong, textStyle: buttonText, shape: control),
      ),
      // Filter buttons are pills, like the status and role tags.
      chipTheme: const ChipThemeData(shape: StadiumBorder()),
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: TextStyle(color: tone.muted.withValues(alpha: 0.75)),
        border: box(tone.edge),
        enabledBorder: box(tone.edge),
        focusedBorder: box(tone.button, 2),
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
  static Color get page => RoleTone.current.page;

  /// Thin lines between rows and around boxes.
  static Color get line => RoleTone.current.line;

  /// The edge of outlined buttons and text boxes.
  static Color get edge => RoleTone.current.edge;

  /// Pale role box, and the text and icons on it.
  static Color get soft => RoleTone.current.soft;
  static Color get strong => RoleTone.current.strong;

  /// A pale tint (cream, light green, grey 100…) as a background.
  static Color pale(Color light) => light;

  /// A text or icon colour, as given.
  static Color ink(Color c) => c;

  /// Main, secondary and faint text.
  static Color get text => RoleTone.current.ink;
  static Color get textMuted => RoleTone.current.muted;
  static Color get textFaint => RoleTone.current.muted;

  /// The secondary text colour for const styles, the same for every role.
  static const Color grey = Color(0xFF5F6B66);
}

/// The same colours for code that has a [BuildContext].
extension AppColorsOf on BuildContext {
  bool get isDark => false;
  Color get pageBackground => AppColors.page;
  Color get surface => Colors.white;
  Color get surfaceHigh => AppColors.soft;
  Color get textPrimary => AppColors.text;
  Color get textSecondary => AppColors.textMuted;
  Color get borderColor => AppColors.line;
  Color tint(Color color, Color lightTint) => lightTint;
}
