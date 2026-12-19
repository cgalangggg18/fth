import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../localization/app_localizations.dart';
import '../../providers/farmer_registration_provider.dart';
import '../../services/auth_service.dart';
import '../../services/registration_service.dart';
import '../../widgets/help_sheet.dart';
import '../../widgets/sign_up_back_guard.dart';
import '../authentication_screen.dart';
import 'approval_success_screen.dart';
import 'request_code_button.dart';

class MailboxVerificationScreen extends StatefulWidget {
  final bool isLogistics;
  final bool isBusiness;

  /// The mobile number used at sign-up. When it is missing or is not a
  /// mobile number (for example the screen was opened from the login screen,
  /// where only the username is typed), the screen asks for it.
  final String? phoneNumber;
  final String? email;

  /// True when the screen was opened from the login screen (the account is
  /// still waiting for its mailed code), not at the end of a sign-up.
  final bool fromLogin;

  const MailboxVerificationScreen({
    super.key,
    this.isLogistics = false,
    this.isBusiness = false,
    this.phoneNumber,
    this.email,
    this.fromLogin = false,
  });

  @override
  State<MailboxVerificationScreen> createState() => _MailboxVerificationScreenState();
}

class _MailboxVerificationScreenState extends State<MailboxVerificationScreen> {
  final List<TextEditingController> _otpControllers = List.generate(8, (index) => TextEditingController());
  // Each box handles Backspace on an empty box and the arrow keys itself,
  // so the code can be typed and fixed with the keyboard alone.
  late final List<FocusNode> _focusNodes =
      List.generate(8, (index) => FocusNode(onKeyEvent: (node, event) => _onBoxKey(index, event)));

  /// Moves to box [index] and selects its letter, so typing replaces it.
  void _focusBox(int index) {
    if (index < 0 || index > 7) return;
    _focusNodes[index].requestFocus();
    final c = _otpControllers[index];
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
  }

