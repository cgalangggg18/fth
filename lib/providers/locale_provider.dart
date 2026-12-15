import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocaleProvider with ChangeNotifier {
  static const String _languageKey = 'app_language';

  /// The languages the app has: English, Filipino and Kapampangan.
  static const List<String> supportedLanguageCodes = ['en', 'fil', 'pam'];

  Locale _locale;

  LocaleProvider({Locale locale = const Locale('en')}) : _locale = locale;

  /// Reads the saved language before the app starts, so the very first
  /// screen is already in that language (called from main()).
  static Future<LocaleProvider> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_languageKey);
      if (supportedLanguageCodes.contains(saved)) {
        return LocaleProvider(locale: Locale(saved!));
      }
    } catch (e) {
      debugPrint('Error loading language setting: $e');
    }
    return LocaleProvider();
  }

  Locale get locale => _locale;

  /// Changes the language everywhere right away and remembers it.
  void setLocale(Locale locale) {
    if (!supportedLanguageCodes.contains(locale.languageCode)) return;
    if (_locale.languageCode == locale.languageCode) return;
    _locale = locale;
    notifyListeners();
    _save(locale.languageCode);
  }

  Future<void> _save(String languageCode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_languageKey, languageCode);
    } catch (e) {
      debugPrint('Error saving language setting: $e');
    }
  }
}
