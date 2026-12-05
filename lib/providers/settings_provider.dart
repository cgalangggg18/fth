import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum FontSizeOption { small, medium, large }

class SettingsProvider extends ChangeNotifier {
  static const String _fontSizeKey = 'user_font_size_option';

  FontSizeOption _fontSizeOption = FontSizeOption.medium;

  FontSizeOption get fontSizeOption => _fontSizeOption;

  double get textScaleFactor {
    switch (_fontSizeOption) {
      case FontSizeOption.small:
        return 0.85;
      case FontSizeOption.medium:
        return 1.0;
      case FontSizeOption.large:
        return 1.25;
    }
  }

  SettingsProvider() {
    _loadFontSize();
  }

  Future<void> _loadFontSize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedIndex = prefs.getInt(_fontSizeKey);
      if (savedIndex != null && savedIndex >= 0 && savedIndex < FontSizeOption.values.length) {
        _fontSizeOption = FontSizeOption.values[savedIndex];
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error loading font size setting: $e');
    }
  }

  Future<void> setFontSizeOption(FontSizeOption option) async {
    if (_fontSizeOption == option) return;
    _fontSizeOption = option;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_fontSizeKey, option.index);
    } catch (e) {
      debugPrint('Error saving font size setting: $e');
    }
  }
}
