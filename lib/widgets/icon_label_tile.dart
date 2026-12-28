import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';

class IconLabelTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color iconColor;
  final Color backgroundColor;
  final String? badgeText;

  const IconLabelTile({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.iconColor = const Color(0xFF2E7D32),
    this.backgroundColor = Colors.white,
    this.badgeText,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$label shortcut',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Column(
          children: [
            Badge(
              isLabelVisible: badgeText != null && badgeText!.isNotEmpty,
              label: Text(badgeText ?? ''),
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(color: backgroundColor, borderRadius: BorderRadius.circular(20)),
                child: Icon(icon, color: iconColor, size: 26),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.text),
              textAlign: TextAlign.center,
              // Two lines, so "Add Crop" wraps instead of becoming "Add…".
              maxLines: 2,
              softWrap: true,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
