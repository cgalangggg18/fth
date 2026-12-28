import 'dart:async';
import '../widgets/app_header.dart';
import '../widgets/farm_scenery.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'logistics_signup/logistics_register_screen.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../localization/app_localizations.dart';
import '../providers/user_provider.dart';
import '../providers/farmer_registration_provider.dart';
import 'farmer_signup/account_details_screen.dart';
import 'farmer_signup/mailbox_verification_screen.dart';
import 'farmer_signup/request_code_button.dart';
import 'buyer_register_screen.dart';
import 'bulk_buyer_signup/buyer_mailbox_verification_screen.dart';
import 'farmer_dashboard/farmer_dashboard_screen.dart';
import 'buyer_dashboard/buyer_dashboard_screen.dart';
import 'logistics_dashboard/logistics_dashboard_screen.dart';
import 'forgot_password_screen.dart';
import '../services/auth_service.dart';
import '../services/registration_service.dart';

class AuthenticationScreen extends StatefulWidget {
  const AuthenticationScreen({super.key});

  /// Route name of the login screen. Sign-up screens use it to go back to
  /// the login screen that is already open instead of stacking a new one.
  static const String routeName = '/login';

  /// A route to the login screen, named so [backToLogin] can find it.
  static Route<void> route() => MaterialPageRoute<void>(
        settings: const RouteSettings(name: routeName),
        builder: (_) => const AuthenticationScreen(),
      );

  /// For the end of a sign-up: shows [page] right above the login screen
  /// and closes the sign-up steps in between, so Back on [page] returns to
  /// the login screen (not into the finished sign-up, and never out of the
  /// app). With no login screen open, [page] goes above the first screen.
  static Future<void> showAfterSignUp(BuildContext context, Widget page) {
    return Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => page),
      (route) => route.settings.name == routeName || route.isFirst,
    );
  }

  /// Goes back to the login screen that is already open (it keeps the
  /// chosen role and what was typed), or opens one above the first screen.
  static void backToLogin(BuildContext context) {
    final navigator = Navigator.of(context);
    var found = false;
    navigator.popUntil((route) {
      found = route.settings.name == routeName;
      return found || route.isFirst;
    });
    if (!found) navigator.push(route());
  }

  @override
  State<AuthenticationScreen> createState() => _AuthenticationScreenState();
}

class _AuthenticationScreenState extends State<AuthenticationScreen> {
  final TextEditingController _identifierController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();
  final AuthService _authService = AuthService();
  bool _isLoading = false;
  bool _obscurePassword = true;

  /// Shown after a few seconds of waiting: the free server may be waking up.
  bool _showSlowHint = false;
  Timer? _slowHintTimer;

  @override
  void initState() {
    super.initState();
    // Wake the sleeping server while the user types.
    AuthService.warmUpServer();
    // The username field starts empty every time: nothing from an earlier
    // login is filled in, and the password is never remembered.
  }

