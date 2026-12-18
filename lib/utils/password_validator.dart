enum PasswordStrength { weak, medium, strong }

class PasswordValidationResult {
  final bool hasMinLength;
  final bool hasUppercase;
  final bool hasLowercase;
  final bool hasNumber;
  final bool hasSpecialChar;
  final bool hasNoSpaces;
  final bool doesNotContainName;

  PasswordValidationResult({
    required this.hasMinLength,
    required this.hasUppercase,
    required this.hasLowercase,
    required this.hasNumber,
    required this.hasSpecialChar,
    required this.hasNoSpaces,
    required this.doesNotContainName,
  });

  bool get isValid =>
      hasMinLength &&
      hasUppercase &&
      hasLowercase &&
      hasNumber &&
      hasSpecialChar &&
      hasNoSpaces &&
      doesNotContainName;

  int get metCriteriaCount {
    int count = 0;
    if (hasMinLength) count++;
    if (hasUppercase) count++;
    if (hasLowercase) count++;
    if (hasNumber) count++;
    if (hasSpecialChar) count++;
    if (hasNoSpaces) count++;
    if (doesNotContainName) count++;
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
  // There is no email rule: the server doesn't compare a new account's
  // password with its email. Sign-up (Farmer, Bulk Buyer, Logistics) doesn't
  // pass `name` either. Only the in-app "Change password" sheet passes it,
  // because the server checks name similarity when an existing account
  // changes its password. Without a name the rule always passes.
  static PasswordValidationResult validate(
    String password, {
    String? name,
  }) {
    final bool hasMinLength = password.length >= 8;
    final bool hasUppercase = RegExp(r'[A-Z]').hasMatch(password);
    final bool hasLowercase = RegExp(r'[a-z]').hasMatch(password);
    final bool hasNumber = RegExp(r'[0-9]').hasMatch(password);
    final bool hasSpecialChar = RegExp(r'[!@#$%^&*(),.?":{}|<>_\-+=\[\]\\/;\x27~`]').hasMatch(password);
    final bool hasNoSpaces = !password.contains(' ');

    bool doesNotContainName = true;
    final lowerPassword = password.toLowerCase();

    if (name != null && name.trim().isNotEmpty) {
      final nameTokens = name.toLowerCase().split(RegExp(r'\s+'));
      for (final token in nameTokens) {
        if (token.length >= 3 && lowerPassword.contains(token)) {
          doesNotContainName = false;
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
      doesNotContainName: doesNotContainName,
    );
  }

  static String? validatePasswordString(
    String? password, {
    String? name,
  }) {
    if (password == null || password.isEmpty) {
      return 'Please enter a password.';
    }

    final result = validate(password, name: name);
    if (!result.hasMinLength) return 'Password must be at least 8 characters long.';
    if (!result.hasUppercase) return 'Password must contain at least one uppercase letter (A-Z).';
    if (!result.hasLowercase) return 'Password must contain at least one lowercase letter (a-z).';
    if (!result.hasNumber) return 'Password must contain at least one number (0-9).';
    if (!result.hasSpecialChar) return 'Password must contain at least one special character.';
    if (!result.hasNoSpaces) return 'Password must not contain spaces.';
    if (!result.doesNotContainName) return 'Password must not contain your name.';

    return null;
  }
}
