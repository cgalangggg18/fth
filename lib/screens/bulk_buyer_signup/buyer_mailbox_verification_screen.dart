import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../localization/app_localizations.dart';
import '../../services/auth_service.dart';
import '../../services/registration_service.dart';
import '../../providers/user_provider.dart';
import '../buyer_dashboard/buyer_dashboard_screen.dart';
import '../farmer_signup/approval_success_screen.dart';

class BuyerMailboxVerificationScreen extends StatefulWidget {
  final String? phoneNumber;
  final String? email;

  const BuyerMailboxVerificationScreen({
    super.key,
    this.phoneNumber,
    this.email,
  });

  @override
  State<BuyerMailboxVerificationScreen> createState() => _BuyerMailboxVerificationScreenState();
}

class _BuyerMailboxVerificationScreenState extends State<BuyerMailboxVerificationScreen> {
  final List<TextEditingController> _otpControllers = List.generate(8, (index) => TextEditingController());
  final List<FocusNode> _focusNodes = List.generate(8, (index) => FocusNode());
  bool _isLoading = false;
  bool _isResending = false;
  String? _errorMessage;

  static const Color primaryOrange = Color(0xFFF57C00);
  static const Color creamTopBg = Color(0xFFFFF5E6);
  static const Color greenLabelColor = Color(0xFFF57C00);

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

    // Bulk buyer codes are issued per business request, so they must be
    // checked against the business verify endpoint.
    final bool isCodeValid = await RegistrationService.verifyMailboxCode(
      code,
      identifier: targetIdentifier,
      email: widget.email,
      isBusiness: true,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (isCodeValid) {
      // Transition directly to the Buyer Dashboard after successful verification
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      userProvider.setRole(UserRole.bulkBuyer);

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const BuyerDashboardScreen()),
        (route) => false,
      );
    } else {
      setState(() {
        _errorMessage = l10n?.translate('invalid_code') ?? 'Invalid or expired verification code. Please check your SMS or email.';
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
        backgroundColor: creamTopBg,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.grey),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Verification Code',
          style: TextStyle(color: primaryOrange, fontSize: 14, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: () {},
            child: Text(l10n?.translate('help') ?? 'Help', style: const TextStyle(color: primaryOrange, fontWeight: FontWeight.bold)),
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
              decoration: const BoxDecoration(
                color: creamTopBg,
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ONE-TIME VERIFICATION',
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
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n?.translate('mailbox_sub') ?? 'We have sent an 8-character verification code to verify your commercial bulk buyer account.',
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        l10n?.translate('enter_verification_code') ?? 'ENTER 8-CHARACTER CODE',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.black87),
                      ),
                      GestureDetector(
                        onTap: _isResending ? null : _handleResend,
                        child: _isResending
                            ? const SizedBox(height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2, color: primaryOrange))
                            : Text(
                                l10n?.translate('resend_otp') ?? 'Resend Code',
                                style: const TextStyle(color: primaryOrange, fontWeight: FontWeight.bold, fontSize: 12),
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
                ],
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
        color: const Color(0xFFFAFAFA),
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
