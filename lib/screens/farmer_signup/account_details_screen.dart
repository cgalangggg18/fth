import 'package:flutter/material.dart';
import '../../widgets/phone_taken_notice.dart';
import '../../services/phone_check.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../localization/app_localizations.dart';
import '../../providers/farmer_registration_provider.dart';
import '../../utils/password_validator.dart';
import '../../widgets/password_strength_indicator.dart';
import '../../widgets/sign_up_back_guard.dart';
import '../../localization/app_phrases.dart';
import '../../widgets/help_sheet.dart';
import '../../widgets/signup_style.dart';
import 'user_details_screen.dart';

class AccountDetailsScreen extends StatefulWidget {
  const AccountDetailsScreen({super.key});

  @override
  State<AccountDetailsScreen> createState() => _AccountDetailsScreenState();
}

class _AccountDetailsScreenState extends State<AccountDetailsScreen> {
  static const Color _green = Color(0xFF2E7D32);
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _checkingPhone = false;

  @override
  void initState() {
    super.initState();
    // A new sign-up starts here. Clear what the last person on this phone
    // typed and the document photos they took, so they are never sent
    // with this new account.
    Provider.of<FarmerRegistrationProvider>(context, listen: false).reset(notify: false);
  }

  /// True once something was typed, so Back asks before leaving the sign-up.
  bool _hasTypedSomething() => [
        _emailController,
        _phoneController,
        _usernameController,
        _passwordController,
        _confirmPasswordController,
      ].any((c) => c.text.isNotEmpty);

  @override
  void dispose() {
    _emailController.dispose();
    _phoneController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  /// Asks the server whether the number already has an account, then opens
  /// the next step. When it can't be checked, the sign-up goes on.
  Future<void> _continue() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final phone = _phoneController.text;
    setState(() => _checkingPhone = true);
    final used = await PhoneCheck.isUsed('Farmer', phone);
    if (!mounted) return;
    setState(() => _checkingPhone = false);
    // Everything is checked again: a box may have been changed meanwhile.
    if (!_formKey.currentState!.validate() || used == true || _phoneController.text != phone) return;

    Provider.of<FarmerRegistrationProvider>(context, listen: false).updateAccountDetails(
      phoneNumber: phone,
      email: _emailController.text,
      username: _usernameController.text,
      password: _passwordController.text,
    );
    Navigator.push(context, MaterialPageRoute(builder: (context) => const UserDetailsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    // First sign-up step: Back leaves the whole sign-up, so it asks first
    // when something was typed.
    return SignUpBackGuard(
      hasUnsavedInput: _hasTypedSomething,
      title: SignUpBackGuard.leaveSignUpTitle,
      message: SignUpBackGuard.leaveSignUpMessage,
      leaveLabel: 'Leave',
      color: _green,
      child: Scaffold(
      backgroundColor: AppColors.page,
      appBar: signUpAppBar(
        context,
        accent: _green,
        role: 'Farmer',
        step: 1,
        total: 5,
        onHelp: () => showHelpSheet(context, topic: 'signup'),
      ),
      body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24.0),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SignUpStepBar(step: 1, total: 5, accent: _green),
                        const SignUpTitle('Your account', 'Register to manage your farm. You will sign in with these.'),
                        _buildTextField(
                          label: l10n.translate('phone_caps'),
                          hint: 'e.g. 09171234567',
                          controller: _phoneController,
                          keyboardType: TextInputType.phone,
                          maxLength: 11,
                          inputFormatters: SignUpStyle.mobileDigits,
                          validator: (value) {
                            if (value == null || value.isEmpty) return l10n.translate('required');
                            final problem = SignUpStyle.checkMobile(value);
                            if (problem != null) return context.tr(problem);
                            return PhoneCheck.isKnownUsed(value) ? context.tr(PhoneCheck.takenMessage) : null;
                          },
                        ),
                        PhoneTakenNotice(controller: _phoneController),
                        _buildTextField(
                          label: l10n.translate('email_address'),
                          hint: 'e.g. juan@gmail.com',
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          validator: (value) {
                            if (value == null || value.isEmpty) return l10n.translate('email_required');
                            final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
                            if (!emailRegex.hasMatch(value)) return l10n.translate('valid_email_error');
                            return null;
                          },
                        ),
                        _buildTextField(
                          label: l10n.translate('username_caps'),
                          hint: 'e.g. juan_farm',
                          controller: _usernameController,
                          validator: (value) => value == null || value.isEmpty ? l10n.translate('username_required') : null,
                        ),
                        _buildTextField(
                          label: l10n.translate('password_caps'),
                          hint: 'Create a password',
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          onChanged: (_) => setState(() {}),
                          suffixIcon: IconButton(
                            icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                            tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                          ),
                          validator: (value) => PasswordValidator.validatePasswordString(value),
                        ),
                        PasswordStrengthIndicator(password: _passwordController.text),
                        const SizedBox(height: 16),
                        _buildTextField(
                          label: l10n.translate('re_enter_password_caps'),
                          hint: 'Type the password again',
                          controller: _confirmPasswordController,
                          obscureText: _obscureConfirmPassword,
                          suffixIcon: IconButton(
                            icon: Icon(_obscureConfirmPassword ? Icons.visibility_off : Icons.visibility),
                            tooltip: _obscureConfirmPassword ? 'Show password' : 'Hide password',
                            onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
                          ),
                          validator: (value) {
                            if (value != _passwordController.text) return l10n.translate('passwords_not_match');
                            return null;
                          },
                        ),
                        const SizedBox(height: 40),
                        ElevatedButton(
                          onPressed: _checkingPhone ? null : _continue,
                          style: SignUpStyle.button(_green),
                          child: _checkingPhone
                              ? const CheckingNumber(color: _green)
                              : const TrText('Continue', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required String label,
    required String hint,
    required TextEditingController controller,
    TextInputType? keyboardType,
    bool obscureText = false,
    Widget? suffixIcon,
    int? maxLength,
    List<TextInputFormatter>? inputFormatters,
    ValueChanged<String>? onChanged,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: EdgeInsets.zero,
      child: SignUpLabeled(
        label: label,
        child: TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            obscureText: obscureText,
            maxLength: maxLength,
            inputFormatters: inputFormatters,
            onChanged: onChanged,
            decoration: SignUpStyle.decoration(accent: _green, hint: context.tr(hint), suffix: suffixIcon).copyWith(counterText: ''),
            validator: validator,
            // The number says what's wrong while typing.
            autovalidateMode:
                controller == _phoneController ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
          ),
      ),
    );
  }
}