  /// Backspace in an empty box clears the box before it and goes there;
  /// Left and Right move between boxes.
  KeyEventResult _onBoxKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace && _otpControllers[index].text.isEmpty && index > 0) {
      _otpControllers[index - 1].clear();
      _focusBox(index - 1);
      setState(() => _errorMessage = null);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft && index > 0) {
      _focusBox(index - 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight && index < 7) {
      _focusBox(index + 1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
  final TextEditingController _phoneController = TextEditingController();
  bool _isLoading = false;
  String? _errorMessage;

  // Farmer Theme Colors (Green System)
  static const Color primaryGreen = Color(0xFF4CAF50);
  static const Color bannerGreen = Color(0xFF388E3C);

  /// The code is looked up by mobile number, so when the number passed in is
  /// not a mobile number the user types it here.
  bool get _askPhone => !RegistrationService.isPhMobileNumber(widget.phoneNumber);

  /// The mobile number to check the code against.
  String get _phone => _askPhone ? _phoneController.text.trim() : widget.phoneNumber!.trim();

  @override
  void dispose() {
    _phoneController.dispose();
    for (var controller in _otpControllers) {
      controller.dispose();
    }
    for (var node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _distributePastedCode(String pasted) {
    final cleanCode = pasted.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
    for (int i = 0; i < 8; i++) {
      if (i < cleanCode.length) {
        _otpControllers[i].text = cleanCode[i];
      } else {
        _otpControllers[i].clear();
      }
    }
    int targetIndex = cleanCode.length < 8 ? cleanCode.length : 7;
    _focusNodes[targetIndex].requestFocus();
    setState(() => _errorMessage = null);
  }

  Future<void> _handleVerify() async {
    final l10n = AppLocalizations.of(context);
    String code = _otpControllers.map((c) => c.text.trim()).join().toUpperCase();
    
    if (code.length < 8) {
      setState(() {
        _errorMessage = l10n?.translate('enter_8_digit_error') ?? 'Please enter the full 8-character verification code.';
      });
      return;
    }
    if (_askPhone && !RegistrationService.isPhMobileNumber(_phone)) {
      setState(() {
        _errorMessage = l10n?.translate('verify_phone_error') ??
            'Please enter the mobile number you used at sign-up (for example 09171234567).';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final targetIdentifier = _phone.isNotEmpty ? _phone : widget.email;

    // Backend verification against POST /api/farmers/verify-code/
    // (or /api/businesses/verify-code/ for bulk buyers)
    final bool isCodeValid = await RegistrationService.verifyMailboxCode(
      code,
      identifier: targetIdentifier,
      isBusiness: widget.isBusiness,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (isCodeValid) {
      // Route to login/approval transition ONLY when HTTP status is 200 and valid == true.
      // The finished sign-up steps are closed, so Back there goes to the login screen.
      AuthenticationScreen.showAfterSignUp(
        context,
        const ApprovalSuccessScreen(isPendingReview: false),
      );
    } else {
      setState(() {
        _errorMessage = RegistrationService.lastError ?? l10n?.translate('invalid_code') ?? 'Invalid or expired verification code. Please check the code issued by admin.';
      });
    }
  }

  // The name typed in the "Request a new code?" dialog.
  String _requestFirstName = '';
  String _requestLastName = '';

  /// "Request a new code", step 1: confirm, and ask for the name. The server
  /// finds the account by phone number and name. Right after a sign-up the
  /// name is still in the sign-up form; from login the farmer types it.
  Future<bool> _confirmNewCode() async {
    if (_askPhone && !RegistrationService.isPhMobileNumber(_phone)) {
      setState(() => _errorMessage = context.loc('verify_phone_error'));
      return false;
    }
    final signUp = Provider.of<FarmerRegistrationProvider>(context, listen: false).model;
    final answer = await confirmNewCodeRequest(
      context,
      color: primaryGreen,
      askName: true,
      firstName: _requestFirstName.isNotEmpty ? _requestFirstName : signUp.firstName,
      lastName: _requestLastName.isNotEmpty ? _requestLastName : signUp.lastName,
    );
    if (answer == null) return false;
    _requestFirstName = answer.firstName;
    _requestLastName = answer.lastName;
    return true;
  }

  /// "Request a new code", step 2: asks the AniHatid team to review the account
  /// again and mail a new code (POST /api/farmers/code-requests/). Nothing
  /// is sent by SMS.
  Future<AccountActionResult> _sendNewCodeRequest() {
    return AuthService().requestFarmerCode(
      phoneNumber: _phone,
      firstName: _requestFirstName,
      lastName: _requestLastName,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // Back asks before a typed code is lost. It also works while the code is
    // being checked (a slow server can take minutes): a late answer is ignored.
    return SignUpBackGuard(
      hasUnsavedInput: () => _otpControllers.any((c) => c.text.trim().isNotEmpty),
      color: primaryGreen,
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
        // Opened from login there are no sign-up steps to count.
        title: Text(
          widget.fromLogin
              ? (l10n?.translate('enter_verification_code') ?? 'Enter verification code')
              : '${l10n?.translate('step_x_of_y').replaceAll('{current}', '4').replaceAll('{total}', '5') ?? 'Step 4 of 5'} . ${l10n?.translate('step_farmers') ?? 'Farmers'}',
          style: const TextStyle(color: primaryGreen, fontSize: 14, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: () => showHelpSheet(context, topic: 'verification'),
            child: Text(l10n?.translate('help') ?? 'Help', style: const TextStyle(color: primaryGreen, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          children: [
            // Farmer Progress Bar (Green)
            Row(
              children: List.generate(5, (index) => 
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: index == 4 ? 0 : 4),
                    child: Divider(
                      color: index <= 3 ? primaryGreen : const Color(0xFFE0E0E0),
                      thickness: 4,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),

            // Farmer Green Banner Box
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: bannerGreen,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Text(
                    l10n?.translate('check_mailbox') ?? 'Check your mailbox',
                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.fromLogin
                        ? (l10n?.translate('verify_from_login_note') ?? 'If your account is waiting for verification, enter the code we mailed you.')
                        : (l10n?.translate('mailbox_sub') ?? 'After the AniHatid team reviews your registration, an 8-character verification code is mailed to your registered address. Enter it here when it arrives.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),

            if (_askPhone) ...[
              SignUpPhoneField(
                controller: _phoneController,
                color: primaryGreen,
                onChanged: (_) => setState(() => _errorMessage = null),
              ),
              const SizedBox(height: 24),
            ],

            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n?.translate('enter_verification_code') ?? 'ENTER VERIFICATION CODE',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.text),
              ),
            ),
            const SizedBox(height: 16),

            // FittedBox: on a narrow phone the eight boxes shrink together
            // instead of running off the screen.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int index = 0; index < 8; index++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 0.5),
                      child: _buildOTPBox(index),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            if (_errorMessage != null && _errorMessage!.isNotEmpty) ...[
              Container(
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
                        _errorMessage!,
                        style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            ElevatedButton(
              onPressed: _isLoading ? null : _handleVerify,
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryGreen,
                minimumSize: const Size(double.infinity, 56),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _isLoading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : Text(
                      l10n?.translate('verify_login') ?? 'Verify & Login',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
            ),
            const SizedBox(height: 8),
            RequestNewCodeButton(
              color: primaryGreen,
              onConfirm: _confirmNewCode,
              onSend: _sendNewCodeRequest,
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildOTPBox(int index) {
    bool hasValue = _otpControllers[index].text.isNotEmpty;
    return Container(
      width: 38,
      height: 52,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: hasValue ? primaryGreen : Colors.grey.shade300,
          width: hasValue ? 2 : 1,
        ),
      ),
      child: TextField(
        controller: _otpControllers[index],
        focusNode: _focusNodes[index],
        keyboardType: TextInputType.text,
        textCapitalization: TextCapitalization.characters,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text),
        decoration: const InputDecoration(
          counterText: "",
          border: InputBorder.none,
          hintText: "",
        ),
        onChanged: (value) {
          if (value.length == 2) {
            // Typed into a box that already had a letter: keep the new one.
            final at = _otpControllers[index].selection.baseOffset;
            final typed = value[(at > 0 && at <= 2 ? at : 2) - 1].toUpperCase();
            _otpControllers[index].value = TextEditingValue(
              text: typed,
              selection: const TextSelection.collapsed(offset: 1),
            );
            if (index < 7) _focusBox(index + 1);
            setState(() => _errorMessage = null);
            return;
          }
          if (value.length > 2) {
            _distributePastedCode(value);
            return;
          }
          if (value.isNotEmpty) {
            final upper = value.toUpperCase();
            if (value != upper) {
              _otpControllers[index].text = upper;
              _otpControllers[index].selection = TextSelection.fromPosition(
                TextPosition(offset: upper.length),
              );
            }
            if (index < 7) {
              _focusBox(index + 1);
            }
          } else if (value.isEmpty && index > 0) {
            _focusBox(index - 1);
          }
          setState(() => _errorMessage = null);
        },
      ),
    );
  }
}
