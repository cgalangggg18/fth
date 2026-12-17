import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Text size choices in Settings. "normal" is the "Default" option
/// (`default` is a reserved word in Dart).
enum FontSizeOption { small, normal, large, extraLarge }

extension FontSizeOptionInfo on FontSizeOption {
  /// Name shown in the Font Size picker.
  String get label {
    switch (this) {
      case FontSizeOption.small:
        return 'Small';
      case FontSizeOption.normal:
        return 'Default';
      case FontSizeOption.large:
        return 'Large';
      case FontSizeOption.extraLarge:
        return 'Extra large';
    }
  }

  /// How much bigger (or smaller) than the phone's own text size.
  double get scale {
    switch (this) {
      case FontSizeOption.small:
        return 0.9;
      case FontSizeOption.normal:
        return 1.0;
      case FontSizeOption.large:
        return 1.15;
      case FontSizeOption.extraLarge:
        return 1.3;
    }
  }
}

class SettingsProvider extends ChangeNotifier {
  static const String _fontSizeKey = 'app_font_size';
  static const String _oldFontSizeKey = 'user_font_size_option';

  /// Limits for the final text size (phone setting x app setting), so very
  /// large text does not break the layouts.
  static const double minTextScale = 0.8;
  static const double maxTextScale = 2.0;

  FontSizeOption _fontSizeOption;

  SettingsProvider({FontSizeOption fontSizeOption = FontSizeOption.normal})
      : _fontSizeOption = fontSizeOption;

  /// Reads the saved Font Size before the app starts, so the very first
  /// screen already uses it (called from main()).
  static Future<SettingsProvider> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_fontSizeKey);
      for (final option in FontSizeOption.values) {
        if (option.name == saved) return SettingsProvider(fontSizeOption: option);
      }
      // Older app versions saved the choice as a number under another key
      // (0 = 115%, 1 = 135%, 2 = 155%). Keep those users on big text.
      final oldIndex = prefs.getInt(_oldFontSizeKey);
      if (oldIndex != null) {
        return SettingsProvider(
          fontSizeOption: oldIndex == 0 ? FontSizeOption.large : FontSizeOption.extraLarge,
        );
      }
    } catch (e) {
      debugPrint('Error loading font size setting: $e');
    }
    return SettingsProvider();
  }

  FontSizeOption get fontSizeOption => _fontSizeOption;

  double get textScaleFactor => _fontSizeOption.scale;

  /// The phone's own text size multiplied by the app's Font Size choice,
  /// kept between [minTextScale] and [maxTextScale].
  TextScaler textScalerFor(TextScaler phoneScaler) {
    // How the phone scales normal 14 px body text (1.0 = no change).
    final phoneScale = phoneScaler.scale(14) / 14;
    final total = (phoneScale * textScaleFactor).clamp(minTextScale, maxTextScale);
    return TextScaler.linear(total);
  }

  /// Changes the text size everywhere right away and remembers it.
  Future<void> setFontSizeOption(FontSizeOption option) async {
    if (_fontSizeOption == option) return;
    _fontSizeOption = option;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_fontSizeKey, option.name);
    } catch (e) {
      debugPrint('Error saving font size setting: $e');
    }
  }
}
