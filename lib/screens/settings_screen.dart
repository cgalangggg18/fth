import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/locale_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';
import 'buyer_dashboard/marketplace_widgets.dart' show BuyerColors;

/// Settings & Accessibility: the Font Size picker with a live preview.
/// Opened from the farmer, bulk buyer and logistics Profile tabs.
class SettingsScreen extends StatelessWidget {
  /// Uses the buyer orange/cream colours instead of the farmer green.
  final bool forBuyer;

  /// Uses the logistics blue instead of the farmer green.
  final bool forLogistics;

  const SettingsScreen({super.key, this.forBuyer = false, this.forLogistics = false});

  // Farmer colours (same as the farmer dashboard).
  static const Color _primaryGreen = Color(0xFF4CAF50);
  static const Color _darkGreen = Color(0xFF2E7D32);
  static const Color _lightGreenBg = Color(0xFFE8F5E9);

  // Logistics blue (same as the logistics dashboard).
  static const Color _logisticsBlue = Color(0xFF03A9F4);
  static const Color _logisticsDark = Color(0xFF0277BD);
  static const Color _logisticsLight = Color(0xFFE1F5FE);

  Color get _primary => forLogistics ? _logisticsBlue : (forBuyer ? BuyerColors.orange : _primaryGreen);
  Color get _dark => forLogistics ? _logisticsDark : (forBuyer ? BuyerColors.orange : _darkGreen);
  Color get _lightBg => forLogistics ? _logisticsLight : (forBuyer ? BuyerColors.cream : _lightGreenBg);

  /// Language code -> the language's own name (shown the same in every language).
  static const Map<String, String> _languages = {
    'en': 'English',
    'fil': 'Filipino',
    'pam': 'Kapampangan',
  };

  @override
  Widget build(BuildContext context) {
    final settingsProvider = Provider.of<SettingsProvider>(context);
    final currentOption = settingsProvider.fontSizeOption;
    final localeProvider = Provider.of<LocaleProvider>(context);
    final currentLanguage = localeProvider.locale.languageCode;
    // Final size on this phone (phone text size x Font Size), e.g. 115%.
    final percent = (MediaQuery.textScalerOf(context).scale(100)).round();
    // Dark green, orange or blue titles are hard to read on a dark page:
    // the brighter shade is used there.
    final titleColor = context.isDark ? _primary : _dark;
    final lightBg = context.tint(_primary, _lightBg);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings & Accessibility',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
        backgroundColor: context.surface,
        foregroundColor: context.textPrimary,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, size: 22),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // --- LANGUAGE ---
            Text(
              'LANGUAGE',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: titleColor,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Choose the language of the app. It changes right away and is remembered the next time you open the app.',
              style: TextStyle(fontSize: 14, color: context.textPrimary, height: 1.4),
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: context.borderColor),
              ),
              child: Column(
                children: [
                  for (final language in _languages.entries) ...[
                    if (language.key != _languages.keys.first) const Divider(height: 1),
                    _buildRadioTile(
                      context,
                      label: language.value,
                      isSelected: language.key == currentLanguage,
                      onSelect: () => localeProvider.setLocale(Locale(language.key)),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),

            // --- FONT SIZE ---
            Text(
              'FONT SIZE',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: titleColor,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Choose the text size that is easiest for you to read. It changes every screen right away '
              'and also follows the text size set on your phone.',
              style: TextStyle(fontSize: 14, color: context.textPrimary, height: 1.4),
            ),
            const SizedBox(height: 20),

            // --- RADIO SELECTION LIST ---
            Container(
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: context.borderColor),
              ),
              child: Column(
                children: [
                  for (final option in FontSizeOption.values) ...[
                    if (option != FontSizeOption.values.first) const Divider(height: 1),
                    _buildOptionTile(
                      context,
                      option: option,
                      currentOption: currentOption,
                      onSelect: () => settingsProvider.setFontSizeOption(option),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),

            // --- LIVE PREVIEW SECTION ---
            Text(
              'LIVE PREVIEW',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: titleColor,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Text size now: $percent%',
              style: TextStyle(fontSize: 12, color: context.textSecondary),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _primary, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: _primary.withValues(alpha: 0.12),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: lightBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(forLogistics ? Icons.local_shipping : Icons.eco, color: titleColor, size: 28),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              forLogistics ? 'Sample Trip #12 - Isuzu Elf' : 'Sample Crop - Yellow Corn',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: context.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              forLogistics ? '3 drop-offs • 2,500 kg of 3,000 kg' : '5,000 kg available @ ₱24.50 / kg',
                              style: TextStyle(fontSize: 14, color: context.textSecondary, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: lightBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    // Wrap lets the amount move to the next line when text is big.
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        Text(
                          forLogistics ? 'Load:' : (forBuyer ? 'Order total:' : 'Estimated Net Profit:'),
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: context.textPrimary),
                        ),
                        Text(
                          forLogistics ? '83% full' : '₱61,250.00',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: titleColor),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One language choice, styled like the Font Size choices below it.
  Widget _buildRadioTile(
    BuildContext context, {
    required String label,
    required bool isSelected,
    required VoidCallback onSelect,
    IconData? icon,
  }) {
    final selectedColor = context.isDark ? _primary : _dark;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: isSelected,
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
            child: Row(
              children: [
                Icon(
                  isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: isSelected ? _primary : Colors.grey,
                  size: 24,
                ),
                const SizedBox(width: 14),
                if (icon != null) ...[
                  Icon(icon, size: 22, color: isSelected ? selectedColor : context.textSecondary),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: isSelected ? selectedColor : context.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOptionTile(
    BuildContext context, {
    required FontSizeOption option,
    required FontSizeOption currentOption,
    required VoidCallback onSelect,
  }) {
    final isSelected = option == currentOption;
    final percent = (option.scale * 100).round();
    final selectedColor = context.isDark ? _primary : _dark;
    return InkWell(
      onTap: onSelect,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: isSelected ? _primary : Colors.grey,
              size: 24,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                '${option.label} ($percent%)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: isSelected ? selectedColor : context.textPrimary,
                ),
              ),
            ),
            // "Aa" drawn at this option's size, so the choices are easy to compare.
            Text(
              'Aa',
              style: TextStyle(
                fontSize: 18 * option.scale,
                fontWeight: FontWeight.bold,
                color: isSelected ? selectedColor : context.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
