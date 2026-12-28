import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:provider/provider.dart';
import '../localization/app_localizations.dart';
import '../providers/user_provider.dart';
import 'authentication_screen.dart';

class UserTypeSelectionScreen extends StatefulWidget {
  const UserTypeSelectionScreen({super.key});

  @override
  State<UserTypeSelectionScreen> createState() => _UserTypeSelectionScreenState();
}

class _UserTypeSelectionScreenState extends State<UserTypeSelectionScreen> {
  UserRole? _selectedRole;

  @override
  void initState() {
    super.initState();
    // Start with the role the app already knows (for example Bulk Buyer
    // after a buyer logs out), so coming Back from the login screen shows
    // it chosen, the same as in the normal flow.
    _selectedRole = Provider.of<UserProvider>(context, listen: false).selectedRole;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final userProvider = Provider.of<UserProvider>(context, listen: false);

    // The button takes the colour of the role that is ticked.
    final tone = RoleTone.of(_selectedRole);

    return Scaffold(
      backgroundColor: RoleTone.farmer.page,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
              child: Row(
                children: [
                  const BackButton(),
                  // (The fixed progress bar that was here is removed.)
                  const Spacer(),
                ],
              ),
            ),
            Expanded(
              // ListView: the title and the options scroll when the text
              // size is very large (on a short phone they don't fit).
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 20.0),
                children: [
                  const SizedBox(height: 8),
                  Text(
                    l10n.translate('how_use'),
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: EdgeInsets.zero,
                    child: Text(
                      l10n.translate('pick_role'),
                        style: const TextStyle(
                        fontSize: 16,
                        color: AppColors.grey,
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                  _buildRoleOption(
                    UserRole.farmer,
                    l10n.translate('farmer'),
                    l10n.translate('farmer_desc'),
                    Icons.agriculture,
                    RoleTone.farmer,
                  ),
                  const SizedBox(height: 16),
                  _buildRoleOption(
                    UserRole.logistics,
                    l10n.translate('logistics'),
                    l10n.translate('logistics_desc'),
                    Icons.local_shipping,
                    RoleTone.logistics,
                  ),
                  const SizedBox(height: 16),
                  _buildRoleOption(
                    UserRole.bulkBuyer,
                    l10n.translate('bulk_buyer'),
                    l10n.translate('bulk_buyer_desc'),
                    Icons.storefront,
                    RoleTone.buyer,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24.0, 8.0, 24.0, 32.0),
              child: ElevatedButton(
                onPressed: _selectedRole == null
                    ? null
                    : () {
                        userProvider.setRole(_selectedRole!);
                        // Named route: sign-up screens come back to this login screen.
                        Navigator.push(context, AuthenticationScreen.route());
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: tone.button,
                  foregroundColor: tone.onButton,
                  disabledBackgroundColor: AppColors.edge,
                  minimumSize: const Size(double.infinity, 56),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                child: Text(
                  l10n.translate('next'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoleOption(UserRole role, String title, String description, IconData icon, RoleTone tone) {
    bool isSelected = _selectedRole == role;
    return GestureDetector(
      onTap: () => setState(() => _selectedRole = role),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? tone.button : AppColors.surface,
            width: 2,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tone.mid,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(icon, color: tone.strong, size: 32),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textMuted,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (isSelected)
              Icon(Icons.check_circle, color: tone.button, size: 28)
            else
              Icon(Icons.circle_outlined, color: AppColors.edge, size: 28),
          ],
        ),
      ),
    );
  }


}
