import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../localization/app_phrases.dart';
import '../providers/locale_provider.dart';
import '../theme/app_theme.dart';

/// The app's languages, by language code (each in its own name).
const Map<String, String> languageNames = {
  'en': 'English',
  'fil': 'Filipino',
  'pam': 'Kapampangan',
};

/// The name of the language in use, for the "Language" row of a Profile.
String currentLanguageName(BuildContext context) {
  final code = context.watch<LocaleProvider>().locale.languageCode;
  return languageNames[code] ?? code;
}

/// A small list of the app's languages, the same for every role; tapping
/// one changes the app right away.
Future<void> showLanguagePicker(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) {
        final provider = Provider.of<LocaleProvider>(sheetContext);
        final current = provider.locale.languageCode;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: 12),
                        child: TrText('Language', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: sheetContext.tr('Close'),
                      onPressed: () => Navigator.pop(sheetContext),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                for (final MapEntry(key: code, value: name) in languageNames.entries)
                  ListTile(
                    minTileHeight: 56,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    leading: Icon(
                      code == current ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                      color: code == current ? AppColors.strong : AppColors.grey,
                    ),
                    title: Text(
                      name,
                      style: TextStyle(fontSize: 15, fontWeight: code == current ? FontWeight.bold : FontWeight.normal),
                    ),
                    selected: code == current,
                    selectedColor: AppColors.strong,
                    onTap: () {
                      provider.setLocale(Locale(code));
                      Navigator.pop(sheetContext);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
