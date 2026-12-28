import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../widgets/farm_scenery.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:provider/provider.dart';
import '../localization/app_localizations.dart';
import '../providers/locale_provider.dart';
import '../services/auth_service.dart';
import 'user_type_selection_screen.dart';

class LanguageSelectionScreen extends StatefulWidget {
  const LanguageSelectionScreen({super.key});

  @override
  State<LanguageSelectionScreen> createState() => _LanguageSelectionScreenState();
}

class _LanguageSelectionScreenState extends State<LanguageSelectionScreen> {
  String _selectedLang = 'en';

  @override
  void initState() {
    super.initState();
    // The free server sleeps when idle. Waking it now gives it a head start
    // while the user picks a language and a role.
    AuthService.warmUpServer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() {
        _selectedLang = Provider.of<LocaleProvider>(context, listen: false).locale.languageCode;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final localeProvider = Provider.of<LocaleProvider>(context, listen: false);

    const tone = RoleTone.farmer;
    return Scaffold(
      backgroundColor: tone.page,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
          child: Column(
            children: [
              // The green top with the farm; the back button only when there
              // is a screen to go back to.
              Container(
                height: 236 + MediaQuery.paddingOf(context).top,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: tone.head,
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
                ),
                child: Stack(
                  children: [
                    const Positioned(left: 0, right: 0, bottom: 0, height: 190, child: FarmScenery()),
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 26, 20, 0),
                      child: const Align(
                        alignment: Alignment.topLeft,
                        child: Text(
                          'FTH',
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, letterSpacing: 1, color: Colors.white, height: 1),
                        ),
                      ),
                    ),
                    if (Navigator.canPop(context))
                      Positioned(top: MediaQuery.paddingOf(context).top + 8, right: 8, child: const BackButton()),
                  ],
                ),
              ),
              Expanded(
                // ListView: the welcome text and the options scroll when the
                // text size is very large (on a short phone they don't fit).
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  children: [
                    const SizedBox(height: 24),
                    Text(
                      l10n.translate('welcome'),
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: tone.ink),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.translate('choose_language'),
                      style: TextStyle(fontSize: 16, color: tone.muted, height: 1.4),
                    ),
                    const SizedBox(height: 22),
                    _buildLanguageOption(
                      context,
                      'fil',
                      l10n.translate('filipino'),
                      Icons.wb_sunny_outlined,
                      const Color(0xFFFFCCBC),
                    ),
                    const SizedBox(height: 12),
                    _buildLanguageOption(
                      context,
                      'en',
                      l10n.translate('english'),
                      Icons.cloud_outlined,
                      const Color(0xFFBBDEFB),
                    ),
                    const SizedBox(height: 12),
                    _buildLanguageOption(
                      context,
                      'pam',
                      l10n.translate('kapampangan'),
                      Icons.eco_outlined,
                      const Color(0xFFC8E6C9),
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: ElevatedButton(
                  onPressed: () {
                    localeProvider.setLocale(Locale(_selectedLang));
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const UserTypeSelectionScreen()),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2E7D32),
                    minimumSize: const Size(double.infinity, 56),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(
                    l10n.translate('continue'),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
      ),
    );
  }

  Widget _buildLanguageOption(BuildContext context, String code, String title, IconData icon, Color iconBg) {
    bool isSelected = _selectedLang == code;
    return GestureDetector(
      onTap: () => setState(() => _selectedLang = code),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? const Color(0xFF2E7D32) : AppColors.surface,
            width: 2,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: AppColors.text),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text),
              ),
            ),
            if (isSelected)
              const Icon(Icons.check_circle, color: Color(0xFF2E7D32))
            else
              const Icon(Icons.circle_outlined, color: AppColors.grey),
          ],
        ),
      ),
    );
  }
}
