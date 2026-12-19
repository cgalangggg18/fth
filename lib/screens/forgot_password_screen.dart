import 'dart:async';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../localization/app_localizations.dart';
import '../services/auth_service.dart';
import '../services/registration_service.dart';
import '../utils/password_validator.dart';
import '../widgets/password_strength_indicator.dart';
import '../widgets/sign_up_back_guard.dart';
import 'farmer_signup/request_code_button.dart';

/// The three parts of "Forgot password" for farmers.
enum _Step {
  /// Ask the AniHatid team to mail a recovery code.
  request,

  /// Type the mobile number and the mailed code.
  code,

  /// Choose the new password.
  password,
}

/// "Forgot password?" for farmers.
///
/// 1. The farmer asks for a recovery code (mobile number + name). The FTH
///    team reviews the request and mails the code.
/// 2. With the letter in hand, the farmer types the mobile number and code.
/// 3. The farmer chooses a new password and goes back to the login screen.
///
/// The screen closes with `true` when the password was changed.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  // Farmer theme colours (the same greens as the rest of the farmer screens).
  static const Color primaryGreen = Color(0xFF4CAF50);
  static const Color darkGreen = Color(0xFF2E7D32);
  static const Color lightGreen = Color(0xFFE8F5E9);

  final AuthService _authService = AuthService();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();

  _Step _step = _Step.request;
  bool _busy = false;
  bool _obscurePassword = true;
  String? _error;

  /// True between a correct code and the saved password: a recovery session
  /// is open and must be closed if the farmer leaves without finishing.
  bool _sessionOpen = false;

  @override
  void dispose() {
    if (_sessionOpen) unawaited(_authService.logout());
    _phoneController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _goTo(_Step step) {
    setState(() {
      _step = step;
      _error = null;
    });
  }

  bool _phoneIsValid() {
    if (RegistrationService.isPhMobileNumber(_phoneController.text)) return true;
    setState(() => _error = context.loc('verify_phone_error'));
    return false;
  }

  /// Step 1: ask for a recovery code.
  Future<void> _requestCode() async {
    FocusScope.of(context).unfocus();
    if (!_phoneIsValid()) return;
    if (_firstNameController.text.trim().isEmpty || _lastNameController.text.trim().isEmpty) {
      setState(() => _error = context.loc('name_required'));
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await _authService.requestFarmerCode(
      phoneNumber: _phoneController.text,
      firstName: _firstNameController.text,
      lastName: _lastNameController.text,
      purpose: 'recovery',
    );
    if (!mounted) return;
    setState(() => _busy = false);

    if (!result.success) {
      setState(() => _error = authFailureText(context, result.failure, result.message));
      return;
    }

    // The server never says whether it found the account, so the message
    // doesn't promise a letter.
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(context.loc('fp_request_sent_title')),
        content: Text(context.loc('fp_request_sent')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            style: TextButton.styleFrom(foregroundColor: darkGreen, minimumSize: const Size(64, 48)),
            child: Text(context.loc('ok_button')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    Navigator.pop(context); // back to the login screen
  }

  /// Step 2: the mobile number and the mailed code open a recovery session.
  Future<void> _checkCode() async {
    FocusScope.of(context).unfocus();
    if (!_phoneIsValid()) return;
    final code = _codeController.text.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
    if (code.length < 8) {
      setState(() => _error = context.loc('fp_code_error'));
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await _authService.recoverFarmerAccount(
      phoneNumber: _phoneController.text,
      code: code,
    );
    if (!mounted) {
      // The farmer left while the code was being checked: keep no session.
      if (result.success) unawaited(_authService.logout());
      return;
    }
    setState(() => _busy = false);

    if (result.success) {
      _sessionOpen = true;
      _goTo(_Step.password);
    } else {
      setState(() {
        _error = result.failure == AuthFailure.rejected
            ? context.loc('fp_code_invalid')
            : authFailureText(context, result.failure, result.message);
      });
    }
  }

  /// Step 3: save the new password, close the recovery session and return
  /// to the login screen.
  Future<void> _savePassword() async {
    FocusScope.of(context).unfocus();
    final password = _passwordController.text;
    final problem = PasswordValidator.validatePasswordString(password);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    if (password != _confirmController.text) {
      setState(() => _error = context.loc('fp_password_mismatch'));
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await _authService.setNewFarmerPassword(password);
    if (!mounted) return;
    setState(() => _busy = false);

    if (result.success) {
      _sessionOpen = false;
      unawaited(_authService.logout());
      Navigator.pop(context, true);
    } else if (result.failure == AuthFailure.forbidden) {
      // The recovery session ended: the code must be entered again.
      _sessionOpen = false;
      setState(() {
        _step = _Step.code;
        _error = context.loc('fp_session_ended');
      });
    } else {
      setState(() => _error = authFailureText(context, result.failure, result.message));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SignUpBackGuard(
      // Back on the code step returns to the first step instead of leaving.
      onBack: () {
        if (_step != _Step.code) return false;
        _goTo(_Step.request);
        return true;
      },
      // Leaving after the code was accepted throws the recovery away.
      hasUnsavedInput: () => _step == _Step.password,
      color: darkGreen,
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          elevation: 0,
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            icon: const Icon(Icons.arrow_back_ios, color: Colors.grey),
            onPressed: () => Navigator.maybePop(context),
          ),
          title: Text(
            context.loc('fp_title'),
            style: const TextStyle(color: primaryGreen, fontSize: 14, fontWeight: FontWeight.bold),
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._buildStep(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildStep() {
    switch (_step) {
      case _Step.request:
        return [
          _heading(context.loc('fp_request_heading'), context.loc('fp_request_body')),
          const SizedBox(height: 24),
          SignUpPhoneField(
            controller: _phoneController,
            color: primaryGreen,
            onChanged: (_) => _clearError(),
          ),
          const SizedBox(height: 16),
          _textField(
            label: context.loc('first_name'),
            controller: _firstNameController,
            capitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.givenName],
          ),
          const SizedBox(height: 16),
          _textField(
            label: context.loc('last_name'),
            controller: _lastNameController,
            capitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.familyName],
            action: TextInputAction.done,
          ),
          const SizedBox(height: 24),
          _errorBox(),
          _mainButton(context.loc('fp_request_button'), _requestCode),
          const SizedBox(height: 8),
          _linkButton(context.loc('fp_have_code'), () => _goTo(_Step.code)),
        ];
      case _Step.code:
        return [
          _heading(context.loc('fp_code_heading'), context.loc('fp_code_body')),
          const SizedBox(height: 24),
          SignUpPhoneField(
            controller: _phoneController,
            color: primaryGreen,
            onChanged: (_) => _clearError(),
          ),
          const SizedBox(height: 16),
          _textField(
            label: context.loc('fp_code_label'),
            controller: _codeController,
            capitalization: TextCapitalization.characters,
            action: TextInputAction.done,
            maxLength: 8,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, letterSpacing: 4),
            onSubmitted: _checkCode,
          ),
          const SizedBox(height: 24),
          _errorBox(),
          _mainButton(context.loc('continue'), _checkCode),
          const SizedBox(height: 8),
          _linkButton(context.loc('fp_no_code_yet'), () => _goTo(_Step.request)),
        ];
      case _Step.password:
        return [
          _heading(context.loc('fp_password_heading'), context.loc('fp_password_body')),
          const SizedBox(height: 24),
          _textField(
            label: context.loc('fp_new_password'),
            controller: _passwordController,
            obscure: _obscurePassword,
            autofillHints: const [AutofillHints.newPassword],
            suffix: _eyeButton(),
            onChanged: (_) => setState(() => _error = null),
          ),
          PasswordStrengthIndicator(password: _passwordController.text),
          const SizedBox(height: 16),
          _textField(
            label: context.loc('fp_confirm_password'),
            controller: _confirmController,
            obscure: _obscurePassword,
            autofillHints: const [AutofillHints.newPassword],
            action: TextInputAction.done,
            onSubmitted: _savePassword,
          ),
          const SizedBox(height: 24),
          _errorBox(),
          _mainButton(context.loc('fp_save_password'), _savePassword),
        ];
    }
  }

  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }

  /// The light green box at the top of every step.
  Widget _heading(String title, String body) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: lightGreen,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(color: darkGreen, fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(body, style: TextStyle(color: AppColors.text, fontSize: 14, height: 1.4)),
        ],
      ),
    );
  }

  Widget _textField({
    required String label,
    required TextEditingController controller,
    bool obscure = false,
    TextCapitalization capitalization = TextCapitalization.none,
    TextInputAction action = TextInputAction.next,
    Iterable<String>? autofillHints,
    Widget? suffix,
    int? maxLength,
    TextStyle? style,
    ValueChanged<String>? onChanged,
    VoidCallback? onSubmitted,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.text),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          obscureText: obscure,
          textCapitalization: capitalization,
          textInputAction: action,
          autofillHints: autofillHints,
          maxLength: maxLength,
          style: style,
          inputFormatters: maxLength == null
              ? null
              : [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]'))],
          onChanged: onChanged ?? (_) => _clearError(),
          onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
          decoration: InputDecoration(
            counterText: '',
            suffixIcon: suffix,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: primaryGreen, width: 2),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
        ),
      ],
    );
  }

  Widget _eyeButton() {
    return IconButton(
      tooltip: context.loc(_obscurePassword ? 'show_password' : 'hide_password'),
      icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
    );
  }

  Widget _errorBox() {
    final error = _error;
    if (error == null || error.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: AppColors.pale(Colors.red.shade50),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.redAccent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              error,
              style: const TextStyle(fontSize: 13, color: Colors.red, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mainButton(String label, VoidCallback onPressed) {
    return ElevatedButton(
      onPressed: _busy ? null : onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: primaryGreen,
        minimumSize: const Size(double.infinity, 56),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: _busy
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
            )
          : Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
            ),
    );
  }

  Widget _linkButton(String label, VoidCallback onPressed) {
    return TextButton(
      onPressed: _busy ? null : onPressed,
      style: TextButton.styleFrom(
        foregroundColor: darkGreen,
        minimumSize: const Size(double.infinity, 48),
      ),
      child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }
}
