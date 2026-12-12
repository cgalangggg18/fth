import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/settings_provider.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const Color _primaryGreen = Color(0xFF4CAF50);
  static const Color _darkGreen = Color(0xFF2E7D32);
  static const Color _lightGreenBg = Color(0xFFE8F5E9);

  @override
  Widget build(BuildContext context) {
    final settingsProvider = Provider.of<SettingsProvider>(context);
    final currentOption = settingsProvider.fontSizeOption;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings & Accessibility',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, size: 22),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'FONT SIZE & SENIOR ACCESSIBILITY',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: _darkGreen,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Choose your preferred font size for easy reading. Extra Large text sizes are specially designed for senior farmers and buyers.',
              style: TextStyle(fontSize: 14, color: Colors.black87, height: 1.4),
            ),
            const SizedBox(height: 20),

            // --- RADIO SELECTION LIST ---
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Column(
                children: [
                  _buildOptionTile(
                    title: 'Standard Medium (115%)',
                    subtitle: 'Normal clear font size',
                    option: FontSizeOption.medium,
                    currentOption: currentOption,
                    onSelect: () => settingsProvider.setFontSizeOption(FontSizeOption.medium),
                  ),
                  const Divider(height: 1),
                  _buildOptionTile(
                    title: 'Large - Senior Recommended (135%)',
                    subtitle: 'Bigger text size for easy reading without glasses',
                    option: FontSizeOption.large,
                    currentOption: currentOption,
                    onSelect: () => settingsProvider.setFontSizeOption(FontSizeOption.large),
                  ),
                  const Divider(height: 1),
                  _buildOptionTile(
                    title: 'Extra Large - Senior Comfort (155%)',
                    subtitle: 'Maximum readability and high contrast text',
                    option: FontSizeOption.seniorExtraLarge,
                    currentOption: currentOption,
                    onSelect: () => settingsProvider.setFontSizeOption(FontSizeOption.seniorExtraLarge),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // --- LIVE PREVIEW SECTION ---
            const Text(
              'LIVE PREVIEW',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: _darkGreen,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _primaryGreen, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: _primaryGreen.withValues(alpha: 0.12),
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
                          color: _lightGreenBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.eco, color: _darkGreen, size: 28),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Sample Crop - Yellow Corn',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '5,000 kg available @ ₱24.50 / kg',
                              style: TextStyle(fontSize: 14, color: Colors.grey.shade800, fontWeight: FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _lightGreenBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: const [
                        Text('Estimated Net Profit:', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                        Text('₱61,250.00', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _darkGreen)),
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

  Widget _buildOptionTile({
    required String title,
    required String subtitle,
    required FontSizeOption option,
    required FontSizeOption currentOption,
    required VoidCallback onSelect,
  }) {
    final isSelected = option == currentOption;
    return InkWell(
      onTap: onSelect,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: isSelected ? _primaryGreen : Colors.grey,
              size: 24,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: isSelected ? _darkGreen : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