  @override
  void dispose() {
    _slowHintTimer?.cancel();
    // Leaving while the server is still answering: the late answer is ignored.
    if (_isLoading) AuthService.cancelPendingLogin();
    _identifierController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  /// The theme colour of each role's login screen.
  Color _roleColor(UserRole? role) => RoleTone.of(role).button;

  Future<void> _handleLogin() async {
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context)!;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final role = userProvider.selectedRole;

    final identifier = _identifierController.text.trim();
    final password = _passwordController.text.trim();

    if (identifier.isEmpty || password.isEmpty) {
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text(l10n.translate('enter_credentials_error'))),
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _showSlowHint = false;
    });
    _slowHintTimer?.cancel();
    _slowHintTimer = Timer(const Duration(seconds: 8), () {
      if (mounted && _isLoading) setState(() => _showSlowHint = true);
    });

    final asBusiness = role == UserRole.bulkBuyer;
    final asLogistics = role == UserRole.logistics;
    final LoginResult result = await _authService.login(
      identifier,
      password,
      asBusiness: asBusiness,
      asLogistics: asLogistics,
    );

    _slowHintTimer?.cancel();
    // The user pressed Back while waiting: dispose() already told
    // AuthService to throw this answer away.
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _showSlowHint = false;
    });
    if (result.failure == AuthFailure.cancelled) return;

    if (!result.success) {
      await _handleLoginFailure(result, identifier, password);
      return;
    }

    // Lets the phone's password manager offer to save this login.
    TextInput.finishAutofillContext();
    scaffoldMessenger.showSnackBar(
      SnackBar(content: Text(l10n.translate('login_success'))),
    );

    // Logistics managers have their own dashboard (/api/movers/...).
    if (asLogistics) {
      unawaited(userProvider.rememberLogin(UserRole.logistics, identifier));
      userProvider.setRole(UserRole.logistics);
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const LogisticsDashboardScreen()),
        (route) => false,
      );
      return;
    }

    final farmerProvider = Provider.of<FarmerRegistrationProvider>(context, listen: false);
    String? backendRole;

    if (result.userData != null) {
      final uData = result.userData!;
      backendRole = uData['role']?.toString();

      farmerProvider.updateAccountDetails(
        username: uData['username']?.toString() ?? identifier,
        email: uData['email']?.toString(),
        phoneNumber: uData['phone_number']?.toString() ?? uData['phonenumber']?.toString(),
      );
      farmerProvider.updateUserDetails(
        firstName: uData['first_name']?.toString() ?? uData['firstname']?.toString(),
        lastName: uData['last_name']?.toString() ?? uData['lastname']?.toString(),
        barangay: uData['baranggay']?.toString() ?? uData['barangay']?.toString(),
        municipality: uData['municipality']?.toString(),
        province: uData['province']?.toString(),
      );
      if (uData['farm_size'] != null) {
        farmerProvider.updateFarmDetails(
          farmSize: uData['farm_size'].toString(),
        );
      }
    }

    // Check both the selected role and the backend role to ensure we go to the right dashboard
    final bool isBulkBuyer = asBusiness || backendRole == 'Bulk_Buyer' || backendRole == 'Business';
    final loggedInRole = isBulkBuyer ? UserRole.bulkBuyer : UserRole.farmer;

    // Remember the role and username (never the password) for next time.
    unawaited(userProvider.rememberLogin(loggedInRole, identifier));
    userProvider.setRole(loggedInRole);
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (context) => isBulkBuyer ? const BuyerDashboardScreen() : const FarmerDashboardScreen(),
      ),
      (route) => false,
    );
  }

  /// Says why the login failed, and for a "forbidden" answer offers the
  /// way forward (enter the mailed code, or switch to the right role).
  Future<void> _handleLoginFailure(LoginResult result, String identifier, String password) async {
    final l10n = AppLocalizations.of(context)!;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final isBuyerLogin = userProvider.selectedRole == UserRole.bulkBuyer;
    // The code screens need the mobile number; the username can't be used.
    final String? phone = RegistrationService.isPhMobileNumber(identifier) ? identifier : null;

    // Logistics: the server refuses accounts that are not verified yet or
    // are not logistics accounts; there is no code screen for them.
    if (result.failure == AuthFailure.forbidden && userProvider.selectedRole == UserRole.logistics) {
      // The server gives the same answer for "not verified yet" and "not a
      // logistics account". A new account is verified with the code the
      // FTH team mails after reviewing it.
      final choice = await _showChoiceDialog(
        title: 'Account not verified yet',
        message: 'New logistics accounts can log in after they are verified. When the FTH team has '
            'reviewed your registration, they mail you an 8-character verification code. '
            'Enter it now, or request a new one.\n\nIf this is not a logistics account, choose your role again.',
        firstChoice: 'Enter my code',
      );
      if (choice == 1 && mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => BuyerMailboxVerificationScreen(
              phoneNumber: phone,
              username: identifier,
              password: password,
              fromLogin: true,
              forLogistics: true,
            ),
          ),
        );
      }
      return;
    }

    if (result.failure == AuthFailure.forbidden && !isBuyerLogin && result.needsVerification) {
      // The farmer's account is waiting for its mailed code.
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => MailboxVerificationScreen(
            phoneNumber: phone,
            fromLogin: true,
            username: identifier,
            password: password,
          ),
        ),
      );
      return;
    }

    if (result.failure == AuthFailure.forbidden && !isBuyerLogin && result.isNotFarmerAccount) {
      final choice = await _showChoiceDialog(
        title: l10n.translate('login_not_farmer_title'),
        message: l10n.translate('login_not_farmer'),
        firstChoice: l10n.translate('login_as_bulk_buyer'),
      );
      if (choice == 1 && mounted) {
        userProvider.setRole(UserRole.bulkBuyer);
        await _handleLogin();
      }
      return;
    }

    if (result.failure == AuthFailure.forbidden && isBuyerLogin) {
      // The server gives the same answer for "not verified yet" and for
      // "not a bulk buyer account", so the user chooses.
      final choice = await _showChoiceDialog(
        title: l10n.translate('login_blocked_title'),
        message: l10n.translate('login_blocked_body'),
        firstChoice: l10n.translate('enter_my_code'),
        secondChoice: l10n.translate('i_am_a_farmer'),
      );
      if (!mounted) return;
      if (choice == 1) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => BuyerMailboxVerificationScreen(
              phoneNumber: phone,
              username: identifier,
              password: password,
              fromLogin: true,
            ),
          ),
        );
      } else if (choice == 2) {
        userProvider.setRole(UserRole.farmer);
        await _handleLogin();
      }
      return;
    }

    String message;
    if (result.failure == AuthFailure.wrongCredentials) {
      message = l10n.translate('login_wrong_credentials');
      if (AuthService.looksLikePhoneOrEmail(identifier)) {
        message += '\n${l10n.translate('login_phone_email_hint')}';
      }
    } else if (result.failure == AuthFailure.emptyFields) {
      message = l10n.translate('enter_credentials_error');
    } else {
      message = authFailureText(context, result.failure, result.errorMessage);
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade700,
        duration: const Duration(seconds: 8),
      ),
    );
  }

  /// "Forgot password?": farmers can recover the account themselves; the
  /// server has no reset for the other roles yet.
  Future<void> _handleForgotPassword() async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final role = Provider.of<UserProvider>(context, listen: false).selectedRole;

    if (role != UserRole.farmer) {
      await _showMessageDialog(
        title: l10n.translate('forgot_no_reset_title'),
        message: l10n.translate('forgot_no_reset'),
      );
      return;
    }

    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (context) => const ForgotPasswordScreen()),
    );
    if (changed == true && mounted) {
      _passwordController.clear();
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.translate('password_changed')),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }

  /// A short message with one OK button.
  Future<void> _showMessageDialog({required String title, required String message}) {
    final color = _roleColor(Provider.of<UserProvider>(context, listen: false).selectedRole);
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            style: TextButton.styleFrom(foregroundColor: RoleTone.forAccent(color).strong, minimumSize: const Size(64, 48)),
            child: Text(dialogContext.loc('ok_button')),
          ),
        ],
      ),
    );
  }

  /// A message with one or two big choices and Cancel. Returns 1 or 2 for
  /// the choice tapped, or null for Cancel.
  Future<int?> _showChoiceDialog({
    required String title,
    required String message,
    required String firstChoice,
    String? secondChoice,
  }) {
    final color = _roleColor(Provider.of<UserProvider>(context, listen: false).selectedRole);
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    return showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, 1),
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                foregroundColor: RoleTone.forAccent(color).onButton,
                minimumSize: const Size(double.infinity, 48),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                shape: buttonShape,
              ),
              child: Text(firstChoice, textAlign: TextAlign.center),
            ),
            if (secondChoice != null) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.pop(dialogContext, 2),
                style: OutlinedButton.styleFrom(
                  foregroundColor: RoleTone.forAccent(color).strong,
                  side: BorderSide(color: color),
                  minimumSize: const Size(double.infinity, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  shape: buttonShape,
                ),
                child: Text(secondChoice, textAlign: TextAlign.center),
              ),
            ],
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textMuted,
                minimumSize: const Size(double.infinity, 48),
              ),
              child: Text(dialogContext.loc('cancel')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final userProvider = Provider.of<UserProvider>(context);
    final isFarmer = userProvider.selectedRole == UserRole.farmer;
    final isBulkBuyer = userProvider.selectedRole == UserRole.bulkBuyer;

    final Color primaryColor = _roleColor(userProvider.selectedRole);

    final tone = RoleTone.of(userProvider.selectedRole);

    // Back always works, also while logging in (a sleeping server can take
    // up to a minute): the late answer is then ignored, see dispose().
    return Scaffold(
      backgroundColor: tone.page,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: headerOverlay(tone),
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      // The role's colour with the farm, "Welcome" on top.
                      Container(
                        width: double.infinity,
                        constraints: BoxConstraints(minHeight: 262 + MediaQuery.paddingOf(context).top),
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: tone.head,
                          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
                        ),
                        child: Stack(
                          children: [
                            Positioned(left: 0, right: 0, bottom: 0, height: 150, child: FarmScenery(tone: tone)),
                            Padding(
                              padding: EdgeInsets.fromLTRB(12, MediaQuery.paddingOf(context).top + 10, 20, 120),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  BackButton(onPressed: () => Navigator.maybePop(context)),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(8, 8, 0, 0),
                                    child: Text(
                                      l10n.translate('welcome_caps'),
                                      style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: tone.onHead, height: 1.2),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(8, 4, 0, 0),
                                    child: Text(
                                      isFarmer
                                          ? l10n.translate('farmer')
                                          : isBulkBuyer
                                              ? l10n.translate('bulk_buyer')
                                              : l10n.translate('logistics'),
                                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: tone.onHead),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20.0),
                    child: Column(
                      children: [
                        const SizedBox(height: 26),
                        // AutofillGroup: the phone's password manager can
                        // fill in and save the username and password.
                        AutofillGroup(
                          child: Column(
                            children: [
                              _buildTextField(
                                label: l10n.translate('login_username'),
                                hint: l10n.translate('login_username_hint'),
                                controller: _identifierController,
                                autofillHints: const [AutofillHints.username],
                                textInputAction: TextInputAction.next,
                                onSubmitted: (_) => _passwordFocus.requestFocus(),
                              ),
                              const SizedBox(height: 20),
                              _buildTextField(
                                label: l10n.translate('password_caps'),
                                hint: l10n.translate('enter_password_hint'),
                                controller: _passwordController,
                                focusNode: _passwordFocus,
                                obscureText: _obscurePassword,
                                autofillHints: const [AutofillHints.password],
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) {
                                  if (!_isLoading) _handleLogin();
                                },
                                suffixIcon: IconButton(
                                  tooltip: l10n.translate(_obscurePassword ? 'show_password' : 'hide_password'),
                                  icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: _isLoading ? null : _handleForgotPassword,
                            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                            child: Text(
                              l10n.translate('forgot_password'),
                              style: TextStyle(color: tone.strong, fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton(
                          onPressed: _isLoading ? null : _handleLogin,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            foregroundColor: tone.onButton,
                            minimumSize: const Size(double.infinity, 56),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          child: _isLoading
                              ? SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(color: tone.onButton, strokeWidth: 2),
                                )
                              : Text(
                                  l10n.translate('login_caps'),
                                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: tone.onButton),
                                ),
                        ),
                        if (_showSlowHint) ...[
                          const SizedBox(height: 12),
                          // liveRegion: a screen reader says the line when it appears.
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              l10n.translate('login_slow_hint'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        // Wrap: "Sign Up" moves to the next line with large text.
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(l10n.translate('new_to')),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              // Not while logging in: the login result would close the sign-up.
                              onTap: _isLoading ? null : () {
                                if (userProvider.selectedRole == UserRole.farmer) {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (context) => const AccountDetailsScreen()),
                                  );
                                } else if (userProvider.selectedRole == UserRole.logistics) {
                                  // v2 sign-up: the 7 documents are uploaded first.
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (context) => const LogisticsRegisterScreen()),
                                  );
                                } else if (userProvider.selectedRole == UserRole.bulkBuyer) {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (context) => const BuyerRegisterScreen()),
                                  );
                                }
                              },
                              // The padding makes the link tall enough to tap easily.
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
                                child: Text(
                                  l10n.translate('sign_up'),
                                  style: TextStyle(color: tone.strong, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                    ],
                  ),
                ),
              ),
            ],
          ),
      ),
    );
  }

  Widget _buildTextField({
    required String label,
    required String hint,
    required TextEditingController controller,
    bool obscureText = false,
    Widget? suffixIcon,
    FocusNode? focusNode,
    Iterable<String>? autofillHints,
    TextInputAction? textInputAction,
    ValueChanged<String>? onSubmitted,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.text, fontSize: 14),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          focusNode: focusNode,
          obscureText: obscureText,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: autofillHints,
          textInputAction: textInputAction,
          onSubmitted: onSubmitted,
          decoration: InputDecoration(
            hintText: hint,
            hintMaxLines: 2,
            filled: true,
            fillColor: Colors.white,
            suffixIcon: suffixIcon,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppColors.edge, width: 1.5)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppColors.edge, width: 1.5)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
        ),
      ],
    );
  }
}
