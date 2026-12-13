import 'package:flutter/material.dart';
import '../../localization/app_localizations.dart';
import '../../services/auth_service.dart';
import '../../services/registration_service.dart';
import 'approval_success_screen.dart';

class MailboxVerificationScreen extends StatefulWidget {
  final bool isLogistics;
  final bool isBusiness;
  final String? phoneNumber;
  final String? email;

  const MailboxVerificationScreen({
    super.key,
    this.isLogistics = false,
    this.isBusiness = false,
    this.phoneNumber,
    this.email,
  });

  @override
  State<MailboxVerificationScreen> createState() => _MailboxVerificationScreenState();
}

class _MailboxVerificationScreenState extends State<MailboxVerificationScreen> {
  final List<TextEditingController> _otpControllers = List.generate(8, (index) => TextEditingController());
  final List<FocusNode> _focusNodes = List.generate(8, (index) => FocusNode());
  bool _isLoading = false;
  bool _isResending = false;
  String? _errorMessage;

  // Farmer Theme Colors (Green System)
  static const Color primaryGreen = Color(0xFF4CAF50);
  static const Color bannerGreen = Color(0xFF388E3C);

  @override
  void dispose() {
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

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final targetIdentifier = widget.phoneNumber ?? widget.email;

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
      // Route to login/approval transition ONLY when HTTP status is 200 and valid == true
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (context) => const ApprovalSuccessScreen(isPendingReview: false),
        ),
        (route) => false,
      );
    } else {
      setState(() {
        _errorMessage = RegistrationService.lastError ?? l10n?.translate('invalid_code') ?? 'Invalid or expired verification code. Please check the code issued by admin.';
      });
    }
  }

  Future<void> _handleResend() async {
    final messenger = ScaffoldMessenger.of(context);
    final target = widget.phoneNumber ?? widget.email;

    if (target == null || target.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('No contact detail available for resending code.')),
      );
      return;
    }

    setState(() => _isResending = true);

    final bool resent = await AuthService().sendOTP(target);

    if (mounted) {
      setState(() => _isResending = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(resent ? 'Verification code resent successfully.' : 'Failed to resend code. Please try again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.grey),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          '${l10n?.translate('step_x_of_y').replaceAll('{current}', '4').replaceAll('{total}', '5') ?? 'Step 4 of 5'} . ${l10n?.translate('step_farmers') ?? 'Farmers'}',
          style: const TextStyle(color: primaryGreen, fontSize: 14, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: () {},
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
                    l10n?.translate('mailbox_sub') ?? 'We have sent an 8-character verification code to verify your farmer registration.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 40),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l10n?.translate('enter_verification_code') ?? 'ENTER VERIFICATION CODE',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.black87),
                ),
                GestureDetector(
                  onTap: _isResending ? null : _handleResend,
                  child: _isResending
                      ? const SizedBox(height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2, color: primaryGreen))
                      : Text(
                          l10n?.translate('resend_otp') ?? 'Resend OTP',
                          style: const TextStyle(color: primaryGreen, fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: List.generate(8, (index) => _buildOTPBox(index)),
            ),
            const SizedBox(height: 24),

            if (_errorMessage != null && _errorMessage!.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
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
          ],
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
        color: Colors.white,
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
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
        decoration: const InputDecoration(
          counterText: "",
          border: InputBorder.none,
          hintText: "",
        ),
        onChanged: (value) {
          if (value.length > 1) {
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
              _focusNodes[index + 1].requestFocus();
            }
          } else if (value.isEmpty && index > 0) {
            _focusNodes[index - 1].requestFocus();
          }
          setState(() => _errorMessage = null);
        },
      ),
    );
  }
}
