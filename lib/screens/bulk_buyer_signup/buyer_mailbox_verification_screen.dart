import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/services.dart';
import '../../localization/app_phrases.dart';
import '../logistics_signup/logistics_reapply_screen.dart';
import '../../localization/app_localizations.dart';
import '../../services/auth_service.dart';
import '../../services/registration_service.dart';
import '../../widgets/help_sheet.dart';
import '../../widgets/sign_up_back_guard.dart';
import '../authentication_screen.dart';
import '../farmer_signup/approval_success_screen.dart';
import '../farmer_signup/request_code_button.dart';

class BuyerMailboxVerificationScreen extends StatefulWidget {
  /// The mobile number used at sign-up. When it is missing or is not a
  /// mobile number (for example the screen was opened from the login screen,
  /// where only the username is typed), the screen asks for it.
  final String? phoneNumber;
  final String? email;

  /// The account's username and password, when the screen that opened this
  /// one knows them (sign-up or login). They are only used to ask the FTH
  /// team for a new code; without them "Request a new code" is hidden.
  /// They are kept in memory only, never saved or logged.
  final String? username;
  final String? password;

  /// True when the screen was opened from the login screen.
  final bool fromLogin;

  /// A logistics manager's account: the code is checked by
  /// /api/movers/verify-code/ and the screen uses the logistics blue.
  final bool forLogistics;

  const BuyerMailboxVerificationScreen({
    super.key,
    this.phoneNumber,
    this.email,
    this.username,
    this.password,
    this.fromLogin = false,
    this.forLogistics = false,
  });

  @override
  State<BuyerMailboxVerificationScreen> createState() => _BuyerMailboxVerificationScreenState();
}

class _BuyerMailboxVerificationScreenState extends State<BuyerMailboxVerificationScreen> {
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

  // Buyer orange and cream, or the logistics blue.
  Color get primaryOrange => widget.forLogistics ? const Color(0xFF0277BD) : const Color(0xFFF57C00);
  Color get creamTopBg => widget.forLogistics ? const Color(0xFFE1F5FE) : const Color(0xFFFFF5E6);
  Color get greenLabelColor => primaryOrange;

  /// The code is looked up by mobile number, so when the number passed in is
  /// not a mobile number the user types it here.
  bool get _askPhone => !RegistrationService.isPhMobileNumber(widget.phoneNumber);

  /// The mobile number to check the code against.
  String get _phone => _askPhone ? _phoneController.text.trim() : widget.phoneNumber!.trim();

  /// A new code can only be requested with the username and password.
  bool get _canRequestNewCode =>
      (widget.username ?? '').trim().isNotEmpty && (widget.password ?? '').isNotEmpty;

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

    // Bulk buyer codes are issued per business request, so they must be
    // checked against the business verify endpoint.
    final bool isCodeValid = await RegistrationService.verifyMailboxCode(
      code,
      identifier: targetIdentifier,
      email: widget.email,
      isBusiness: !widget.forLogistics,
      isLogistics: widget.forLogistics,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (isCodeValid) {
      // Transition to Account Approved screen ONLY when backend confirms code is valid.
      // The finished sign-up steps are closed, so Back there goes to the login screen.
      AuthenticationScreen.showAfterSignUp(context, const ApprovalSuccessScreen());
    } else {
      setState(() {
        _errorMessage = RegistrationService.lastError ?? l10n?.translate('invalid_code') ?? 'Invalid or expired verification code. Please check the code in the letter.';
      });
    }
  }

  /// "Request a new code", step 1: confirm.
  Future<bool> _confirmNewCode() async {
    final answer = await confirmNewCodeRequest(context, color: primaryOrange);
    return answer != null;
  }

  /// "Request a new code", step 2: asks the AniHatid team to review the account
  /// again and mail a new code (POST /api/businesses/code-requests/).
  /// Nothing is sent by SMS.
  Future<AccountActionResult> _sendNewCodeRequest() {
    if (widget.forLogistics) {
      return AuthService().requestLogisticsCode(
        username: widget.username ?? '',
        password: widget.password ?? '',
      );
    }
    return AuthService().requestBusinessCode(
      username: widget.username ?? '',
      password: widget.password ?? '',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // Back asks before a typed code is lost. It also works while the code is
    // being checked (a slow server can take minutes): a late answer is ignored.
    return SignUpBackGuard(
      hasUnsavedInput: () => _otpControllers.any((c) => c.text.trim().isNotEmpty),
      color: primaryOrange,
      child: Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.page,
        elevation: 0,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(Icons.arrow_back_ios, color: Colors.grey),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text(
          l10n?.translate('enter_verification_code') ?? 'Verification Code',
          style: TextStyle(color: primaryOrange, fontSize: 14, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: () => showHelpSheet(context, topic: 'verification', forBuyer: !widget.forLogistics, forLogistics: widget.forLogistics),
            child: Text(l10n?.translate('help') ?? 'Help', style: TextStyle(color: primaryOrange, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // CREAM TOP GRADIENT HEADER BANNER
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              decoration: BoxDecoration(
                color: AppColors.page,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n?.translate('one_time_verification') ?? 'ONE-TIME VERIFICATION',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: greenLabelColor,
                      letterSpacing: 1.0,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n?.translate('check_mailbox') ?? 'Enter Verification Code',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.fromLogin
                        ? (l10n?.translate('verify_from_login_note') ?? 'If your account is waiting for verification, enter the code we mailed you.')
                        : (l10n?.translate('mailbox_sub') ?? 'After the AniHatid team reviews your registration, an 8-character verification code is mailed to your registered address. Enter it here when it arrives.'),
                    style: const TextStyle(
                      fontSize: 13,
                      color: Colors.grey,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_askPhone) ...[
                    SignUpPhoneField(
                      controller: _phoneController,
                      color: primaryOrange,
                      onChanged: (_) => setState(() => _errorMessage = null),
                    ),
                    const SizedBox(height: 24),
                  ],

                  Text(
                    l10n?.translate('enter_verification_code') ?? 'ENTER 8-CHARACTER CODE',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.text),
                  ),
                  const SizedBox(height: 16),

                  // FittedBox: on a narrow phone the eight boxes shrink
                  // together instead of running off the screen.
                  Center(
                    child: FittedBox(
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

                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _handleVerify,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryOrange,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 1,
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : Text(
                              l10n?.translate('verify_login') ?? 'Verify & Login',
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                            ),
                    ),
                  ),
                  if (_canRequestNewCode) ...[
                    const SizedBox(height: 8),
                    RequestNewCodeButton(
                      color: primaryOrange,
                      onConfirm: _confirmNewCode,
                      onSend: _sendNewCodeRequest,
                    ),
                  ],
                  // A rejected logistics application sends its 7 documents again.
                  if (widget.forLogistics) ...[
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: _isLoading
                          ? null
                          : () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => LogisticsReapplyScreen(
                                    username: widget.username,
                                    password: widget.password,
                                  ),
                                ),
                              ),
                      child: TrText(
                        'Application rejected? Send new documents',
                        style: TextStyle(color: primaryOrange, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ],
              ),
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
        color: AppColors.page,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: hasValue ? primaryOrange : Colors.grey.shade300,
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
