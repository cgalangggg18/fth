enum PasswordStrength { weak, medium, strong }

class PasswordValidationResult {
  final bool hasMinLength;
  final bool hasUppercase;
  final bool hasLowercase;
  final bool hasNumber;
  final bool hasSpecialChar;
  final bool hasNoSpaces;
  final bool doesNotContainEmailOrName;

  PasswordValidationResult({
    required this.hasMinLength,
    required this.hasUppercase,
    required this.hasLowercase,
    required this.hasNumber,
    required this.hasSpecialChar,
    required this.hasNoSpaces,
    required this.doesNotContainEmailOrName,
  });

  bool get isValid =>
      hasMinLength &&
      hasUppercase &&
      hasLowercase &&
      hasNumber &&
      hasSpecialChar &&
      hasNoSpaces &&
      doesNotContainEmailOrName;

  int get metCriteriaCount {
    int count = 0;
    if (hasMinLength) count++;
    if (hasUppercase) count++;
    if (hasLowercase) count++;
    if (hasNumber) count++;
    if (hasSpecialChar) count++;
    if (hasNoSpaces) count++;
    if (doesNotContainEmailOrName) count++;
    return count;
  }

  PasswordStrength get strength {
    final count = metCriteriaCount;
    if (count <= 3) return PasswordStrength.weak;
    if (count <= 5) return PasswordStrength.medium;
    return PasswordStrength.strong;
  }
}

class PasswordValidator {
  // Sign-up (Farmer, Bulk Buyer, Logistics) does NOT pass `name`: passwords
  // that contain or resemble the applicant's name are allowed there. Only the
  // in-app "Change password" sheet passes it, because the server still checks
  // name similarity when an existing account changes its password.
  static PasswordValidationResult validate(
    String password, {
    String? email,
    String? name,
  }) {
    final bool hasMinLength = password.length >= 8;
    final bool hasUppercase = RegExp(r'[A-Z]').hasMatch(password);
    final bool hasLowercase = RegExp(r'[a-z]').hasMatch(password);
    final bool hasNumber = RegExp(r'[0-9]').hasMatch(password);
    final bool hasSpecialChar = RegExp(r'[!@#$%^&*(),.?":{}|<>_\-+=\[\]\\/;\x27~`]').hasMatch(password);
    final bool hasNoSpaces = !password.contains(' ');

    bool doesNotContainEmailOrName = true;
    final lowerPassword = password.toLowerCase();

    if (email != null && email.trim().isNotEmpty) {
      final emailParts = email.toLowerCase().split('@');
      final emailUser = emailParts.first.trim();
      if (emailUser.length >= 3 && lowerPassword.contains(emailUser)) {
        doesNotContainEmailOrName = false;
      }
    }

    if (name != null && name.trim().isNotEmpty) {
      final nameTokens = name.toLowerCase().split(RegExp(r'\s+'));
      for (final token in nameTokens) {
        if (token.length >= 3 && lowerPassword.contains(token)) {
          doesNotContainEmailOrName = false;
          break;
        }
      }
    }

    return PasswordValidationResult(
      hasMinLength: hasMinLength,
      hasUppercase: hasUppercase,
      hasLowercase: hasLowercase,
      hasNumber: hasNumber,
      hasSpecialChar: hasSpecialChar,
      hasNoSpaces: hasNoSpaces,
      doesNotContainEmailOrName: doesNotContainEmailOrName,
    );
  }

  static String? validatePasswordString(
    String? password, {
    String? email,
    String? name,
  }) {
    if (password == null || password.isEmpty) {
      return 'Please enter a password.';
    }

    final result = validate(password, email: email, name: name);
    if (!result.hasMinLength) return 'Password must be at least 8 characters long.';
    if (!result.hasUppercase) return 'Password must contain at least one uppercase letter (A-Z).';
    if (!result.hasLowercase) return 'Password must contain at least one lowercase letter (a-z).';
    if (!result.hasNumber) return 'Password must contain at least one number (0-9).';
    if (!result.hasSpecialChar) return 'Password must contain at least one special character.';
    if (!result.hasNoSpaces) return 'Password must not contain spaces.';
    if (!result.doesNotContainEmailOrName) {
      return (name != null && name.trim().isNotEmpty)
          ? 'Password must not contain your email or name.'
          : 'Password must not contain your email.';
    }

    return null;
  }
}
