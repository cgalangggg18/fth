import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../providers/user_provider.dart' show UserRole;

/// The AniHatid logo: the leaf-and-arrow icon, with the name under it when
/// [showName] is true ("Ani" in green, "Hatid" in orange) and the tagline
/// when [showTagline] is true.
///
/// [role] picks the icon's colours: farmer green (also when null), bulk
/// buyer orange or logistics blue. Changing it fades to the new colours.
class AniHatidLogo extends StatelessWidget {
  final double size;
  final bool showName;
  final bool showTagline;
  final UserRole? role;

  const AniHatidLogo({super.key, this.size = 96, this.showName = false, this.showTagline = false, this.role});

  static String assetFor(UserRole? role) => switch (role) {
        UserRole.bulkBuyer => 'assets/images/anihatid_icon_buyer.png',
        UserRole.logistics => 'assets/images/anihatid_icon_logistics.png',
        _ => 'assets/images/anihatid_icon.png',
      };

  static const Color green = Color(0xFF2E7D32);
  static const Color orange = Color(0xFFF57C00);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'AniHatid',
      image: true,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: Image.asset(
              assetFor(role),
              key: ValueKey(assetFor(role)),
              width: size,
              height: size,
              filterQuality: FilterQuality.medium,
            ),
          ),
          if (showName) ...[
            SizedBox(height: size * 0.12),
            Text.rich(
              const TextSpan(
                children: [
                  TextSpan(text: 'Ani', style: TextStyle(color: green)),
                  TextSpan(text: 'Hatid', style: TextStyle(color: orange)),
                ],
              ),
              style: TextStyle(fontSize: size * 0.34, fontWeight: FontWeight.w800, letterSpacing: -0.5),
            ),
          ],
          if (showTagline) ...[
            const SizedBox(height: 2),
            Text(
              'Mula bukid, hatid sa negosyo',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.grey.shade700), fontWeight: FontWeight.w500),
            ),
          ],
        ],
      ),
    );
  }
}
