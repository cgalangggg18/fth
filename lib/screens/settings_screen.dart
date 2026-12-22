import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/locale_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';
import 'buyer_dashboard/marketplace_widgets.dart' show BuyerColors;
import '../widgets/app_header.dart';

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
      appBar: pageAppBar(
          title: 'Settings & Accessibility',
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

            // --- SLIDER ---
            _buildFontSizeSlider(context, currentOption, settingsProvider.setFontSizeOption),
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

  /// One language choice.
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

  /// The Font Size as a line to slide, like a volume control: it stops at
  /// each size and the whole app changes as it moves. The small and big A
  /// also go one size down or up when tapped.
  Widget _buildFontSizeSlider(BuildContext context, FontSizeOption current, ValueChanged<FontSizeOption> onChanged) {
    const options = FontSizeOption.values;
    final index = current.index;
    String nameOf(FontSizeOption o) => '${o.label} (${(o.scale * 100).round()}%)';

    Widget letter(double size, String tooltip, int target) {
      final enabled = target >= 0 && target < options.length;
      return IconButton(
        tooltip: tooltip,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        onPressed: enabled ? () => onChanged(options[target]) : null,
        // The letters keep their size, so the line doesn't get shorter.
        icon: Text(
          'A',
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontSize: size, fontWeight: FontWeight.bold, color: enabled ? _dark : Colors.grey),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        children: [
          Text(
            nameOf(current),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _dark),
          ),
          Row(
            children: [
              letter(16, 'Smaller text', index - 1),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 6,
                    activeTrackColor: _primary,
                    inactiveTrackColor: _lightBg,
                    thumbColor: _dark,
                    overlayColor: _primary.withValues(alpha: 0.15),
                    activeTickMarkColor: Colors.white,
                    inactiveTickMarkColor: _primary,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 13),
                  ),
                  child: Slider(
                    value: index.toDouble(),
                    max: (options.length - 1).toDouble(),
                    divisions: options.length - 1,
                    semanticFormatterCallback: (v) => nameOf(options[v.round()]),
                    onChanged: (v) {
                      final picked = options[v.round()];
                      if (picked != current) onChanged(picked);
                    },
                  ),
                ),
              ),
              letter(28, 'Bigger text', index + 1),
            ],
          ),
        ],
      ),
    );
  }
}
