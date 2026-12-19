import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../utils/password_validator.dart';

class PasswordStrengthIndicator extends StatelessWidget {
  final String password;

  /// Only "Change password" passes the account's name; the name rule is
  /// shown only then.
  final String? name;

  const PasswordStrengthIndicator({
    super.key,
    required this.password,
    this.name,
  });

  @override
  Widget build(BuildContext context) {
    if (password.isEmpty) return const SizedBox.shrink();

    final result = PasswordValidator.validate(password, name: name);
    final strength = result.strength;

    Color strengthColor;
    String strengthText;
    double progress;

    switch (strength) {
      case PasswordStrength.weak:
        strengthColor = Colors.red;
        strengthText = 'Weak';
        progress = 0.33;
        break;
      case PasswordStrength.medium:
        strengthColor = Colors.orange;
        strengthText = 'Medium';
        progress = 0.66;
        break;
      case PasswordStrength.strong:
        strengthColor = Colors.green;
        strengthText = 'Strong';
        progress = 1.0;
        break;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Flexible: the label wraps instead of overflowing with large text.
            Flexible(
              child: Text(
                'Password Strength:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.text),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              strengthText,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: strengthColor),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            backgroundColor: Colors.grey.shade200,
            valueColor: AlwaysStoppedAnimation<Color>(strengthColor),
            minHeight: 6,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.pale(Colors.grey.shade50),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildRuleItem('At least 8 characters', result.hasMinLength),
              _buildRuleItem('At least 1 uppercase letter (A-Z)', result.hasUppercase),
              _buildRuleItem('At least 1 lowercase letter (a-z)', result.hasLowercase),
              _buildRuleItem('At least 1 number (0-9)', result.hasNumber),
              _buildRuleItem('At least 1 special character (!@#\$%...)', result.hasSpecialChar),
              _buildRuleItem('No spaces', result.hasNoSpaces),
              if (name != null && name!.trim().isNotEmpty)
                _buildRuleItem('Does not contain your name', result.doesNotContainName),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRuleItem(String label, bool isMet) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: Row(
        children: [
          Icon(
            isMet ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 16,
            color: isMet ? Colors.green : Colors.grey.shade400,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isMet ? FontWeight.bold : FontWeight.normal,
                color: isMet ? Colors.green.shade800 : AppColors.ink(Colors.grey.shade600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
